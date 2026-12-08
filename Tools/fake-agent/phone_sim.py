"""The phone extras for the fake agent (S16), with the stock agent 0.10.19 rules (Program.cs, Dictation.cs,
ChargeGuard.cs, PhoneRegistry.cs):

  GET  /api/wake/macs                   {"macs": [...]} (the same fixture MAC the claim answers)
  POST /api/phone/battery?level=&plugged=[&viewWidth=&viewHeight=]
                                        200; 400 without a whole-number level or a true/false plugged (minimal API
                                        binding); the last report is kept for the control port's /phone/battery
  POST /api/dictate?widget=<page>/<widget>&text=…   or  &key=<key>[&mods=ctrl,alt,shift]
                                        200 {ok}; 403 typing off ("control" option), 400 nothing to type or a key the
                                        widget cannot press, 413 too long. Nothing is typed on this machine: the
                                        cleaned text and the key are recorded for /actions only.

Control port: /phone/battery (the last report, JSON), /dictate/last (the last text or key received).
"""

import time

KEYS = {"enter", "backspace", "esc", "tab", "up", "down", "left", "right"}
MODS = {"ctrl", "alt", "shift"}
MAX_CHARS = 1000
OFF = 'typing is off: turn on "Type the text on the computer" in the dictation widget\'s settings'


class PhoneSim:
    def __init__(self, macs):
        self.macs = list(macs)
        self.battery = None
        self.last_dictation = None

    def handles(self, path):
        return path in ("/api/wake/macs", "/api/phone/battery", "/api/dictate")

    def get(self, path):
        if path == "/api/wake/macs":
            return 200, {"macs": self.macs}
        return 404, None

    def post(self, agent, path, query, device):
        if path == "/api/phone/battery":
            return self.report(query, device)
        if path == "/api/dictate":
            return self.dictate(agent, query)
        return 404, None

    def report(self, query, device):
        try:
            level = int(query.get("level", ""))
        except ValueError:
            return 400, None
        plugged = query.get("plugged", "").lower()
        if plugged not in ("true", "false"):
            return 400, None
        report = {"level": max(0, min(100, level)), "plugged": plugged == "true", "at": int(time.time() * 1000),
                  "device": device}
        for name in ("viewWidth", "viewHeight"):
            try:
                value = int(query[name])
                if 100 <= value <= 8192:
                    report[name] = value
            except (KeyError, ValueError):
                pass
        self.battery = report
        return 200, None

    @staticmethod
    def clean(text):
        chars = "".join(" " if (ord(c) < 32 or 127 <= ord(c) < 160 or c in "  ") else c for c in text)
        line = " ".join(part for part in chars.split(" ") if part)
        return line[:MAX_CHARS]

    def dictate(self, agent, query):
        ref = query.get("widget", "")
        widget = None
        with agent.lock:
            config = agent.resources.get("config", {}).get("config", {})
        if "/" in ref:
            page_id, widget_id = ref.split("/", 1)
            page = next((p for p in config.get("pages", []) if p.get("id") == page_id and p.get("enabled", True)), None)
            widget = next((w for w in (page or {}).get("widgets", [])
                           if w.get("id") == widget_id and w.get("type") == "dictate"), None)
        if not widget or (widget.get("options") or {}).get("control") is not True:
            return 403, {"error": OFF}
        enter = (widget.get("options") or {}).get("enter") is True
        if "key" in query:
            key, mods = query.get("key"), [m.strip() for m in query.get("mods", "").split(",") if m.strip()]
            if key not in KEYS or any(m not in MODS for m in mods) or len(set(mods)) != len(mods):
                return 400, {"error": "not a key the dictation widget can press"}
            self.last_dictation = {"widget": ref, "key": key, "mods": mods}
            return 200, {"ok": True}
        text = query.get("text") or ""
        if len(text) > MAX_CHARS * 2:
            return 413, {"error": "the text is too long"}
        line = self.clean(text)
        if not line:
            return 400, {"error": "nothing to type"}
        self.last_dictation = {"widget": ref, "text": line, "enter": enter}
        return 200, {"ok": True}
