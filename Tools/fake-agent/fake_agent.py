#!/usr/bin/env python3
"""A small fake PhoneBox desktop agent for development and screenshots (Python 3 standard library + openssl CLI).

It speaks the parts of the stock agent's Wi-Fi protocol this app uses, with the shapes recorded from agent 0.10.19
(Packages/DeskPanelKit/Tests/DeskPanelKitTests/Fixtures/stock-0.10.19):

  POST /api/pair/claim   {"code": "..."} -> token, fingerprint, port, hosts (403 for a wrong, used or expired code)
  GET  /api/state        Authorization: Bearer <token>, no Origin -> live state built from the fixture (403 otherwise);
                         ?ev=<seq> adds the events after <seq> (at most a minute old)
  GET  /api/stream       server-sent events: `state` every whole second, `event` at once, `work` when it changes
  GET  /api/<name>       any other read: the recorded stock answer Fixtures/stock-0.10.19/state/<name>.json
                         (config, push, work, approvals, quotas…; add a fixture file to serve a new route)
  GET  /api/bridge/stream    macOS phone bridge (`--os macos`): `id:`/`event: clipboard` frames, `: ping` every 15 s,
                             Last-Event-ID replay of the last 20 copies younger than 2 min; 403 while the clipboard
                             switch is off, 501 on another --os (A/BridgeApi.cs)
  POST /api/bridge/clipboard {"text": …} -> {"ok":true}; 403 switch off, 501 not macOS, 400 no text, 413 over 64 KiB

TLS uses a self-signed certificate kept in --state-dir, so its SHA-256 pin stays the same across restarts.
On start it prints a pairing link (the stock https form and this app's nativedeskpanel:// form) and writes it to
<state-dir>/link.txt. Each start makes a new one-time code unless --code is given.

Scenarios while running:
  kill -USR1 <pid>   freeze the sampler: /api/state keeps answering with the same sample (the app shows "Stale")
  kill -USR2 <pid>   drop every request without an answer (the app shows "Offline"); send again to recover
  kill <pid>         stop (the app shows "Offline" and keeps retrying with backoff)

Control (plain HTTP on 127.0.0.1:--control-port, default 18767), e.g. `curl localhost:18767/stream/off`:
  /stream/off        close every open stream and refuse new ones (503): the app falls back to polling
  /stream/on         accept streams again: the app returns to streaming
  /notify?title=…&text=…&level=info|ok|warn|error&sound=1&vibrate=0&wake=1&page=…&countdown=…
                     queue a notification event (only the parameters given are sent)
  /goto?page=…&countdown=…&device=…&now=1
                     a page switch like POST /api/goto/{page} (device= targets one phone; now=1 like a macro step)
  /goto/next, /goto/prev
                     a relative page step
  /rule/on?id=focus&page=…&priority=7&countdown=2&hold=1&name=…
                     a rule became active: its id joins state.rules and a rule `goto` is queued
  /rule/off?id=focus a rule ended: it leaves state.rules and a `back` is queued
  /refresh, /reload  the refresh and reload events
  /config/bump       change cfgVersion (the app reloads /api/config)
  /config/use?file=stock-0.10.19/config/per-phone.json
                     serve another /api/config fixture (a path under Fixtures/) and change cfgVersion
  /bridge/copy?text=…   "copy" text on the computer: a clipboard event on every bridge stream
  /bridge/on, /bridge/off   the computer's "Share copied text with the phone" switch (cfgVersion changes)
  /bridge/last       the last text a phone sent (POST /api/bridge/clipboard)
  /restart           simulate an agent restart: events start again at seq 1 with one queued notification, and
                     open streams close (the app replays ?ev=0 to get it)
"""

import argparse
import base64
import hashlib
import json
import math
import os
import random
import secrets
import signal
import socket
import ssl
import subprocess
import sys
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
FIXTURES = os.path.join(REPO, "Packages", "DeskPanelKit", "Tests", "DeskPanelKitTests", "Fixtures")
CODE_LIFETIME = 5 * 60


def local_address():
    """The address other devices on the LAN reach this machine at (no packets are sent)."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        try:
            s.connect(("192.168.0.1", 9))
            return s.getsockname()[0]
        except OSError:
            return "127.0.0.1"


def ensure_certificate(state_dir, name):
    cert = os.path.join(state_dir, "cert.pem")
    key = os.path.join(state_dir, "key.pem")
    if not (os.path.exists(cert) and os.path.exists(key)):
        os.makedirs(state_dir, exist_ok=True)
        subprocess.run(
            ["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes",
             "-keyout", key, "-out", cert, "-days", "825", "-subj", f"/CN=PhoneBox agent ({name})"],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        os.chmod(key, 0o600)
    with open(cert) as f:
        der = ssl.PEM_cert_to_DER_cert(f.read())
    return cert, key, hashlib.sha256(der).hexdigest()


class Agent:
    def __init__(self, args, fingerprint):
        self.args = args
        self.fingerprint = fingerprint
        self.lock = threading.Lock()
        self.code = args.code or base64.urlsafe_b64encode(secrets.token_bytes(16)).decode().rstrip("=")
        self.code_expires = time.time() + CODE_LIFETIME
        self.token = args.token or load_or_make_token(args.state_dir)
        self.frozen_state = None
        self.cached_seq, self.cached_sample = None, None
        self.dropping = False
        self.started = time.monotonic()
        self.run_id = secrets.token_hex(16)
        with open(os.path.join(FIXTURES, "stock-0.10.19", "state-200.json")) as f:
            self.template = json.load(f)
        self.resources = {}
        state_dir = os.path.join(FIXTURES, "stock-0.10.19", "state")
        for file in sorted(os.listdir(state_dir)):
            name, ext = os.path.splitext(file)
            if ext == ".json" and not name.startswith("state"):
                with open(os.path.join(state_dir, file)) as f:
                    self.resources[name] = json.load(f)
        if args.config:
            self.use_config(args.config)
        self.cfg_version = str(int(time.time() * 1000))
        self.push_version = self.resources.get("push", {}).get("version", 1)
        self.events = []          # [{seq, kind, data, at}], the last 50
        self.active_rules = []    # state.rules
        self.rules_paused = None  # state.rulesPaused (ms), set by POST /api/rules/pause
        self.ev_seq = 0
        self.streams_on = True
        self.stream_gen = 0       # bumped to close every open stream
        self.changed = threading.Condition(self.lock)
        self.bridge_supported = args.os == "macos"
        self.bridge_clipboard = self.bridge_supported and not args.bridge_off
        self.bridge_events = []   # [{seq, text, origin, at}], the last 20, at most 2 minutes old
        self.bridge_seq = 0
        self.bridge_last = ""

    def bridge_publish(self, text, origin=None):
        with self.lock:
            self.bridge_seq += 1
            event = {"seq": self.bridge_seq, "text": text, "origin": origin, "at": time.monotonic()}
            self.bridge_events = (self.bridge_events + [event])[-20:]
            self.changed.notify_all()
            return event

    def bridge_since(self, seq, device):
        with self.lock:
            cutoff = time.monotonic() - 120
            self.bridge_events = [e for e in self.bridge_events if e["at"] > cutoff]
            return [e for e in self.bridge_events if e["seq"] > seq and (device is None or e["origin"] != device)]

    def set_bridge(self, on):
        with self.lock:
            self.bridge_clipboard = on and self.bridge_supported
            if not self.bridge_clipboard:
                self.bridge_events = []  # like BridgeStream.Clear: no copied text stays in memory
            self.cfg_version = str(int(time.time() * 1000))
            self.changed.notify_all()

    def use_config(self, path):
        """Serves the /api/config fixture at `path` (absolute, or relative to Fixtures/)."""
        full = path if os.path.isabs(path) else os.path.join(FIXTURES, path)
        with open(full) as f:
            config = json.load(f)
        with self.lock:
            self.resources["config"] = config
            self.cfg_version = str(int(time.time() * 1000))
        log(f"serving config {path}")

    def emit(self, kind, data=None):
        with self.lock:
            self.ev_seq += 1
            event = {"seq": self.ev_seq, "kind": kind, "data": data, "at": int(time.time() * 1000)}
            self.events = (self.events + [event])[-50:]
            self.changed.notify_all()
            return event

    def events_since(self, seq, device=None):
        cutoff = int(time.time() * 1000) - 60_000
        with self.lock:
            return [e for e in self.events if e["seq"] > seq and e["at"] > cutoff and reaches(e, device)]

    def restart(self):
        with self.lock:
            self.events, self.ev_seq = [], 0
            self.run_id = secrets.token_hex(16)
            self.started = time.monotonic()
            self.stream_gen += 1
            self.changed.notify_all()
        self.emit("notify", {"title": "Agent restarted", "text": "Queued before the phone reconnected", "level": "info"})
        log("restarted: evSeq back to 1, open streams closed")

    def set_streams(self, on):
        with self.lock:
            self.streams_on = on
            if not on:
                self.stream_gen += 1
            self.changed.notify_all()
        log("streams on" if on else "streams off: open streams closed, new ones refused")

    def resource(self, name):
        body = json.loads(json.dumps(self.resources[name]))
        if name == "config":
            body["version"] = self.cfg_version
            with self.lock:
                body["config"]["bridge"] = {"clipboard": self.bridge_clipboard, "notifications": False,
                                            "copyCodes": False, "supported": self.bridge_supported}
        if name == "push":
            body["version"] = self.push_version
        return body

    def link(self):
        q = urllib.parse.quote
        fields = (f"v=1&pc={q(self.args.name)}&fp={self.fingerprint}&port={self.args.port}"
                  f"&h={q(self.args.advertise)}&c={self.code}")
        return f"https://ersinkoc.github.io/phonebox/pair/#{fields}", f"nativedeskpanel://pair?{fields}"

    def claim(self, code):
        with self.lock:
            if not self.code or time.time() > self.code_expires or not secrets.compare_digest(code or "", self.code):
                return None
            if not self.args.reusable_code:
                self.code = None  # one device per code, like the stock agent
            return {
                "enabled": True,
                "pc": self.args.name,
                "port": self.args.port,
                "token": self.token,
                "fingerprint": self.fingerprint,
                "hosts": [self.args.advertise],
                "macs": ["02:00:00:00:00:01"],
            }

    def state(self):
        """One answer: a new `pc` sample once a second (cached by seq, like the stock sampler), `ts` per answer."""
        with self.lock:
            sample = self.frozen_state
        if sample is None:
            with self.lock:
                seq = int(time.monotonic() - self.started)
                if self.cached_seq != seq:
                    self.cached_seq, self.cached_sample = seq, self.sample(seq)
                sample = self.cached_sample
        s = json.loads(json.dumps(sample))
        s["ts"] = int(time.time() * 1000)
        with self.lock:
            s["cfgVersion"], s["pushVersion"], s["evSeq"] = self.cfg_version, self.push_version, self.ev_seq
        s["events"] = []
        with self.lock:
            s["rules"] = list(self.active_rules)
            if self.rules_paused and self.rules_paused <= int(time.time() * 1000):
                self.rules_paused = None
            s["rulesPaused"] = self.rules_paused
        return s

    def sample(self, seq):
        t = float(seq)
        wave = lambda period, phase=0: (math.sin(2 * math.pi * t / period + phase) + 1) / 2
        s = json.loads(json.dumps(self.template))
        s["ts"] = int(time.time() * 1000)
        s["host"] = self.args.name
        s["os"] = self.args.os
        pc = s["pc"]
        pc["cpu"] = round(18 + 55 * wave(23) + random.uniform(-4, 4), 1)
        pc["cpuTemp"] = round(46 + 18 * wave(40), 1)
        pc["ramUsedGb"] = round(11.2 + 3.5 * wave(60, 1), 1)
        pc["ramTotalGb"] = 32.0
        pc["netDownBps"] = int(2_500_000 * wave(17, 2) + random.uniform(0, 300_000))
        pc["netUpBps"] = int(420_000 * wave(29, 4) + random.uniform(0, 60_000))
        pc["uptimeSec"] = 3 * 86400 + 5 * 3600 + int(t)
        pc["seq"] = seq  # the stock agent samples once a second
        pc["runId"] = self.run_id
        pc["disks"] = [{"name": "/", "usedGb": 412.0, "totalGb": 931.0},
                       {"name": "/home", "usedGb": 1490.0, "totalGb": 1863.0}]
        for gpu in pc.get("gpus") or []:
            gpu["util"] = round(8 + 70 * wave(31, 3), 1)
            gpu["temp"] = round(40 + 25 * wave(31, 3), 1)
            gpu["power"] = round(20 + 120 * wave(31, 3), 1)
            gpu["vramUsed"] = round(2.1 + 1.5 * wave(50), 2)
        if pc.get("gpus"):
            pc["gpu"] = pc["gpus"][0]
        return s

    def toggle_freeze(self, *_):
        if self.frozen_state is None:
            snapshot = self.state()
            with self.lock:
                self.frozen_state = snapshot
            log("sampler frozen: /api/state repeats one sample (stale)")
        else:
            with self.lock:
                self.frozen_state = None
            log("sampler running again")

    def toggle_drop(self, *_):
        with self.lock:
            self.dropping = not self.dropping
            log("dropping every request (offline)" if self.dropping else "answering again")


def reaches(event, device):
    """Like the stock agent's PanelEvent.Reaches: a `goto` with a `devices` list goes only to those phones."""
    data = event.get("data")
    if event.get("kind") != "goto" or not isinstance(data, dict) or not isinstance(data.get("devices"), list):
        return True
    return bool(device) and device in data["devices"]


def load_or_make_token(state_dir):
    path = os.path.join(state_dir, "token")
    if os.path.exists(path):
        with open(path) as f:
            return f.read().strip()
    token = base64.urlsafe_b64encode(secrets.token_bytes(32)).decode().rstrip("=")
    with open(path, "w") as f:
        f.write(token)
    os.chmod(path, 0o600)
    return token


def log(message):
    print(time.strftime("%H:%M:%S"), message, flush=True)


def make_handler(agent):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        server_version = "fake-phonebox-agent"

        def log_message(self, fmt, *a):
            if agent.args.verbose:
                log("%s %s" % (self.address_string(), fmt % a))

        def reply(self, status, body=None):
            data = b"" if body is None else json.dumps(body).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def dropped(self):
            if agent.dropping:
                self.close_connection = True
                return True
            return False

        def do_GET(self):
            if self.dropped():
                return
            path = urllib.parse.urlsplit(self.path).path
            # Like the stock agent's Wi-Fi gate: the phone's key, and no browser Origin.
            authorized = self.headers.get("Authorization") == f"Bearer {agent.token}" and not self.headers.get("Origin")
            if not authorized:
                return self.reply(403)
            if path == "/api/state":
                state = agent.state()
                ev = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query).get("ev")
                if ev:
                    try:
                        state["events"] = agent.events_since(int(ev[0]), self.headers.get("X-PhoneBox-Device"))
                    except ValueError:
                        pass
                return self.reply(200, state)
            if path == "/api/stream":
                return self.stream()
            if path == "/api/bridge/stream":
                return self.bridge_stream()
            name = path[len("/api/"):] if path.startswith("/api/") else ""
            if name in agent.resources:
                return self.reply(200, agent.resource(name))
            return self.reply(404)

        def stream(self):
            with agent.lock:
                if not agent.streams_on:
                    refuse = True
                else:
                    refuse, gen, seq = False, agent.stream_gen, agent.ev_seq
            if refuse:
                return self.reply(503)
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.close_connection = True
            device = self.headers.get("X-PhoneBox-Device")
            log("stream opened")

            def send(name, data):
                frame = f"event: {name}\ndata: {json.dumps(data, separators=(',', ':'))}\n\n".encode()
                self.wfile.write(b"%x\r\n%s\r\n" % (len(frame), frame))
                self.wfile.flush()

            try:
                send("work", agent.resource("work"))
                next_tick = 0.0
                while True:
                    for event in agent.events_since(seq):
                        if reaches(event, device):
                            send("event", event)
                        seq = event["seq"]
                    if time.time() >= next_tick:
                        if agent.dropping:
                            return
                        send("state", agent.state())
                        next_tick = math.floor(time.time()) + 1
                    with agent.lock:
                        if agent.stream_gen != gen:
                            return
                        agent.changed.wait(timeout=max(0.01, next_tick - time.time()))
                        if agent.stream_gen != gen:
                            return
            except (BrokenPipeError, ConnectionResetError, ssl.SSLError, OSError):
                pass
            finally:
                log("stream closed")

        def bridge_stream(self):
            if not agent.bridge_supported:
                return self.reply(501, {"error": "not supported on this system"})
            if not agent.bridge_clipboard:
                return self.reply(403, {"error": "off"})
            device = self.headers.get("X-PhoneBox-Device")
            last = self.headers.get("Last-Event-ID") or ""
            with agent.lock:
                start = agent.bridge_seq
            replay = []
            if last.isdigit() and len(last) <= 19 and int(last) <= start:
                replay = [e for e in agent.bridge_since(int(last), device) if e["seq"] <= start]
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.close_connection = True
            log(f"bridge stream opened (Last-Event-ID {last or '-'}, replaying {len(replay)})")

            def write(text):
                data = text.encode()
                self.wfile.write(b"%x\r\n%s\r\n" % (len(data), data))
                self.wfile.flush()

            def frame(e):
                payload = json.dumps({"seq": e["seq"], "text": e["text"]}, separators=(",", ":"))
                write(f"id: {e['seq']}\nevent: clipboard\ndata: {payload}\n\n")

            try:
                write(": ping\n\n")
                for e in replay:
                    frame(e)
                seq, next_ping = start, time.monotonic() + 15
                while True:
                    with agent.lock:
                        if not agent.bridge_clipboard or agent.dropping:
                            return
                    for e in agent.bridge_since(seq, device):
                        frame(e)
                        seq = e["seq"]
                    if time.monotonic() >= next_ping:
                        write(": ping\n\n")
                        next_ping = time.monotonic() + 15
                    with agent.lock:
                        agent.changed.wait(timeout=1)
            except (BrokenPipeError, ConnectionResetError, ssl.SSLError, OSError):
                pass
            finally:
                log("bridge stream closed")

        def bridge_clipboard(self, length):
            if not agent.bridge_supported:
                return self.reply(501, {"error": "not supported on this system"})
            if not agent.bridge_clipboard:
                return self.reply(403, {"error": "off"})
            if length > 512 * 1024:
                return self.reply(413, {"error": "request too large"})
            try:
                text = json.loads(self.rfile.read(length) or b"{}").get("text")
            except (ValueError, AttributeError, UnicodeDecodeError):
                return self.reply(400, {"error": "invalid JSON"})
            if not isinstance(text, str) or not text:
                return self.reply(400, {"error": "give a text"})
            if len(text.encode()) > 64 * 1024:
                return self.reply(413, {"error": "too large"})
            with agent.lock:
                agent.bridge_last = text
            agent.bridge_publish(text, self.headers.get("X-PhoneBox-Device"))
            log(f"bridge: a phone sent {len(text)} characters to the clipboard")
            return self.reply(200, {"ok": True})

        def do_POST(self):
            if self.dropped():
                return
            path = urllib.parse.urlsplit(self.path).path
            length = int(self.headers.get("Content-Length") or 0)
            if path == "/api/bridge/clipboard":
                authorized = self.headers.get("Authorization") == f"Bearer {agent.token}" and not self.headers.get("Origin")
                if not authorized:
                    return self.reply(403, {"error": "not allowed here"})
                return self.bridge_clipboard(length)
            body = self.rfile.read(min(length, 1024)) if length else b""
            authorized = self.headers.get("Authorization") == f"Bearer {agent.token}" and not self.headers.get("Origin")
            if path == "/api/rules/pause" and authorized:
                query = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
                try:
                    minutes = max(0, int(query.get("minutes", ["60"])[0]))
                except ValueError:
                    return self.reply(400, {"error": "minutes"})
                with agent.lock:
                    agent.rules_paused = int(time.time() * 1000) + minutes * 60_000 if minutes else None
                    answer = {"pausedUntil": agent.rules_paused}
                log(f"rules paused for {minutes} min" if minutes else "rules resumed")
                return self.reply(200, answer)
            if path != "/api/pair/claim" or length > 1024 or self.headers.get("Origin"):
                return self.reply(403)
            try:
                code = json.loads(body or b"{}").get("code")
            except (ValueError, AttributeError):
                code = None
            answer = agent.claim(code)
            if answer is None:
                log("refused a pairing claim")
                return self.reply(403)
            log("paired a device (%s)" % (self.headers.get("X-PhoneBox-Model") or "unknown model"))
            return self.reply(200, answer)

    return Handler


def number(text):
    """A query value as a JSON number (int when whole)."""
    value = float(text)
    return int(value) if value.is_integer() else value


def control_server(agent, port):
    """Scenario switches on 127.0.0.1 (plain HTTP, local only)."""
    class Control(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            url = urllib.parse.urlsplit(self.path)
            query = urllib.parse.parse_qs(url.query)
            if url.path == "/stream/off":
                agent.set_streams(False)
            elif url.path == "/stream/on":
                agent.set_streams(True)
            elif url.path == "/notify":
                data = {"title": query.get("title", ["Hello from the computer"])[0],
                        "text": query.get("text", [""])[0], "level": query.get("level", ["info"])[0]}
                for flag in ("sound", "vibrate", "wake"):
                    if flag in query:
                        data[flag] = query[flag][0] in ("1", "true", "yes")
                if "page" in query:
                    data["page"] = query["page"][0]
                if "countdown" in query:
                    data["countdown"] = number(query["countdown"][0])
                event = agent.emit("notify", data)
                log(f"queued notification seq {event['seq']}")
            elif url.path in ("/goto/next", "/goto/prev"):
                agent.emit("goto", {"step": url.path.rsplit("/", 1)[1]})
            elif url.path == "/goto" and query.get("page"):
                data = {"page": query["page"][0],
                        "countdown": number(query["countdown"][0]) if "countdown" in query else None}
                if query.get("device"):
                    data["devices"] = query["device"]
                if query.get("now", ["0"])[0] in ("1", "true"):
                    data.update(countdown=0, now=True)
                event = agent.emit("goto", data)
                log(f"queued goto {data} seq {event['seq']}")
            elif url.path == "/rule/on" and query.get("id"):
                rule = query["id"][0]
                with agent.lock:
                    if rule not in agent.active_rules:
                        agent.active_rules.append(rule)
                if query.get("page"):
                    agent.emit("goto", {"page": query["page"][0], "rule": rule,
                                        "hold": query.get("hold", ["1"])[0] in ("1", "true"),
                                        "name": query.get("name", [rule])[0], "detail": query.get("detail", [""])[0],
                                        "priority": int(number(query.get("priority", ["5"])[0])),
                                        "countdown": number(query["countdown"][0]) if "countdown" in query else None})
                log(f"rule {rule} active")
            elif url.path == "/rule/off" and query.get("id"):
                rule = query["id"][0]
                with agent.lock:
                    if rule in agent.active_rules:
                        agent.active_rules.remove(rule)
                agent.emit("back", {"rule": rule})
                log(f"rule {rule} ended")
            elif url.path in ("/refresh", "/reload"):
                agent.emit(url.path[1:])
            elif url.path == "/config/bump":
                with agent.lock:
                    agent.cfg_version = str(int(time.time() * 1000))
                log("cfgVersion changed")
            elif url.path == "/config/use" and query.get("file"):
                try:
                    agent.use_config(query["file"][0])
                except (OSError, ValueError) as error:
                    self.send_response(400)
                    self.end_headers()
                    self.wfile.write(f"{error}\n".encode())
                    return
            elif url.path == "/restart":
                agent.restart()
            elif url.path == "/bridge/copy":
                event = agent.bridge_publish(query.get("text", ["Copied on the computer"])[0])
                log(f"bridge: copied on the computer (seq {event['seq']})")
            elif url.path in ("/bridge/on", "/bridge/off"):
                agent.set_bridge(url.path == "/bridge/on")
                log(f"bridge clipboard switch {'on' if agent.bridge_clipboard else 'off'}")
            elif url.path == "/bridge/last":
                with agent.lock:
                    data = (agent.bridge_last + "\n").encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/plain; charset=utf-8")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            else:
                self.send_response(404)
                self.end_headers()
                return
            self.send_response(200)
            self.send_header("Content-Length", "3")
            self.end_headers()
            self.wfile.write(b"ok\n")

    server = ThreadingHTTPServer(("127.0.0.1", port), Control)
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--name", default="Studio PC", help="computer name in the pairing link and state")
    parser.add_argument("--os", default="linux", choices=["linux", "windows", "macos"])
    parser.add_argument("--port", type=int, default=18766)
    parser.add_argument("--bind", default="0.0.0.0")
    parser.add_argument("--advertise", default=None, help="private/Tailscale IPv4 put in the link (default: this machine's LAN address)")
    parser.add_argument("--state-dir", default=os.path.join(HERE, ".state"))
    parser.add_argument("--code", default=None, help="fixed pairing code (16-64 base64url characters)")
    parser.add_argument("--reusable-code", action="store_true", help="let the code pair more than once (tests)")
    parser.add_argument("--token", default=None)
    parser.add_argument("--control-port", type=int, default=18767, help="local scenario switches (0 = off)")
    parser.add_argument("--config", default=None,
                        help="/api/config fixture to serve (path under Fixtures/, default stock-0.10.19/state/config.json)")
    parser.add_argument("--bridge-off", action="store_true", help="start with the bridge clipboard switch off (--os macos)")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()
    args.advertise = args.advertise or local_address()
    os.makedirs(args.state_dir, exist_ok=True)

    cert, key, fingerprint = ensure_certificate(args.state_dir, args.name)
    agent = Agent(args, fingerprint)

    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_cert_chain(cert, key)
    server = ThreadingHTTPServer((args.bind, args.port), make_handler(agent))
    server.daemon_threads = True
    server.socket = context.wrap_socket(server.socket, server_side=True, do_handshake_on_connect=False)

    if args.control_port:
        control_server(agent, args.control_port)
    signal.signal(signal.SIGUSR1, agent.toggle_freeze)
    signal.signal(signal.SIGUSR2, agent.toggle_drop)

    stock_link, app_link = agent.link()
    with open(os.path.join(args.state_dir, "link.txt"), "w") as f:
        f.write(stock_link + "\n" + app_link + "\n")
    check = fingerprint[:8].upper()
    log(f"fake agent '{args.name}' on https://{args.advertise}:{args.port} (pid {os.getpid()})")
    log(f"check code {check[:4]} {check[4:]}  fingerprint {fingerprint}")
    log(f"pairing link: {stock_link}")
    log(f"app link:     {app_link}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    sys.exit(main())
