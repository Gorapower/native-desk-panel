"""The Trackpad widget's input route for the fake agent (S7): `GET /api/trackpad` as a WebSocket, `POST /api/trackpad`
with a JSON body, and a recorder of every message received. Nothing moves a pointer on this machine.

It follows the stock agent's TrackpadHandler (agent 0.10.19, A/TrackpadHandler.cs):
- 403 unless the served config has a `trackpad` widget with `control: true` on an enabled page (`/trackpad/control/off`
  refuses even then, as when the computer's setting changed after the phone loaded its config);
- a WebSocket upgrade is accepted and every text message is one payload `{type|action, dx, dy, delta}`; a close frame
  ends it; a ping is answered with a pong;
- a POST with a body is one payload and answers 200 with no body; any other method answers 405.
Each payload is printed as "TRACKPAD ws|post …", recorded (the last 2000, with the transport, the time and the
headers' `Origin`), appended to <state-dir>/trackpad.log, and listed by the control port's `/trackpad/frames`.
`/trackpad/socket/off` closes open sockets and answers upgrades with 503 (the phone falls back to POST; …/on back).
"""

import base64
import hashlib
import json
import os
import struct
import threading
import time

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
MAX_MESSAGE = 1024  # the stock agent reads into a 1024-byte buffer


class TrackpadSim:
    def __init__(self, agent):
        self.agent = agent
        self.lock = threading.Lock()
        self.frames = []          # [{n, via, at, payload}]
        self.count = 0
        self.refusing = False     # /trackpad/control/off
        self.no_upgrade = False   # /trackpad/socket/off: upgrades answer 503, so the phone falls back to POST
        self.connections = set()  # open sockets' TCP connections (closed by /trackpad/socket/off)
        self.sockets = 0          # open WebSockets
        self.opened = 0           # WebSockets accepted since start
        self.closed = []          # [{at, reason}] the last 20 socket ends
        self.log_path = os.path.join(agent.args.state_dir, "trackpad.log")

    # The stock gate: a trackpad widget with control on, on an enabled page, in the computer's config.
    def allowed(self):
        if self.refusing:
            return False
        config = self.agent.resources.get("config") or {}
        config = config.get("config", config)
        for page in config.get("pages") or []:
            if page.get("enabled") is False:
                continue
            for widget in page.get("widgets") or []:
                if widget.get("type") == "trackpad" and (widget.get("options") or {}).get("control") is True:
                    return True
        return False

    def record(self, via, raw):
        try:
            payload = json.loads(raw)
        except ValueError:
            payload = {"unreadable": raw.decode("utf-8", "replace")[:200]}
        with self.lock:
            self.count += 1
            entry = {"n": self.count, "via": via, "at": round(time.time(), 3), "payload": payload}
            self.frames = (self.frames + [entry])[-2000:]
        line = f"TRACKPAD {via} {json.dumps(payload, separators=(',', ':'))}"
        print(line, flush=True)
        try:
            with open(self.log_path, "a") as f:
                f.write(json.dumps(entry) + "\n")
        except OSError:
            pass

    def snapshot(self):
        with self.lock:
            return {"allowed": self.allowed(), "openSockets": self.sockets, "socketsOpened": self.opened,
                    "socketEnds": list(self.closed), "frames": list(self.frames)}

    def clear(self):
        with self.lock:
            self.frames = []
            self.closed = []

    # ---- HTTP side ----

    def handle(self, handler, method):
        """Answers /api/trackpad for an authorized request (the caller checked the key and the absent Origin)."""
        if not self.allowed():
            print(f"TRACKPAD refused ({method}): no trackpad widget with control on", flush=True)
            return handler.reply(403)
        upgrade = (handler.headers.get("Upgrade") or "").lower() == "websocket"
        if method == "GET" and upgrade:
            if self.no_upgrade:
                print("TRACKPAD upgrade refused (503): socket switch off", flush=True)
                return handler.reply(503)
            return self.websocket(handler)
        if method == "POST":
            length = int(handler.headers.get("Content-Length") or 0)
            body = handler.rfile.read(min(length, 64 * 1024)) if length else b""
            if body:
                self.record("post", body)
            return handler.reply(200)
        return handler.reply(405)

    def websocket(self, handler):
        key = handler.headers.get("Sec-WebSocket-Key")
        if not key or handler.headers.get("Sec-WebSocket-Version") != "13":
            return handler.reply(400)
        accept = base64.b64encode(hashlib.sha1((key + WS_GUID).encode()).digest()).decode()
        handler.send_response(101, "Switching Protocols")
        handler.send_header("Upgrade", "websocket")
        handler.send_header("Connection", "Upgrade")
        handler.send_header("Sec-WebSocket-Accept", accept)
        handler.end_headers()
        handler.wfile.flush()
        handler.close_connection = True
        with self.lock:
            refused_now = self.no_upgrade  # switched off since the check above: close instead of registering
            if not refused_now:
                self.sockets += 1
                self.opened += 1
                self.connections.add(handler.connection)
        if refused_now:
            handler.connection.shutdown(2)
            return
        print(f"TRACKPAD socket open (Origin: {handler.headers.get('Origin') or 'none'})", flush=True)
        reason = "closed by the phone"
        try:
            reason = self.read_frames(handler)
        except (OSError, ValueError, struct.error) as error:
            reason = f"broken: {error.__class__.__name__}"
        finally:
            with self.lock:
                self.sockets -= 1
                self.connections.discard(handler.connection)
                self.closed = (self.closed + [{"at": round(time.time(), 3), "reason": reason,
                                               "origin": handler.headers.get("Origin"),
                                               "device": handler.headers.get("X-PhoneBox-Device")}])[-20:]
            print(f"TRACKPAD socket ended: {reason}", flush=True)

    def read_frames(self, handler):
        rfile, wfile = handler.rfile, handler.wfile
        message, opcode_of_message = b"", None
        handler.connection.settimeout(None)
        while True:
            if self.agent.dropping:
                return "dropped (USR2)"
            head = rfile.read(2)
            if len(head) < 2:
                return "connection ended without a close frame"
            fin, opcode = head[0] & 0x80, head[0] & 0x0F
            masked, length = head[1] & 0x80, head[1] & 0x7F
            if length == 126:
                length = struct.unpack(">H", rfile.read(2))[0]
            elif length == 127:
                length = struct.unpack(">Q", rfile.read(8))[0]
            if not masked:
                raise ValueError("unmasked client frame")
            if length > 64 * 1024:
                raise ValueError("frame too large")
            mask = rfile.read(4)
            data = bytes(b ^ mask[i % 4] for i, b in enumerate(rfile.read(length)))
            if opcode == 0x8:  # close: answer it and stop
                self.send(wfile, 0x8, data[:2] or struct.pack(">H", 1000))
                return "closed by the phone" + (f" ({struct.unpack('>H', data[:2])[0]})" if len(data) >= 2 else "")
            if opcode == 0x9:  # ping
                self.send(wfile, 0xA, data)
                continue
            if opcode == 0xA:  # pong
                continue
            if opcode in (0x1, 0x2):
                message, opcode_of_message = data, opcode
            elif opcode == 0x0:
                message += data
            if fin and opcode_of_message is not None:
                if opcode_of_message == 0x1 and 0 < len(message):
                    # the stock agent reads one 1024-byte buffer per receive; a longer message is not one payload
                    self.record("ws", message[:MAX_MESSAGE])
                message, opcode_of_message = b"", None

    @staticmethod
    def send(wfile, opcode, payload):
        header = bytes([0x80 | opcode])
        if len(payload) < 126:
            header += bytes([len(payload)])
        else:
            header += bytes([126]) + struct.pack(">H", len(payload))
        wfile.write(header + payload)
        wfile.flush()

    # ---- control port ----

    def control(self, path):
        """Handles /trackpad/... on the control port; returns the JSON to answer, or None when not ours."""
        if path == "/trackpad/frames":
            return self.snapshot()
        if path == "/trackpad/clear":
            self.clear()
            return {"ok": True}
        if path in ("/trackpad/socket/off", "/trackpad/socket/on"):
            with self.lock:
                self.no_upgrade = path.endswith("/off")
                open_now = list(self.connections) if self.no_upgrade else []
            if self.no_upgrade:
                for connection in open_now:
                    try:
                        connection.shutdown(2)
                    except OSError:
                        pass
            print(f"TRACKPAD sockets {'refused (POST only)' if self.no_upgrade else 'accepted'}", flush=True)
            return {"noUpgrade": self.no_upgrade, "closed": len(open_now) if self.no_upgrade else 0}
        if path in ("/trackpad/control/off", "/trackpad/control/on"):
            self.refusing = path.endswith("/off")
            print(f"TRACKPAD control {'refused' if self.refusing else 'as configured'}", flush=True)
            return {"refusing": self.refusing, "allowed": self.allowed()}
        return None
