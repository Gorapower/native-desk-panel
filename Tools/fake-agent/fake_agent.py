#!/usr/bin/env python3
"""A small fake PhoneBox desktop agent for development and screenshots (Python 3 standard library + openssl CLI).

It speaks the parts of the stock agent's Wi-Fi protocol this app uses, with the shapes recorded from agent 0.10.19
(Packages/DeskPanelKit/Tests/DeskPanelKitTests/Fixtures/stock-0.10.19):

  POST /api/pair/claim   {"code": "..."} -> token, fingerprint, port, hosts (403 for a wrong, used or expired code)
  GET  /api/state        Authorization: Bearer <token>, no Origin -> live state built from the fixture (403 otherwise);
                         ?ev=<seq> adds the events after <seq> (at most a minute old)
  GET  /api/stream       server-sent events: `state` every whole second, `event` at once, `work` when it changes
  GET  /api/<name>       any other read: the recorded stock answer Fixtures/stock-0.10.19/state/<name>.json
                         (config, push, work, approvals, quotas…; add a fixture file to serve a new route; a path
                         with slashes is a file in a subfolder: /api/procs/detail -> state/procs/detail.json);
                         Fixtures/synthetic/system/<name>-<os>.json, when present, answers for that --os instead
  POST /api/procs/kill, /api/apps/open, /api/console/…   system widget actions: logged, nothing is ended or opened;
                         answered like the stock agent's success (Fixtures/stock-0.10.19/system/kill-pid-200.json)
  GET  /api/bridge/stream    macOS phone bridge (`--os macos`): `id:`/`event: clipboard` frames, `: ping` every 15 s,
                             Last-Event-ID replay of the last 20 copies younger than 2 min; 403 while the clipboard
                             switch is off, 501 on another --os (A/BridgeApi.cs)
  POST /api/bridge/clipboard {"text": …} -> {"ok":true}; 403 switch off, 501 not macOS, 400 no text, 413 over 64 KiB
  GET  /api/controls/state, /api/controls/levels
                         the Control Deck state from Fixtures/synthetic/deck/controls-state-<--deck>.json, changed by
                         the commands below
  GET  /api/approvals    the simulated AI permission prompts {items, now} (control /approval raises one)
  POST /api/approvals/{id}?decision=allow|deny|always|skip|answer&value=
                         answered with the stock agent's rules (ApprovalStore.Decide): 200, or 404 for an answer the
                         card does not take; recorded, printed as "APPROVAL …", followed by `approval-done`.
                         Nothing is sent to any real coding agent.
  POST /api/run/{id}     runs a shortcut of the served config (hold=true, value=<n> with the stock checks): flips
                         toggle keys, steps cycle keys; nothing runs on this machine
  POST /api/controls/command/{kind}
                         simulated deck commands: volumes, mutes, default devices, media, push-to-talk leases (3 s
                         renewal, 60 s cap), power-arm then power within 1.5-6 s, panic, actions, equalizer...
                         Every POST is printed as "ACTION <name> ..." and appended to <state-dir>/actions.log, so a test
                         or screenshot shows which computer received it. Power never does anything.
  GET  /api/media, /api/art, /api/lyrics, /api/spectrum; POST /api/media/…, /api/volume
                         Now playing, volume, lyrics and spectrum simulated per --os (media_sim.py): players switch
                         on Windows only, per-app volume on Windows and Linux, no analyzer on macOS; `spectrum`
                         stream frames while a panel asks. POSTs are logged like the deck's; nothing plays here.
  GET  /api/trackpad (WebSocket), POST /api/trackpad {type, dx, dy, delta}
                         the Trackpad widget (trackpad.py): 403 unless the served config has a trackpad widget with
                         control on; every message is recorded and printed as "TRACKPAD ws|post …"; nothing moves
  GET  /api/wallpaper?v=…[&page=…]   a generated PNG (the wallpaper, or a page's own picture)
  GET  /api/photos, /api/photos/{id} three generated Photo frame pictures, like the stock list and picture routes
  GET/POST /api/docker…, /api/ha/…, /api/mqtt/…, /api/push, /api/slack…, /api/clipboard…, /api/github-stars,
           /api/websites, /api/klipper, /api/octoprint, /api/bambu, /api/calendar, /api/camera, /api/steam…
                         simulated agent-fed integrations (agentfed.py): every POST changes only the simulation and
                         is recorded like a deck command
  GET/POST /api/obs, /api/controls/obs, /api/discord…, /api/controls/spotify…, /api/controls/plex…,
           /api/widget/{page}/{widget}/discord-favorite
                         simulated Discord, OBS, Spotify and Plex (integrations.py): every POST changes only the
                         simulation and is recorded like a deck command
  GET  /api/wake/macs; POST /api/phone/battery, /api/dictate
                         the phone extras (phone_sim.py): the fixture MAC, battery reports and dictation with the
                         stock checks; nothing is typed on this machine
  POST /api/feeds/open?id=  News feeds (S11): an article of `--resource feeds=…` is "opened" (logged only); 400 for an
                         unknown id or one without a link, like the stock agent
  POST /api/widget/{page}/{widget}/note|checklist
                         the phone's Note and Checklist writes with the stock version check (widget_edits.py): a
                         write over an older version is a 409; /config/bump on the control port makes the next conflict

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
  /phone/battery     the phone's last battery report (POST /api/phone/battery), JSON
  /dictate/last      the last dictated text or key (POST /api/dictate; nothing is typed here), JSON
  /actions           the POSTs this agent received (JSON list); /actions/clear empties it
  /docker/control/on|off, /mqtt/on|off|error, /push?key=&value=, /slack/on|off, /websites/down|up, /camera/on|off
                     the simulated agent-fed integrations (agentfed.py; serve them with --config synthetic/config/agent-fed.json)
  /trackpad/frames   the trackpad messages received (WebSocket and POST), open sockets and how sockets ended;
  /trackpad/clear    empties it; /trackpad/control/off refuses /api/trackpad with 403 (…/on back to the config)
  /trackpad/socket/off  closes trackpad sockets and answers upgrades with 503: the phone falls back to POST (…/on)
  /obs/off|on, /obs/control/off|on, /discord/off|on, /discord/control/off|on, /discord/ping?title=&body=,
  /spotify/off|on, /spotify/reconnect, /plex/off|on
                     the simulated integrations (integrations.py; serve them with --config synthetic/config/streaming.json)
  /approval?tool=Bash&detail=…&source=Claude%20Code&project=…&kind=permission|question&highRisk=1&always=1
           &alwaysIn=5&alwaysPattern=…&options=sqlite:SQLite:One%20file|postgres:PostgreSQL&custom=1&reply=1&ttl=120
                     raise a simulated AI permission prompt (an `approval` event; GET /api/approvals lists it)
  /approval/withdraw?id=… (or ?session=…)
                     the prompt was answered at the computer: it leaves the list and `approval-done` is sent
  /approvals/answers the answers received (POST /api/approvals/{id}), JSON; /approvals/clear drops every prompt
  /work/set?id=…&status=busy|idle|waiting&waitingFor=…
                     change one session of the served work feed (streams get a `work` frame)
  /restart           simulate an agent restart: events start again at seq 1 with one queued notification, and
                     open streams close (the app replays ?ev=0 to get it)
"""

import argparse
import base64
import colorsys
import struct
import zlib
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

from agentfed import AgentFed
from integrations import Integrations
from media_sim import MediaSim
from phone_sim import PhoneSim
import widget_edits
from trackpad import TrackpadSim

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
FIXTURES = os.path.join(REPO, "Packages", "DeskPanelKit", "Tests", "DeskPanelKitTests", "Fixtures")
CODE_LIFETIME = 5 * 60
# A locally administered MAC no real network card has: a wake from the app never reaches a real machine.
FIXTURE_MACS = ["02:00:00:00:00:01"]


PHOTO_IDS = ["dawn", "harbor", "forest"]
_pictures = {}


def picture_png(seed, width=480, height=270):
    """A soft two-color gradient with a few rings, made from `seed`: stands in for an uploaded picture."""
    if seed in _pictures:
        return _pictures[seed]
    rnd = random.Random(seed)
    h1, h2 = rnd.random(), rnd.random()
    c1 = [int(v * 255) for v in colorsys.hsv_to_rgb(h1, 0.65, 0.9)]
    c2 = [int(v * 255) for v in colorsys.hsv_to_rgb(h2, 0.75, 0.45)]
    rings = [(rnd.uniform(0, width), rnd.uniform(0, height), rnd.uniform(30, 120)) for _ in range(4)]
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            t = (x / width + y / height) / 2
            px = [int(a + (b - a) * t) for a, b in zip(c1, c2)]
            for cx, cy, r in rings:
                d = math.hypot(x - cx, y - cy)
                if abs(d - r) < 3:
                    px = [min(255, v + 60) for v in px]
            rows.extend(px)
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b""))
    _pictures[seed] = png
    return png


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
        with open(os.path.join(FIXTURES, args.state_template or os.path.join("stock-0.10.19", "state-200.json"))) as f:
            self.template = json.load(f)
        self.resources = {}
        state_dir = os.path.join(FIXTURES, "stock-0.10.19", "state")
        for root, _, files in os.walk(state_dir):
            for file in sorted(files):
                name, ext = os.path.splitext(os.path.relpath(os.path.join(root, file), state_dir))
                name = name.replace(os.sep, "/")
                if ext == ".json" and not (root == state_dir and name.startswith("state")):
                    with open(os.path.join(root, file)) as f:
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
        self.deck = DeckSim(self, args.deck or args.os)
        self.integrations = Integrations(self)  # Discord, OBS, Spotify, Plex (S10): integrations.py
        self.media = MediaSim(self, args.os, picture_png)  # S5: players, volume, lyrics, spectrum
        self.trackpad = TrackpadSim(self)  # S7: /api/trackpad WebSocket and POST, recorded (trackpad.py)
        self.pokes = 0  # bumped after a media or volume change: open streams send a state at once
        self.bridge_supported = args.os == "macos"
        self.bridge_clipboard = self.bridge_supported and not args.bridge_off
        self.bridge_events = []   # [{seq, text, origin, at}], the last 20, at most 2 minutes old
        self.bridge_seq = 0
        self.bridge_last = ""
        for spec in args.resource or []:
            name, _, path = spec.partition("=")
            with open(path if os.path.isabs(path) else os.path.join(FIXTURES, path)) as f:
                self.resources[name] = shift_times(json.load(f))
            log(f"serving /api/{name} from {path} (times moved to now)")
        self.overridden = {spec.partition("=")[0] for spec in args.resource or []}
        self.agentfed = AgentFed(self, picture_png)  # Docker, Home Assistant, MQTT, push, Slack… (S9): agentfed.py
        self.phone = PhoneSim(FIXTURE_MACS)  # battery report, dictation, Wake-on-LAN MACs (S16): phone_sim.py
        self.work_version = 0
        self.approvals = {}           # id -> simulated Approval (the stock record's fields)
        self.approval_answers = []    # [{id, decision, value, accepted, at}]
        threading.Thread(target=self.expire_approvals, daemon=True).start()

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
        if name == "config":
            self.agentfed.patch_config(body["config"])
        return body

    # ---- simulated AI permission prompts (ApprovalStore.cs); nothing reaches a real coding agent
    def now_ms(self):
        return int(time.time() * 1000)

    def raise_approval(self, q):
        def flag(k):
            return q.get(k, ["0"])[0] in ("1", "true", "yes")
        now = self.now_ms()
        kind = q.get("kind", ["question" if "options" in q or flag("reply") else "permission"])[0]
        options = None
        if q.get("options"):
            options = []
            for item in q["options"][0].split("|"):
                parts = item.split(":")
                options.append({"value": parts[0], "label": parts[1] if len(parts) > 1 else parts[0],
                                "description": parts[2] if len(parts) > 2 else None})
        a = {"id": secrets.token_hex(6), "source": q.get("source", ["Claude Code"])[0],
             "session": q.get("session", ["fixture-session-1"])[0], "project": q.get("project", ["panel-app"])[0],
             "cwd": q.get("cwd", ["/home/user/src/panel-app"])[0], "tool": q.get("tool", ["Bash"])[0],
             "detail": q.get("detail", ["make release"])[0], "description": q.get("description", [None])[0],
             "createdAt": now, "expiresAt": now + int(float(q.get("ttl", ["120"])[0]) * 1000), "kind": kind,
             "options": options, "custom": flag("custom"), "always": flag("always"),
             "alwaysNotBefore": now + int(float(q.get("alwaysIn", ["0"])[0]) * 1000) if flag("always") else 0,
             "alwaysPattern": q.get("alwaysPattern", [None])[0], "highRisk": flag("highRisk"), "reply": flag("reply")}
        with self.lock:
            self.approvals[a["id"]] = a
        self.emit("approval", {"id": a["id"]})
        log(f"approval {a['id']}: {a['tool']} ({a['kind']}) raised")
        return a

    def approval_list(self):
        now = self.now_ms()
        with self.lock:
            items = sorted((a for a in self.approvals.values() if a["expiresAt"] > now), key=lambda a: a["createdAt"])
        return {"items": items, "now": now}

    def decide(self, aid, decision, value):
        """The stock agent's Decide: True when the answer is one this card takes."""
        now = self.now_ms()
        with self.lock:
            a = self.approvals.get(aid)
            if a is None or a["expiresAt"] <= now:
                result = None
            elif a["kind"] == "question" and a["reply"] and decision == "skip":
                result = "skip"
            elif a["kind"] == "question":
                raw = value or ""
                typed = raw.strip()[:500]
                values = [o["value"] for o in (a["options"] or [])]
                if decision == "skip" and not values and not a["custom"]:
                    result = "skip"
                elif decision == "answer" and raw and raw in values:
                    result = raw
                elif decision == "answer" and a["custom"] and typed:
                    result = typed
                else:
                    result = None
            elif decision in ("allow", "deny"):
                result = decision
            elif decision == "always" and a["always"] and now >= a["alwaysNotBefore"]:
                result = "always"
            else:
                result = None
            self.approval_answers.append({"id": aid, "decision": decision, "value": value, "accepted": result is not None,
                                          "at": now})
            if result is not None:
                del self.approvals[aid]
        log(f"APPROVAL {aid}: {decision}{'=' + repr(value) if value is not None else ''} "
            f"{'accepted' if result is not None else 'refused (404)'}")
        if result is not None:
            self.emit("approval-done", {"id": aid})
        return result is not None

    def withdraw(self, aid=None, session=None):
        with self.lock:
            gone = [k for k, a in self.approvals.items() if k == aid or (session and a["session"] == session)]
            for k in gone:
                del self.approvals[k]
        for k in gone:
            self.emit("approval-done", {"id": k})
            log(f"approval {k}: answered on the computer, withdrawn from the phone")
        return gone

    def expire_approvals(self):
        while True:
            time.sleep(1)
            now = self.now_ms()
            with self.lock:
                gone = [k for k, a in self.approvals.items() if a["expiresAt"] <= now]
                for k in gone:
                    del self.approvals[k]
            for k in gone:
                self.emit("approval-done", {"id": k})
                log(f"approval {k}: expired, the terminal asks")

    def set_session(self, q):
        sid = q.get("id", [""])[0]
        with self.lock:
            for session in self.resources.get("work", {}).get("sessions", []):
                if session.get("id") == sid:
                    for key in ("status", "waitingFor"):
                        if key in q:
                            session[key] = q[key][0] or None
                    session["since"] = self.now_ms()
                    if session.get("tool") == "codex" and q.get("status", [""])[0] == "idle":
                        session["codexCompletedAt"] = self.now_ms()
                    self.work_version += 1
                    self.changed.notify_all()
                    return True
        return False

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
                "macs": FIXTURE_MACS,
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
        s["toggles"], s["cycles"] = self.deck.key_states()
        if self.frozen_state is None:
            s.update(self.media.state_fields())
        return s

    def poke(self):
        """Like the stock StateSignal.Poke: open streams send a state now, not at the next second."""
        with self.lock:
            self.pokes += 1
            self.changed.notify_all()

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
        if not self.args.state_template:
            pc["disks"] = [{"name": "/", "usedGb": 412.0, "totalGb": 931.0},
                           {"name": "/home", "usedGb": 1490.0, "totalGb": 1863.0}]
        for gpu in (pc.get("gpus") or [])[:1]:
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


class DeckSim:
    """The Control Deck and shortcut runs, simulated in memory. Nothing here touches this machine."""

    LEASE_MS, LEASE_MAX_MS = 3000, 60000

    def __init__(self, agent, platform):
        self.agent = agent
        self.lock = threading.Lock()
        name = {"windows": "controls-state-windows.json", "linux": "controls-state-linux-full.json",
                "macos": "controls-state-macos.json"}[platform]
        with open(os.path.join(FIXTURES, "synthetic", "deck", name)) as f:
            self.state = json.load(f)
        for timer in self.state.get("sleep") or []:
            timer["at"] = self.now() + 20 * 60000  # a running timer, as if set just now
        self.toggles, self.cycles = {}, {}
        self.leases = {}          # lease -> {device, started, expires}
        self.mic_original = {}    # device -> muted before the first hold
        self.nonces = {}          # nonce -> (action, issued ms)
        self.value_times = {}     # shortcut id -> [ms of accepted values]
        self.log = []
        self.log_path = os.path.join(agent.args.state_dir, "actions.log")

    @staticmethod
    def now():
        return int(time.time() * 1000)

    # -- reads
    def snapshot(self):
        with self.lock:
            self.sweep()
            return json.loads(json.dumps(self.state))

    def levels(self):
        t = time.time()
        with self.lock:
            devices = [{"id": d["id"], "peak": 0 if d.get("muted") else round(0.05 + 0.3 * abs(math.sin(t * 3 + i)), 4)}
                       for i, d in enumerate(self.state["audio"]["devices"]) if d["direction"] == "output"]
            sessions = [{"id": s_["id"], "peak": 0 if s_.get("muted") else round(0.02 + 0.4 * abs(math.sin(t * 5 + i)), 4)}
                        for i, s_ in enumerate(self.state["audio"]["sessions"])]
        return {"devices": devices, "sessions": sessions}

    def key_states(self):
        with self.lock:
            return dict(self.toggles), dict(self.cycles)

    # -- the action log
    def record(self, method, path, status, answer):
        entry = {"at": self.now(), "host": self.agent.args.name, "method": method, "path": path, "status": status,
                 "ok": status == 200 and (answer is None or answer.get("ok", True))}
        with self.lock:
            self.log = (self.log + [entry])[-500:]
        log(f"ACTION {self.agent.args.name}: {method} {path} -> {status} {json.dumps(answer) if answer else ''}")
        with open(self.log_path, "a") as f:
            f.write(json.dumps(entry) + "\n")

    def actions(self):
        with self.lock:
            return list(self.log)

    def clear_actions(self):
        with self.lock:
            self.log = []

    # -- shortcuts
    def shortcuts(self):
        return {s_["id"]: s_ for s_ in (self.agent.resources.get("config", {}).get("config", {}).get("shortcuts") or [])}

    def fake(self, what, sid):
        """What a stock agent keeps on the computer and never sends: a key's value range, a cycle key's steps. The
        fixture gives them under "fakeAgent" next to "config"."""
        return ((self.agent.resources.get("config", {}).get("fakeAgent") or {}).get(what) or {}).get(sid)

    def run(self, sid, q):
        keys = self.shortcuts()
        key = keys.get(sid)
        hold = q.get("hold") == "true"
        if key is None:
            return 500, {"type": "https://tools.ietf.org/html/rfc9110#section-15.6.1", "title": "An error occurred while processing your request.",
                         "status": 500, "detail": "The shortcut failed. The agent log on the computer has the details."}
        if "value" in q:
            if hold:
                return 400, {"error": "A long press takes no value."}
            rng = self.fake("values", sid)
            if not rng:
                return 400, {"error": "This shortcut takes no value."}
            try:
                v = float(q["value"])
            except ValueError:
                return 400, {"error": "The value must be a number."}
            if not (rng["min"] <= v <= rng["max"]):
                return 400, {"error": f"The value must be from {rng['min']:g} to {rng['max']:g}."}
            with self.lock:
                now = self.now()
                times = [t for t in self.value_times.get(sid, []) if now - t < 1000]
                if len(times) >= 4:
                    return 429, {"error": "At most 4 values a second for one shortcut."}
                self.value_times[sid] = times + [now]
            return 200, None
        if hold:
            if not key.get("hold"):
                return 500, {"type": "https://tools.ietf.org/html/rfc9110#section-15.6.1", "status": 500,
                             "detail": "The shortcut failed. The agent log on the computer has the details."}
            return 200, None
        with self.lock:
            if key.get("toggle"):
                self.toggles[sid] = not self.toggles.get(sid, False)
            if key.get("cycle"):
                steps = self.fake("cycles", sid) or []
                if steps:
                    last = self.cycles.get(sid)
                    self.cycles[sid] = steps[(steps.index(last) + 1) % len(steps)] if last in steps else steps[0]
        return 200, None

    # -- deck commands
    def device(self, did):
        return next((d for d in self.state["audio"]["devices"] if d["id"] == did), None)

    def sweep(self):
        now = self.now()
        for lease, l in list(self.leases.items()):
            if l["expires"] <= now:
                del self.leases[lease]
        for did, muted in list(self.mic_original.items()):
            if not any(l["device"] == did for l in self.leases.values()):
                d = self.device(did)
                if d:
                    d["muted"] = muted
                del self.mic_original[did]

    def command(self, kind, q):
        ok = lambda **extra: dict({"ok": True, "error": None, "lease": None}, **extra)
        fail = lambda text, **extra: dict({"ok": False, "error": text, "lease": None}, **extra)
        did, op, value, lease = q.get("id", ""), q.get("op", ""), q.get("value"), q.get("lease")
        num = int(value) if value not in (None, "") and value.lstrip("-").isdigit() else None
        with self.lock:
            self.sweep()
            st, audio = self.state, self.state["audio"]
            if kind == "device":
                d = self.device(did)
                if not d or not audio["available"] or (num is not None and not 0 <= num <= 100):
                    return fail("Audio device is unavailable")
                if "muted" in q:
                    d["muted"] = q["muted"] == "true"
                if num is not None:
                    if op in ("left", "right") and d.get("channelVolumes"):
                        d["channelVolumes"][0 if op == "left" else 1] = num
                    else:
                        d["volume"] = num
                        if d.get("channelVolumes"):
                            d["channelVolumes"] = [num] * len(d["channelVolumes"])
                return ok()
            if kind == "session":
                s_ = next((x for x in audio["sessions"] if x["id"] == did), None)
                if not s_:
                    return fail("Application audio session ended")
                if "muted" in q:
                    s_["muted"] = q["muted"] == "true"
                if num is not None:
                    s_["volume"] = max(0, min(100, num))
                return ok()
            if kind == "default":
                d = self.device(did)
                if not d:
                    return fail("This control is unavailable on the selected device")
                roles = {"console": [0], "media": [1], "communications": [2]}.get(op, [0, 1, 2])
                for r in roles:
                    (audio.setdefault("defaults", {}) or {})[f"{d['direction']}:{r}"] = did
                if 0 in roles:
                    for x in audio["devices"]:
                        if x["direction"] == d["direction"]:
                            x["default"] = x["id"] == did
                return ok()
            if kind == "media":
                p = next((m for m in st["media"] if m["id"] == did), None)
                if not p:
                    return fail("This control is unavailable on the selected device")
                if op == "playpause":
                    p["playing"] = not p["playing"]
                elif op in ("next", "prev"):
                    p["position"] = 0
                elif op == "seek" and num is not None:
                    p["position"] = max(0, min(p["duration"], num))
                elif op == "shuffle":
                    p["shuffle"] = num == 1
                elif op == "repeat":
                    p["repeat"] = ["None", "Track", "List"][num if num in (0, 1, 2) else 0]
                return ok()
            if kind == "ptt":
                now = self.now()
                if op == "begin":
                    d = self.device(did)
                    if not d or d["direction"] != "input":
                        return fail("Microphone is unavailable")
                    self.mic_original.setdefault(did, d["muted"])
                    d["muted"] = False
                    token = secrets.token_hex(16)
                    self.leases[token] = {"device": did, "started": now, "expires": now + self.LEASE_MS}
                    return ok(lease=token)
                l = self.leases.get(lease or "")
                if op == "renew" and l and now - l["started"] < self.LEASE_MAX_MS:
                    l["expires"] = min(now + self.LEASE_MS, l["started"] + self.LEASE_MAX_MS)
                    return ok()
                if op == "end" and l:
                    del self.leases[lease]
                    self.sweep()
                    return ok()
                return fail("This control is unavailable on the selected device")
            if kind == "power-arm":
                if not st.get("allowPower") or did not in ("sleep", "restart", "shutdown", "hibernate"):
                    return fail("Enable power controls in desktop settings")
                nonce = secrets.token_hex(16)
                self.nonces[nonce] = (did, self.now())
                return ok(lease=nonce)
            if kind == "power":
                item = self.nonces.pop(lease or "", None)
                if not st.get("allowPower") or not item or item[0] != did or not 1500 <= self.now() - item[1] <= 6000:
                    return fail("Hold the power button to confirm")
                log(f"(simulated) power action '{did}' confirmed; nothing happens on this machine")
                return ok()
            if kind == "panic":
                for d in audio["devices"]:
                    if d["direction"] == "input" and not d["muted"]:
                        st["micsToUnmute"] = st.get("micsToUnmute", 0) + 1
                    d["muted"] = True
                self.leases.clear()
                self.mic_original.clear()
                return ok()
            if kind == "mics-camera-off":
                for d in audio["devices"]:
                    if d["direction"] == "input":
                        if not d["muted"]:
                            st["micsToUnmute"] = st.get("micsToUnmute", 0) + 1
                        d["muted"] = True
                return fail("Camera not turned off: OBS is not connected", mics="muted", camera="not-connected")
            if kind == "mics-on":
                if not st.get("micsToUnmute"):
                    return fail("No microphone muted by PhoneBox to unmute", mics="none")
                for d in audio["devices"]:
                    if d["direction"] == "input":
                        d["muted"] = False
                st["micsToUnmute"] = 0
                return ok(mics="unmuted")
            if kind == "action":
                if did.startswith("shortcut:"):
                    return ok() if any(x["id"] == did[9:] for x in st["shortcuts"]) else fail("Configured shortcut is missing")
                a = next((x for x in st["actions"] if x["id"] == did), None)
                if not a:
                    return fail("Choose a configured control in desktop settings")
                if a["kind"] == "radio":
                    playing = a.get("state") == "Playing" and op in ("toggle", "stop")
                    for x in st["actions"]:
                        if x["kind"] == "radio":
                            x["state"] = "Stopped"
                    a["state"] = "Stopped" if playing else "Playing"
                elif a["kind"] in ("task", "server"):
                    a["state"] = "Stopped" if op == "stop" else "Running"
                elif a["kind"] == "sound":
                    a["state"] = "Playing"
                elif a["kind"] == "mixer" and num is not None:
                    a["state"] = str(num)
                elif a["kind"] == "mixer-mute" and num is not None:
                    a["state"] = str(num)
                return ok()
            if kind == "sound-stop":
                for x in st["actions"]:
                    if x["kind"] in ("sound", "radio") and (not did or x["id"] == did):
                        x["state"] = "Stopped"
                return ok()
            if kind == "profile":
                return ok() if any(p["id"] == did for p in st["profiles"]) else fail("Audio profile is missing")
            if kind == "duck":
                st["ducking"] = op != "off"
                return ok()
            if kind == "sleep":
                st["sleep"] = [t for t in st["sleep"] if t["id"] != did]
                if num and num > 0:
                    st["sleep"].append({"id": did, "at": self.now() + min(num, 360) * 60000})
                return ok()
            if kind == "brightness":
                m = next((x for x in st["monitors"] if x["id"] == did and x.get("brightness") is not None), None)
                if not m or num is None or not 0 <= num <= 100:
                    return fail("This control is unavailable on the selected device")
                m["brightness"] = num
                return ok()
            if kind == "power-plan":
                if not any(p["id"] == did for p in st["powerPlans"]):
                    return fail("This control is unavailable on the selected device")
                for p in st["powerPlans"]:
                    p["state"] = "Active" if p["id"] == did else "Available"
                return ok()
            if kind in ("desktop", "lock", "monitor-off"):
                return ok()
            if kind == "equalizer":
                eq = st.get("equalizer") or {}
                if not eq.get("available"):
                    return fail("This control is unavailable on the selected device")
                if op == "on":
                    eq["enabled"] = True
                elif op == "off":
                    eq["enabled"] = False
                elif op == "reset":
                    eq["gains"] = [0] * len(eq["gains"])
                elif op == "band" and did.isdigit() and num is not None and int(did) < len(eq["gains"]):
                    eq["gains"][int(did)] = num / 10
                else:
                    return fail("This control is unavailable on the selected device")
                return ok()
            return fail("Unknown control action")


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

        def reply_bytes(self, data, content_type, cache="private, max-age=86400"):
            self.send_response(200)
            self.send_header("Content-Type", content_type)
            self.send_header("Cache-Control", cache)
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
            if path == "/api/trackpad":
                return agent.trackpad.handle(self, "GET")
            if path == "/api/bridge/stream":
                return self.bridge_stream()
            if path == "/api/approvals":
                return self.reply(200, agent.approval_list())
            if agent.phone.handles(path):
                return self.reply(*agent.phone.get(path))
            if path == "/api/controls/state":
                return self.reply(200, agent.deck.snapshot())
            if path == "/api/controls/levels":
                return self.reply(200, agent.deck.levels())
            if path == "/api/controls/listen":
                return self.listen()
            if path == "/api/shortcuts/icon":
                # a shortcut whose fixture says it has an uploaded picture (iconRev, iconUpload) gets a made-up one
                sid = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query).get("id", [""])[0]
                key = agent.deck.shortcuts().get(sid) or {}
                if key.get("iconRev") is not None and key.get("iconUpload") is True:
                    return self.reply_bytes(picture_png("shortcut:" + sid, 300, 450), "image/png")
                return self.reply(404)
            if path == "/api/controls/radio-logo":
                return self.reply(404)
            query = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
            if path[len("/api/"):] in agent.overridden and path[len("/api/"):] != "push" and agent.agentfed.handles(path):
                return self.reply(200, agent.resource(path[len("/api/"):]))  # an explicit --resource wins
            if agent.agentfed.handles(path):
                q = {k: v[-1] for k, v in query.items()}
                answer = agent.agentfed.get(path, q, self.headers.get("X-PhoneBox-Device"))
                if len(answer) == 3 and answer[0] == 200:
                    return self.reply_bytes(answer[1], answer[2], cache="no-store")
                return self.reply(answer[0], answer[1])
            if path == "/api/wallpaper":
                page = query.get("page", [""])[0]
                return self.reply_bytes(picture_png("page:" + page if page else "wallpaper"), "image/png")
            if path == "/api/photos":
                return self.reply(200, {"ids": PHOTO_IDS, "error": None, "scanning": False})
            if path.startswith("/api/photos/"):
                photo = urllib.parse.unquote(path[len("/api/photos/"):])
                if photo not in PHOTO_IDS:
                    return self.reply(404, {"error": "not found"})
                return self.reply_bytes(picture_png("photo:" + photo), "image/png")
            if agent.integrations.handles(path):
                q = {k: v[-1] for k, v in urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query).items()}
                status, answer = agent.integrations.get(path, q)
                return self.reply(status, answer)
            media = agent.media.get(path, {k: v[-1] for k, v in query.items()})
            if media is not None:
                status, body, content_type = media
                return self.reply_bytes(body, content_type) if content_type else self.reply(status, body)
            name = path[len("/api/"):] if path.startswith("/api/") else ""
            if name == "procs/detail" and name in agent.resources:
                # the recorded detail, for whichever app was asked about (one instance, like the stock answer)
                asked = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query).get("name", [""])[0]
                body = agent.resource(name)
                body["name"] = body["title"] = asked
                return self.reply(200, body)
            own = os.path.join(FIXTURES, "synthetic", "system", f"{name}-{agent.args.os}.json")
            if "/" not in name and os.path.isfile(own):
                # this --os's own answer where the stock Linux one would mislead (Windows console, apps, batteries)
                with open(own) as f:
                    return self.reply(200, json.load(f))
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
                work_sent = agent.work_version
                next_tick = 0.0
                with agent.lock:
                    seen_pokes = agent.pokes
                next_bands = 0.0
                while True:
                    for event in agent.events_since(seq):
                        if reaches(event, device):
                            send("event", event)
                        seq = event["seq"]
                    if agent.work_version != work_sent:
                        work_sent = agent.work_version
                        send("work", agent.resource("work"))
                    with agent.lock:
                        poked, seen_pokes = agent.pokes != seen_pokes, agent.pokes
                    if time.time() >= next_tick or poked:
                        if agent.dropping:
                            return
                        send("state", agent.state())
                        if not poked:
                            next_tick = math.floor(time.time()) + 1
                    wait = next_tick - time.time()
                    if agent.media.spectrum_active():
                        # the analyzer runs while a panel asks (GET /api/spectrum): ~20 frames a second
                        if time.time() >= next_bands:
                            send("spectrum", {"b": agent.media.bands()})
                            next_bands = time.time() + 0.05
                        wait = min(wait, next_bands - time.time())
                    with agent.lock:
                        if agent.stream_gen != gen:
                            return
                        if agent.pokes != seen_pokes:
                            continue
                        agent.changed.wait(timeout=max(0.01, wait))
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
        def listen(self):
            """A quiet 440 Hz tone as the stock NDJSON packets (16-bit stereo, 48 kHz, 100 ms each)."""
            if not agent.deck.state.get("allowListening"):
                return self.reply(403)
            self.send_response(200)
            self.send_header("Content-Type", "application/x-ndjson")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.close_connection = True
            log("listen opened")
            rate, frames, phase = 48000, 4800, 0
            try:
                while True:
                    samples = bytearray()
                    for i in range(frames):
                        v = int(1500 * math.sin(2 * math.pi * 440 * (phase + i) / rate))
                        samples += v.to_bytes(2, "little", signed=True) * 2
                    phase += frames
                    line = json.dumps({"rate": rate, "channels": 2, "bits": 16, "encoding": "Pcm",
                                       "data": base64.b64encode(bytes(samples)).decode()}) + "\n"
                    data = line.encode()
                    self.wfile.write(b"%x\r\n%s\r\n" % (len(data), data))
                    self.wfile.flush()
                    time.sleep(0.1)
            except (BrokenPipeError, ConnectionResetError, ssl.SSLError, OSError):
                pass
            finally:
                log("listen closed")

        def do_POST(self):
            if self.dropped():
                return
            url = urllib.parse.urlsplit(self.path)
            path = url.path
            length = int(self.headers.get("Content-Length") or 0)
            if path in ("/api/procs/kill", "/api/apps/open") or path.startswith("/api/console/"):
                authorized = self.headers.get("Authorization") == f"Bearer {agent.token}" and not self.headers.get("Origin")
                if not authorized:
                    return self.reply(403, {"error": "not allowed here"})
                log("system action (nothing done): POST " + self.path)
                if path == "/api/procs/kill":
                    return self.reply(200, {"killed": 1, "failed": 0, "error": None})
                return self.reply(200, {"ok": True})
            if path == "/api/trackpad":
                authorized = self.headers.get("Authorization") == f"Bearer {agent.token}" and not self.headers.get("Origin")
                if not authorized:
                    return self.reply(403)
                return agent.trackpad.handle(self, "POST")
            if path == "/api/bridge/clipboard":
                authorized = self.headers.get("Authorization") == f"Bearer {agent.token}" and not self.headers.get("Origin")
                if not authorized:
                    return self.reply(403, {"error": "not allowed here"})
                return self.bridge_clipboard(length)
            if path.startswith("/api/approvals/"):
                authorized = self.headers.get("Authorization") == f"Bearer {agent.token}" and not self.headers.get("Origin")
                if not authorized:
                    return self.reply(403)
                query = {k: v[-1] for k, v in urllib.parse.parse_qs(url.query, keep_blank_values=True).items()}
                aid = urllib.parse.unquote(path[len("/api/approvals/"):])
                ok = agent.decide(aid, query.get("decision", ""), query.get("value"))
                return self.reply(200 if ok else 404)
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
            if path.startswith("/api/run/") or path.startswith("/api/controls/command/"):
                authorized = self.headers.get("Authorization") == f"Bearer {agent.token}" and not self.headers.get("Origin")
                if not authorized:
                    return self.reply(403)
                query = {k: v[-1] for k, v in urllib.parse.parse_qs(url.query, keep_blank_values=True).items()}
                if path.startswith("/api/run/"):
                    status, answer = agent.deck.run(urllib.parse.unquote(path[len("/api/run/"):]), query)
                else:
                    status, answer = 200, agent.deck.command(urllib.parse.unquote(path[len("/api/controls/command/"):]), query)
                agent.deck.record(self.command, self.path, status, answer)
                return self.reply(status, answer)
            if agent.phone.handles(path):
                if not authorized:
                    return self.reply(403)
                query = {k: v[-1] for k, v in urllib.parse.parse_qs(url.query, keep_blank_values=True).items()}
                status, answer = agent.phone.post(agent, path, query, self.headers.get("X-PhoneBox-Device"))
                if path == "/api/dictate":
                    # like the agent, never the text in the log; /dictate/last on the control port shows it
                    log(f"ACTION dictate: POST /api/dictate -> {status}")
                    agent.deck.record(self.command, path + "?widget=" + query.get("widget", ""), status, answer)
                else:
                    log(f"battery report: level={query.get('level')} plugged={query.get('plugged')} -> {status}")
                    agent.deck.record(self.command, self.path, status, answer)
                return self.reply(status, answer)
            if path == "/api/feeds/open":  # News feeds (S11): opens an article on the computer; here it is only logged
                if not authorized:
                    return self.reply(403)
                item = urllib.parse.parse_qs(url.query).get("id", [""])[0]
                items = {i.get("id"): i for i in (agent.resources.get("feeds") or {}).get("items", [])}
                if not (agent.resources.get("feeds") or {}).get("canOpen"):
                    status, answer = 400, {"error": "Opening articles is off: turn on \"Open articles on the PC\" in the News feeds widget's settings"}
                elif item not in items:
                    status, answer = 400, {"error": "That headline is no longer in the list"}
                elif not items[item].get("openable"):
                    status, answer = 400, {"error": "This headline has no link"}
                else:
                    status, answer = 200, {"ok": True}
                    log(f"feeds: open article {item} (nothing done)")
                agent.deck.record(self.command, self.path, status, answer)
                return self.reply(status, answer)
            if widget_edits.handles(path):
                if not authorized:
                    return self.reply(403)
                query = {k: v[-1] for k, v in urllib.parse.parse_qs(url.query, keep_blank_values=True).items()}
                status, answer = widget_edits.post(agent, path, query, log)  # Note and Checklist writes (S4)
                agent.deck.record(self.command, self.path, status, answer)
                return self.reply(status, answer)
            if agent.agentfed.handles(path):
                if not authorized:
                    return self.reply(403)
                query = {k: v[-1] for k, v in urllib.parse.parse_qs(url.query, keep_blank_values=True).items()}
                status, answer = agent.agentfed.post(path, query, self.headers.get("X-PhoneBox-Device"))
                agent.deck.record(self.command, self.path, status, answer)
                return self.reply(status, answer)
            if agent.integrations.handles(path):
                if not authorized:
                    return self.reply(403)
                query = {k: v[-1] for k, v in urllib.parse.parse_qs(url.query, keep_blank_values=True).items()}
                status, answer = agent.integrations.post(path, query)
                agent.deck.record(self.command, self.path, status, answer)
                return self.reply(status, answer)
            if path == "/api/volume" or path.startswith("/api/media/"):
                if not authorized:
                    return self.reply(403)
                query = {k: v[-1] for k, v in urllib.parse.parse_qs(url.query, keep_blank_values=True).items()}
                status, answer = agent.media.post(path, query) or (404, None)
                agent.deck.record(self.command, self.path, status, answer)
                if status == 200:
                    agent.poke()
                return self.reply(status, answer)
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


FIXTURE_NOW = 1796712152260  # the agent clock the synthetic/ai fixtures were written at
TIME_KEYS = {"resetsAt", "updatedAt", "since", "startedAt", "turnStartedAt", "lastRequestAt", "codexCompletedAt",
             "at", "createdAt", "expiresAt", "alwaysNotBefore", "now", "published", "updated"}


def shift_times(value, delta=None):
    """Moves the agent-clock times of a fixture written at FIXTURE_NOW to the present, so resets and ages read right."""
    if delta is None:
        delta = int(time.time() * 1000) - FIXTURE_NOW
    if isinstance(value, dict):
        return {k: (v + delta if k in TIME_KEYS and isinstance(v, int) and v > 1_000_000_000_000 else shift_times(v, delta))
                for k, v in value.items()}
    if isinstance(value, list):
        return [shift_times(v, delta) for v in value]
    return value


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
                for field in ("source", "app"):  # source=computer: one of the computer's own (0.11.1)
                    if field in query:
                        data[field] = query[field][0]
                if "more" in query:
                    data["more"] = number(query["more"][0])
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
            elif url.path in ("/phone/battery", "/dictate/last"):
                with agent.lock:
                    value = agent.phone.battery if url.path == "/phone/battery" else agent.phone.last_dictation
                data = (json.dumps(value) + "\n").encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            elif url.path == "/bridge/last":
                with agent.lock:
                    data = (agent.bridge_last + "\n").encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/plain; charset=utf-8")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            elif url.path == "/actions":
                data = json.dumps(agent.deck.actions(), indent=1).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            elif url.path == "/actions/clear":
                agent.deck.clear_actions()
            elif url.path.startswith("/trackpad/"):
                answer = agent.trackpad.control(url.path)
                data = json.dumps(answer if answer is not None else {"error": "unknown"}, indent=1).encode()
                self.send_response(200 if answer is not None else 404)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            elif agent.integrations.control(url.path, {k: v[-1] for k, v in query.items()}):
                log(f"integrations: {url.path}")
            elif url.path == "/approval":
                data = json.dumps(agent.raise_approval(query)).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            elif url.path == "/approval/withdraw":
                agent.withdraw(query.get("id", [None])[0], query.get("session", [None])[0])
            elif url.path in ("/approvals/answers", "/approvals/clear"):
                if url.path == "/approvals/clear":
                    with agent.lock:
                        ids = list(agent.approvals)
                    for k in ids:
                        agent.withdraw(k)
                with agent.lock:
                    data = json.dumps(agent.approval_answers, indent=1).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            elif url.path == "/work/set":
                if not agent.set_session(query):
                    self.send_response(404)
                    self.end_headers()
                    return
            elif agent.agentfed.control(url.path, {k: v[-1] for k, v in query.items()}):
                log(f"agent-fed: {url.path}")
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
    parser.add_argument("--state-template", default=None,
                        help="/api/state fixture the live samples start from (path under Fixtures/, default "
                             "stock-0.10.19/state-200.json; e.g. synthetic/system/state-windows.json with --os windows)")
    parser.add_argument("--bridge-off", action="store_true", help="start with the bridge clipboard switch off (--os macos)")
    parser.add_argument("--deck", default=None, choices=["windows", "linux", "macos"],
                        help="Control Deck state to simulate (default: --os)")
    parser.add_argument("--resource", action="append", metavar="NAME=FILE",
                        help="serve GET /api/NAME from FILE (path under Fixtures/), e.g. work=synthetic/ai/work-sessions.json; agent-clock "
                             "times in it (resetsAt, since, …) are moved so the fixture's moment is now")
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
