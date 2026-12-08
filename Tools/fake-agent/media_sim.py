"""Now playing, volume, lyrics and spectrum for the fake agent (S5), simulated in memory.

Nothing here plays, pauses or changes a volume on this machine: every POST only changes this simulation and is
written to the action log (`curl localhost:18767/actions`). Shapes follow the stock 0.10.19 agent:

  GET  /api/media                  {"media": MediaSnapshot | null}
  POST /api/media/{playpause,next,prev,seek?ms=}   {"ok": true, "media": …}; 400 when the player refuses
  POST /api/media/select?step=±1   Windows only, and only while an enabled page has a Now playing widget with
                                   `volume` on (404 otherwise); 400 on Linux and macOS
  POST /api/media/volume?level=|op=mute|up|down    the playing app's own volume ({"perApp": true}), or the master
                                   volume when the app has no session of its own ({"perApp": false}; macOS); 404
                                   without such a widget
  POST /api/volume?level=|op=      the master volume
  GET  /api/art?id=                a generated cover (PNG) for the song now
  GET  /api/lyrics?widget=page/id  "off" unless that widget's `lookup` is on; synced, plain or notfound by song
  GET  /api/spectrum               keeps the analyzer running for 3 s; `active` false on macOS; frames also go out
                                   as `spectrum` stream events while it runs
"""

import json
import math
import random
import threading
import time
import urllib.parse

LRC_HARBOUR = """[ar: The Fixture Band]
[00:00.00]
[00:04.00] Lanterns on the harbour wall
[00:09.50] Counting boats that never call
[00:15.00] Every light a little song
[00:20.50] Every wave that hums along
[00:26.00] Harbour lights, harbour lights
[00:31.50] Keep me company tonight
[00:37.00]
[00:41.00] Salt and silver on the stone
[00:46.50] Nobody walks this pier alone
[00:52.00] Harbour lights, harbour lights
[00:57.50] Keep me company tonight
[01:03.00]
[01:08.00] (instrumental break)
[01:30.00] Lanterns on the harbour wall
[01:36.00] Counting boats that never call
[01:42.00] Harbour lights, harbour lights
[01:48.00] Keep me company tonight
"""

LRC_RIVER = """[00:02.00] Down by the river test
[00:07.00] Every fixture finds its rest
[00:12.00] Seek me to the second verse
[00:17.00] Tap a line and hear it first
[00:22.00] Second verse begins right here
[00:27.00] Simulated, crystal clear
"""

PLAIN_MORNING = """Quiet morning, kettle on
Every window holds the dawn

Plain words with no time at all
Waiting on the kitchen wall"""

PLAYLISTS = {
    "windows": [
        {"app": "Spotify", "source": "spotify", "tracks": [
            {"title": "Harbour Lights", "artist": "The Fixture Band", "album": "Synthetic Tides", "durMs": 200000,
             "lyrics": ("synced", LRC_HARBOUR)},
            {"title": "River Test", "artist": "The Fixture Band", "album": "Synthetic Tides", "durMs": 180000,
             "lyrics": ("synced", LRC_RIVER)},
        ]},
        {"app": "Chrome", "source": "chrome", "tracks": [
            {"title": "Fixture video: building a desk panel", "artist": "Example Channel", "album": "",
             "durMs": 600000, "lyrics": None},
        ]},
    ],
    "linux": [
        {"app": "VLC", "source": "vlc", "tracks": [
            {"title": "River Test", "artist": "The Fixture Band", "album": "Synthetic Tides", "durMs": 180000,
             "lyrics": ("synced", LRC_RIVER)},
            {"title": "Live set (stream)", "artist": "", "album": "", "durMs": 0, "lyrics": None},
        ]},
    ],
    "macos": [
        {"app": "Apple Music", "source": None, "tracks": [
            {"title": "Quiet Morning", "artist": "Test Ensemble", "album": "Fixtures Vol. 2", "durMs": 241000,
             "lyrics": ("plain", PLAIN_MORNING)},
            {"title": "Harbour Lights", "artist": "The Fixture Band", "album": "Synthetic Tides", "durMs": 200000,
             "lyrics": ("synced", LRC_HARBOUR)},
        ]},
    ],
}


class MediaSim:
    KEEP_SPECTRUM = 3.0

    def __init__(self, agent, platform, picture):
        self.agent = agent
        self.picture = picture  # makes a PNG from a seed
        self.platform = platform if platform in PLAYLISTS else "linux"
        self.lock = threading.Lock()
        self.players = [dict(p, index=0, pos=30000.0 if i == 0 else 0.0, at=time.monotonic(), playing=i == 0,
                             volume=72 if i == 0 else 55, muted=False)
                        for i, p in enumerate(json.loads(json.dumps(PLAYLISTS[self.platform])))]
        self.current = 0
        self.master = {"volume": 40, "muted": False}
        self.art_seq = 1
        self.spectrum_until = 0.0

    # -- reading
    def _pos(self, p):
        track = p["tracks"][p["index"]]
        pos = p["pos"] + ((time.monotonic() - p["at"]) * 1000 if p["playing"] else 0)
        if track["durMs"] and pos >= track["durMs"]:
            # the song ended: the next one starts
            p["index"] = (p["index"] + 1) % len(p["tracks"])
            p["pos"], p["at"] = 0.0, time.monotonic()
            self.art_seq += 1
            return 0.0
        return pos

    def _snapshot(self):
        p = self.players[self.current]
        track = p["tracks"][p["index"]]
        pos = self._pos(p)
        track = p["tracks"][p["index"]]
        windows = self.platform == "windows"
        return {
            "app": p["app"], "title": track["title"], "artist": track["artist"], "album": track["album"],
            "playing": p["playing"], "posMs": int(pos), "durMs": track["durMs"],
            "artId": self.art_seq * 10 + self.current, "canSeek": track["durMs"] > 0, "playbackRate": 1.0,
            "players": len(self.players) if windows else 0, "playerIndex": self.current if windows else 0,
            "ageMs": random.randint(0, 600),
        }

    def _app_audio(self):
        p = self.players[self.current]
        if not p["source"]:
            return None
        return {"volume": p["volume"], "muted": p["muted"], "canControl": True}

    def state_fields(self):
        with self.lock:
            return {"media": self._snapshot(), "audio": dict(self.master, canControl=True),
                    "mediaAudio": self._app_audio()}

    def _widgets(self):
        config = self.agent.resources.get("config", {}).get("config", {})
        for page in config.get("pages") or []:
            if page.get("enabled") is False:
                continue
            for w in page.get("widgets") or []:
                yield page, w

    def _media_volume_allowed(self):
        return any(w.get("type") == "media" and (w.get("options") or {}).get("volume") is True for _, w in self._widgets())

    def spectrum_shown(self):
        return any(w.get("type") == "spectrum" for _, w in self._widgets())

    def spectrum_active(self):
        return self.platform != "macos" and time.monotonic() < self.spectrum_until

    def bands(self):
        t = time.monotonic()
        with self.lock:
            playing = any(p["playing"] for p in self.players)  # the whole computer's sound
        if not playing:
            return [0] * 48
        beat = (math.sin(t * 2 * math.pi * 2) + 1) / 2
        out = []
        for i in range(48):
            base = 78 - i * 1.15
            wobble = 14 * math.sin(t * (1.7 + i * 0.13) + i)
            out.append(int(max(0, min(100, base * (0.65 + 0.35 * beat) + wobble + random.uniform(-6, 6)))))
        return out

    # -- routes
    def get(self, path, query):
        """(status, body, content type) for a GET this simulation answers, or None."""
        if path == "/api/media":
            with self.lock:
                return 200, {"media": self._snapshot()}, None
        if path == "/api/art":
            with self.lock:
                snap = self._snapshot()
            return 200, self.picture("art:%s:%s" % (snap["app"], snap["title"]), 300, 300), "image/png"
        if path == "/api/lyrics":
            return 200, self._lyrics(query.get("widget", "")), None
        if path == "/api/spectrum":
            shown = self.spectrum_shown()
            if shown:
                self.spectrum_until = time.monotonic() + self.KEEP_SPECTRUM
            active = self.spectrum_active()
            return 200, {"shown": shown, "active": active, "fps": 30, "b": self.bands() if shown and active else None}, None
        return None

    def _lyrics(self, widget):
        page_id, _, widget_id = widget.partition("/")
        wanted = any(p.get("id") == page_id and w.get("id") == widget_id and w.get("type") == "lyrics"
                     and (w.get("options") or {}).get("lookup") is True for p, w in self._widgets())
        if not wanted:
            return {"status": "off", "title": None, "artist": None, "synced": None, "plain": None, "instrumental": False}
        with self.lock:
            p = self.players[self.current]
            track = p["tracks"][p["index"]]
        base = {"status": "ok", "title": track["title"], "artist": track["artist"] or None, "synced": None,
                "plain": None, "instrumental": False}
        kind = track["lyrics"]
        if kind is None:
            return dict(base, status="notfound")
        if kind[0] == "synced":
            return dict(base, synced=kind[1], plain="\n".join(l.split("]", 1)[-1].strip() for l in kind[1].splitlines()))
        return dict(base, plain=kind[1])

    def post(self, path, query):
        """(status, body) for a POST this simulation answers, or None."""
        if path == "/api/volume":
            return self._volume(self.master, query, master=True)
        if path == "/api/media/volume":
            if not self._media_volume_allowed():
                return 404, None
            with self.lock:
                p = self.players[self.current]
            if not p["source"]:
                status, body = self._volume(self.master, query, master=True)
                if body is not None:
                    body["perApp"] = False
                return status, body
            status, body = self._volume(p, query, master=False)
            if body is not None:
                body["perApp"] = True
            return status, body
        if path == "/api/media/select":
            if not self._media_volume_allowed():
                return 404, None
            if self.platform != "windows":
                return 400, None
            step = -1 if query.get("step", "1").startswith("-") else 1
            with self.lock:
                self.current = (self.current + step) % len(self.players)
                return 200, {"ok": True, "media": self._snapshot()}
        if path.startswith("/api/media/"):
            action = path[len("/api/media/"):]
            with self.lock:
                p = self.players[self.current]
                track = p["tracks"][p["index"]]
                now = time.monotonic()
                if action == "playpause":
                    p["pos"], p["at"], p["playing"] = self._pos(p), now, not p["playing"]
                elif action in ("next", "prev"):
                    p["index"] = (p["index"] + (1 if action == "next" else -1)) % len(p["tracks"])
                    p["pos"], p["at"], p["playing"] = 0.0, now, True
                    self.art_seq += 1
                elif action == "seek":
                    try:
                        ms = int(query.get("ms", ""))
                    except ValueError:
                        return 400, None
                    if not track["durMs"] or ms < 0:
                        return 400, None
                    p["pos"], p["at"] = float(min(ms, track["durMs"])), now
                else:
                    return 400, None
                return 200, {"ok": True, "media": self._snapshot()}
        return None

    def _volume(self, target, query, master):
        with self.lock:
            op = query.get("op")
            if op == "mute":
                target["muted"] = not target["muted"]
            elif op in ("up", "down"):
                target["volume"] = max(0, min(100, target["volume"] + (5 if op == "up" else -5)))
            elif "level" in query:
                try:
                    target["volume"] = max(0, min(100, int(query["level"])))
                except ValueError:
                    return 400, None
            else:
                return 400, None
            return 200, {"volume": target["volume"], "muted": target["muted"], "canControl": True}
