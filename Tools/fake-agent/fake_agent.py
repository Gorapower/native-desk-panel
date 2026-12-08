#!/usr/bin/env python3
"""A small fake PhoneBox desktop agent for development and screenshots (Python 3 standard library + openssl CLI).

It speaks the parts of the stock agent's Wi-Fi protocol this app uses, with the shapes recorded from agent 0.10.19
(Packages/DeskPanelKit/Tests/DeskPanelKitTests/Fixtures/stock-0.10.19):

  POST /api/pair/claim   {"code": "..."} -> token, fingerprint, port, hosts (403 for a wrong, used or expired code)
  GET  /api/state        Authorization: Bearer <token>, no Origin -> live state built from the fixture (403 otherwise)

TLS uses a self-signed certificate kept in --state-dir, so its SHA-256 pin stays the same across restarts.
On start it prints a pairing link (the stock https form and this app's nativedeskpanel:// form) and writes it to
<state-dir>/link.txt. Each start makes a new one-time code unless --code is given.

Scenarios while running:
  kill -USR1 <pid>   freeze the sampler: /api/state keeps answering with the same sample (the app shows "Stale")
  kill -USR2 <pid>   drop every request without an answer (the app shows "Offline"); send again to recover
  kill <pid>         stop (the app shows "Offline" and keeps retrying with backoff)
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
            if path == "/api/state" and authorized:
                return self.reply(200, agent.state())
            return self.reply(403 if not authorized else 404)

        def do_POST(self):
            if self.dropped():
                return
            path = urllib.parse.urlsplit(self.path).path
            length = int(self.headers.get("Content-Length") or 0)
            body = self.rfile.read(min(length, 1024)) if length else b""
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
