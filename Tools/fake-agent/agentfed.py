"""Simulated agent-fed integrations for the fake agent (slice S9).

Nothing here talks to a real Docker, Home Assistant, MQTT broker, Slack, GitHub, website, printer, camera, Immich or
Steam: the starting states are the synthetic fixtures under Fixtures/synthetic/<area>/ (written from the agent
0.10.19 C# records, with their times moved to now), and every POST only changes this simulation and is recorded in
the fake agent's action log (`/actions`, "ACTION <name>: POST ...").

Routes (same shapes and statuses as the stock agent):
  GET  /api/docker;  POST /api/docker/{id}/{start|stop|restart}       200 {ok} / 400 {error}
  GET  /api/ha/states?ids=;  POST /api/ha/toggle/{id}                 200 {ok} / 400 {error}
  GET  /api/mqtt/status;  POST /api/mqtt/action/{id}?widget=&value=   200 {ok} / 4xx {error, code}
  GET  /api/push (live: MQTT actions and /push on the control port change it, with `push` events)
  GET  /api/slack;  POST /api/slack/refresh                           {accepted, retryIn, checked}
  GET  /api/clipboard;  POST /api/clipboard/{id}?widget=, /clear      Windows only (--os windows), else 403
  GET  /api/github-stars, /api/websites, /api/klipper, /api/octoprint, /api/bambu, /api/calendar
  GET  /api/camera?widget=&fresh=&screen=                             a generated picture each second, or {state}
  GET  /api/photos/{id}/name?widget=                                  {name} when the widget shows file names
  GET  /api/steam, /api/steam/avatar?id=, /api/steam/library, /api/steam/cover?id=
  POST /api/steam/launch?id=&widget=                                  200 {ok} / 400 {error, code}
  config: `homeAssistant` points at a simulated dashboard on --control-port + 1 (plain HTTP, any address)
Control switches (control port): /docker/control/on|off, /mqtt/on|off|error, /mqtt/deny|allow (403), /push?key=&value=,
/slack/off|on, /websites/down|up, /camera/off|on.
"""

import copy
import json
import os
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
SYNTH = os.path.join(HERE, "..", "..", "Packages", "DeskPanelKit", "Tests", "DeskPanelKitTests", "Fixtures", "synthetic")
FIXTURE_DAY_MS = 1796688000000  # 2026-12-08 00:00 UTC, the day the fixtures were written for


def load(name):
    with open(os.path.join(SYNTH, name)) as f:
        return json.load(f)


def now_ms():
    return int(time.time() * 1000)


def today_ms():
    return int(time.time() // 86400 * 86400 * 1000)


class AgentFed:
    GET_PREFIXES = ("/api/docker", "/api/ha/", "/api/mqtt/", "/api/push", "/api/slack", "/api/clipboard",
                    "/api/github-stars", "/api/websites", "/api/klipper", "/api/octoprint", "/api/bambu",
                    "/api/calendar", "/api/camera", "/api/steam")

    def __init__(self, agent, picture):
        self.agent = agent
        self.picture = picture  # fake_agent.picture_png(seed, width, height)
        self.lock = threading.Lock()
        self.docker = load("docker/docker.json")
        self.docker_control = True
        self.ha = {e["id"]: e for e in load("homeassistant/ha-states.json")["entities"]}
        self.mqtt_state = "connected"
        self.mqtt_deny = False  # /mqtt/deny: the computer no longer lets this widget send (its 403)
        base = now_ms()
        # seeded from the push answer being served (the stock fixture, or --resource push=FILE)
        self.push = copy.deepcopy(agent.resources.get("push", {}).get("items", {}))
        for name in () if "push" in agent.overridden else ("push/push-values.json", "mqtt/push-mqtt.json"):
            for key, item in load(name)["items"].items():
                item = dict(item, at=base - 90_000, expiresAt=None)
                self.push[key] = item
        self.push_version = base
        agent.push_version = base
        self.slack = load("slack/slack.json")
        self.slack_on = True
        shift = base - self.slack["snapshot"]["updated"]
        self.slack["snapshot"]["updated"] += shift
        self.slack["snapshot"]["checked"] = self.slack["snapshot"]["updated"]
        for m in self.slack["snapshot"]["items"]:
            m["at"] += shift
        self.windows = agent.args.os == "windows"
        self.clipboard = load("clipboard/clipboard-windows.json")
        for i, item in enumerate(self.clipboard["items"]):
            item["at"] = base - (i + 1) * 170_000
        stars = load("github/github-stars.json")
        stars["repos"] += [r for r in load("github/github-stars-errors.json")["repos"] if r["error"] == "notFound"]
        self.stars = stars
        self.sites = load("websites/websites.json")
        self.printers = {
            "klipper": load("printers/klipper-printing.json"),
            "octoprint": load("printers/octoprint-printing.json"),
            "bambu": load("printers/bambu-printing.json"),
        }
        for answer in self.printers.values():
            for p in answer["printers"]:
                if p.get("updated"):
                    p["updated"] = base
                if p.get("job") and p["job"].get("remainingAt"):
                    p["job"]["remainingAt"] = base
        self.calendar = load("calendar/calendar.json")
        day_shift = today_ms() - FIXTURE_DAY_MS
        for e in self.calendar["events"]:
            e["start"] += day_shift
            e["end"] += day_shift
        self.calendar["updated"] = base
        self.steam = load("steam/steam.json")
        for i, a in enumerate(self.steam["snapshot"]["activity"]):
            a["at"] = base - (i + 1) * 7 * 60_000
        self.library = load("steam/steam-library.json")
        self.cameras_on = True
        self.camera_served = {}
        self.dashboard_port = None
        if agent.args.control_port:
            self.dashboard_port = agent.args.control_port + 1
            threading.Thread(target=self.dashboard_server, daemon=True).start()

    # ------------------------------------------------------------------ helpers

    def config(self):
        return self.agent.resources.get("config", {}).get("config", {})

    def widgets(self):
        """(reference, widget) for every widget on an enabled page, Smart Stack cards as `page/stack:card`."""
        for page in self.config().get("pages", []):
            if page.get("enabled") is False:
                continue
            for w in page.get("widgets", []):
                yield f"{page['id']}/{w['id']}", w
                cards = (w.get("options") or {}).get("widgets")
                if w.get("type") == "stack" and isinstance(cards, list):
                    for card in cards:
                        if isinstance(card, dict) and card.get("enabled", True) is not False:
                            yield f"{page['id']}/{w['id']}:{card.get('id')}", card

    def widget(self, ref, kind):
        for r, w in self.widgets():
            if r == ref and w.get("type") == kind:
                return w
        return None

    def of_type(self, kind):
        return [w for _, w in self.widgets() if w.get("type") == kind]

    def set_push(self, key, data):
        with self.lock:
            base = self.push_version
            self.push_version = max(now_ms(), base + 1)
            item = {"data": data, "at": now_ms(), "expiresAt": None}
            self.push[key] = item
            version = self.push_version
        self.agent.push_version = version
        self.agent.emit("push", {"baseVersion": base, "version": version, "key": key, "item": item})

    def patch_config(self, config):
        """Adds what the stock agent derives from the pages: the dashboard address."""
        if self.dashboard_port and any(w.get("type") == "hadash" for _, w in self.widgets()):
            host = self.agent.args.advertise or "127.0.0.1"
            config["homeAssistant"] = {"url": f"http://{host}:{self.dashboard_port}", "alternatives": []}

    def handles(self, path):
        if path.startswith("/api/photos/") and path.endswith("/name"):
            return True
        return path in ("/api/push",) or any(path.startswith(p) for p in self.GET_PREFIXES if p != "/api/push")

    # ------------------------------------------------------------------ reads

    def get(self, path, q, device=None):
        """(status, json body) or (status, bytes, content type)."""
        if path == "/api/docker":
            with self.lock:
                return 200, dict(self.docker, control=self.docker_control,
                                 snapshot=dict(self.docker["snapshot"], updated=now_ms()))
        if path == "/api/ha/states":
            ids = [i.strip() for i in q.get("ids", "").split(",") if i.strip()]
            allowed = {item for w in self.of_type("ha") for item in self.ha_ids(w)}
            out = []
            for i in ids:
                if i not in allowed:
                    continue
                out.append(self.ha.get(i) or {"id": i, "state": "unknown", "name": i, "unit": None, "deviceClass": None,
                                              "icon": None, "changed": 0})
            return 200, {"configured": True, "error": None, "entities": out}
        if path == "/api/mqtt/status":
            return 200, {"state": self.mqtt_state, "lastMessageAt": now_ms() - 4000,
                         "errorKind": "auth" if self.mqtt_state == "error" else None}
        if path == "/api/push":
            with self.lock:
                return 200, {"version": self.push_version, "items": copy.deepcopy(self.push)}
        if path == "/api/slack":
            if not self.slack_on:
                return 200, load("slack/slack-off.json")
            return 200, self.slack
        if path == "/api/clipboard":
            if not self.windows:
                return 200, {"recording": False, "windows": False, "items": []}
            recording = any((w.get("options") or {}).get("record") is True for w in self.of_type("clipboard"))
            return 200, {"recording": recording, "windows": True, "items": self.clipboard["items"] if recording else []}
        if path == "/api/github-stars":
            return 200, dict(self.stars, at=now_ms())
        if path == "/api/websites":
            return 200, self.sites
        if path in ("/api/klipper", "/api/octoprint", "/api/bambu"):
            return 200, self.printers[path[len("/api/"):]]
        if path == "/api/calendar":
            return 200, self.calendar
        if path == "/api/camera":
            return self.camera(q, device)
        if path.startswith("/api/photos/") and path.endswith("/name"):
            photo = urllib.parse.unquote(path[len("/api/photos/"):-len("/name")])
            w = self.widget(q.get("widget", ""), "photos")
            show = w is not None and (w.get("options") or {}).get("filename") is True
            return 200, {"name": photo.capitalize() if show else None}
        if path == "/api/steam":
            return 200, self.steam
        if path == "/api/steam/avatar":
            if not any(f["id"] == q.get("id") and f.get("hasAvatar") for f in self.steam["snapshot"]["friends"]):
                return 404, None
            return 200, self.agent_picture("avatar:" + q["id"], 64, 64), "image/png"
        if path == "/api/steam/library":
            return 200, self.library
        if path == "/api/steam/cover":
            gid = q.get("id", "")
            if not any(g["id"] == gid and g.get("cover") for g in self.library["games"] + self.library["others"]):
                return 404, None
            return 200, self.agent_picture("cover:" + gid, 300, 450), "image/png"
        return 404, None

    def ha_ids(self, w):
        o = w.get("options") or {}
        items = o.get("items") or []
        if items:
            return [i["id"] for i in items if isinstance(i, dict) and "." in str(i.get("id", ""))]
        return [s for s in str(o.get("entities", "")).replace(";", ",").replace("\n", ",").split(",") if "." in s]

    def ha_allowed(self, entity):
        for w in self.of_type("ha"):
            o = w.get("options") or {}
            for item in o.get("items") or []:
                if isinstance(item, dict) and item.get("id") == entity:
                    if item.get("control", o.get("control") is True) is True:
                        return True
        return False

    def agent_picture(self, seed, width, height):
        return self.picture(seed, width, height)

    def camera(self, q, device):
        ref = q.get("widget", "")
        w = self.widget(ref, "camera")
        if w is None:
            return 404, {"state": "unknown"}
        cam = (w.get("options") or {}).get("camera") or ""
        source = next((c for c in self.config().get("cameras") or [] if c.get("id") == cam), None)
        if source is None:
            return 404, {"state": "pick"}
        if source.get("screen") and self.agent.args.os != "windows":
            return 403, {"state": "screen-off"}
        if bool(source.get("screen")) != (q.get("screen") == "1"):
            return 409, {"state": "screen-changed"}
        if not self.cameras_on:
            return 503, {"state": "unreachable"}
        frame = int(time.time() * max(1, min(10, source.get("fps", 5))))
        key = (device, ref)
        if self.camera_served.get(key) == frame and q.get("fresh") not in ("1", "true"):
            return 204, None
        self.camera_served[key] = frame
        return 200, self.agent_picture(f"camera:{cam}:{frame // 5}", 480, 270), "image/png"

    # ------------------------------------------------------------------ commands

    def post(self, path, q, device=None):
        parts = path.split("/")
        if path.startswith("/api/docker/") and len(parts) == 5:
            cid, action = urllib.parse.unquote(parts[3]), parts[4]
            if not self.docker_control or not any((w.get("options") or {}).get("control") is True for w in self.of_type("docker")):
                return 400, {"error": "starting and stopping containers is turned off in the widget's settings"}
            if action not in ("start", "stop", "restart"):
                return 400, {"error": "unknown action"}
            with self.lock:
                c = next((c for c in self.docker["snapshot"]["containers"] if c["id"] == cid), None)
                if c is None:
                    return 400, {"error": "unknown container"}
                if action == "stop":
                    c.update(state="exited", status="Exited (0) 1 second ago", cpu=0, mem="")
                else:
                    c.update(state="running", status="Up 1 second", health=None if c.get("health") == "unhealthy" else c.get("health"))
                    c.update(cpu=c.get("cpu") or 0.1, mem=c.get("mem") or "12.0MiB")
                self.docker["snapshot"]["containers"].sort(key=lambda x: (x["state"] != "running", x["name"].lower()))
            return 200, {"ok": True}
        if path.startswith("/api/ha/toggle/"):
            entity = urllib.parse.unquote(path[len("/api/ha/toggle/"):])
            if not self.ha_allowed(entity):
                return 400, {"error": "switching this entity is not allowed in the widget's settings"}
            e = self.ha.get(entity)
            if e is None or e["state"] in ("unavailable", "unknown"):
                return 400, {"error": "Home Assistant does not report this entity's state"}
            flips = {"on": "off", "off": "on", "open": "closed", "closed": "open", "locked": "unlocked",
                     "unlocked": "locked", "playing": "paused", "paused": "playing", "docked": "cleaning",
                     "cleaning": "returning"}
            domain = entity.split(".")[0]
            if domain not in ("scene", "script", "button", "input_button"):
                e["state"] = flips.get(e["state"], e["state"])
            e["changed"] = now_ms()
            return 200, {"ok": True}
        if path.startswith("/api/mqtt/action/"):
            aid = urllib.parse.unquote(path[len("/api/mqtt/action/"):])
            w = self.widget(q.get("widget", ""), "mqtt")
            listed = [s.strip() for s in str((w or {}).get("options", {}).get("actions", "")).split(",")]
            action = next((a for a in self.config().get("mqttActions") or [] if a["id"] == aid), None)
            if self.mqtt_deny or w is None or (w.get("options") or {}).get("control") is not True or aid not in listed or action is None:
                return 403, {"error": "This action is not on an MQTT widget that may control it.", "code": "not-allowed"}
            if self.mqtt_state != "connected":
                return 409, {"error": "MQTT is not connected.", "code": "not-connected"}
            value = q.get("value")
            if action["kind"] == "slider":
                try:
                    number = float(value)
                except (TypeError, ValueError):
                    return 400, {"error": "This action needs a value.", "code": "value"}
                if action.get("stateKey"):
                    self.set_push(action["stateKey"], number if number % 1 else int(number))
            elif value is not None:
                return 400, {"error": "This action takes no value.", "code": "value"}
            elif action["kind"] == "toggle":
                state = self.push.get(action["stateKey"])
                if state is None:
                    return 409, {"error": "The state of this toggle is not known yet.", "code": "state-unknown"}
                on = str(state["data"]).lower() not in ("0", "false", "off", "no", "")
                self.set_push(action["stateKey"], "OFF" if on else "ON")
            return 200, {"ok": True}
        if path == "/api/slack/refresh":
            if not self.slack_on:
                return 200, {"accepted": False, "retryIn": 0, "checked": None}
            before = self.slack["snapshot"]["checked"]
            if now_ms() - before < 30_000:
                return 200, {"accepted": False, "retryIn": int(30 - (now_ms() - before) / 1000) + 1, "checked": None}

            def done():
                time.sleep(2)
                self.slack["snapshot"]["checked"] = self.slack["snapshot"]["updated"] = now_ms()
            threading.Thread(target=done, daemon=True).start()
            return 200, {"accepted": True, "retryIn": 0, "checked": before}
        if path == "/api/clipboard/clear":
            if not any((w.get("options") or {}).get("record") is True for w in self.of_type("clipboard")):
                return 403, {"error": "This phone shows no Clipboard history widget"}
            self.clipboard["items"] = []
            return 200, {"ok": True}
        if path.startswith("/api/clipboard/"):
            w = self.widget(q.get("widget", ""), "clipboard")
            if not self.windows or w is None or (w.get("options") or {}).get("record") is not True:
                return 403, {"error": "This widget doesn't remember copies"}
            try:
                cid = int(path[len("/api/clipboard/"):])
            except ValueError:
                return 404, None
            item = next((i for i in self.clipboard["items"] if i["id"] == cid), None)
            if item is None:
                return 404, {"error": "That copy is gone"}
            self.clipboard["items"].remove(item)
            self.clipboard["items"].insert(0, dict(item, at=now_ms()))
            return 200, {"ok": True}
        if path == "/api/steam/launch":
            gid = q.get("id", "")
            w = self.widget(q.get("widget", ""), "steam-library")
            o = (w or {}).get("options") or {}
            other = gid.startswith("x:")
            if w is None or o.get("allowLaunch") is not True:
                where = "Game library" if other else "Steam library"
                return 400, {"error": f"Turn on \"Let the phone start games\" in this {where} widget's settings", "code": "off"}
            if other and o.get("allowLaunchOthers") is not True:
                return 400, {"error": "Turn on \"Let the phone start the games found outside Steam\" in this Game library "
                                      "widget's settings", "code": "othersoff"}
            known = [g["id"] for g in self.library["games"]] + [g["id"] for g in self.library["others"]]
            if gid not in known:
                return 400, {"error": "That game is not installed", "code": "notinstalled"}
            if not other:
                self.library["running"] = gid
            return 200, {"ok": True}
        return 404, None

    # ------------------------------------------------------------------ control port

    def control(self, path, q):
        if path in ("/docker/control/on", "/docker/control/off"):
            self.docker_control = path.endswith("/on")
        elif path in ("/mqtt/deny", "/mqtt/allow"):
            self.mqtt_deny = path.endswith("/deny")
        elif path in ("/mqtt/on", "/mqtt/off", "/mqtt/error"):
            self.mqtt_state = {"on": "connected", "off": "off", "error": "error"}[path.rsplit("/", 1)[1]]
        elif path == "/push" and q.get("key"):
            raw = q.get("value", "")
            try:
                data = json.loads(raw)
            except ValueError:
                data = raw
            self.set_push(q["key"], data)
        elif path in ("/slack/on", "/slack/off"):
            self.slack_on = path.endswith("/on")
        elif path in ("/websites/down", "/websites/up"):
            down = path.endswith("/down")
            for s in self.sites["sites"]:
                if s["state"] in ("up", "down"):
                    s.update(state="down" if down else "up", errorKind="timeout" if down else None,
                             code=None if down else 200, ms=None if down else 120)
        elif path in ("/camera/on", "/camera/off"):
            self.cameras_on = path.endswith("/on")
        else:
            return False
        return True

    # ------------------------------------------------------------------ the simulated dashboard

    def dashboard_server(self):
        class Page(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_GET(self):
                if self.path.startswith("/manifest.json"):
                    body, kind = b'{"name":"Home Assistant (simulated)"}', "application/json"
                else:
                    body = ("<!doctype html><meta name=viewport content='width=device-width'>"
                            "<body style='font-family:-apple-system;background:#111;color:#eee;margin:0;padding:16px'>"
                            "<h2 style='margin:0 0 8px'>Home Assistant</h2><p style='opacity:.7'>Simulated dashboard "
                            f"(fake agent) &middot; {self.path}</p><div style='display:grid;grid-template-columns:repeat(3,1fr);gap:8px'>"
                            + "".join(f"<div style='background:#222;border-radius:12px;padding:12px'>{n}</div>"
                                      for n in ("Living room", "Kitchen", "Office", "Garage", "Energy", "Climate"))
                            + "</div></body>").encode()
                    kind = "text/html; charset=utf-8"
                self.send_response(200)
                self.send_header("Content-Type", kind)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        try:
            server = ThreadingHTTPServer(("0.0.0.0", self.dashboard_port), Page)
        except OSError:
            return
        server.daemon_threads = True
        server.serve_forever()
