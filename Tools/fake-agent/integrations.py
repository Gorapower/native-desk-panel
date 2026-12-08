"""Simulated Discord, OBS, Spotify and Plex for the fake agent (slice S10).

Nothing here talks to a real Discord, OBS, Spotify or Plex: the starting states are the synthetic fixtures under
Fixtures/synthetic/{discord,obs,spotify,plex}/ (written from the agent 0.10.19 C# records), and every POST only
changes this simulation and is recorded in the fake agent's action log (`/actions`, "ACTION <name>: POST ...").

Routes (same shapes and statuses as the stock agent):
  GET  /api/obs                      {enabled, snapshot, control}; timers count while live/recording
  POST /api/obs/{record,pause,stream,mic,scene?scene=}       200 {ok} / 400 {error}
  GET  /api/controls/obs             the OBS deck (inputs, sources, transitions, replay, virtual camera)
  POST /api/controls/obs/{volume,mute,source,scene,transition,duration,record,pause,stream,replay,save-replay,camera}
                                     200 {ok, error, lease}
  GET  /api/discord, /api/discord/chat, /api/discord/sounds, /api/discord/share[?apps=true]
  POST /api/discord/{mute,deafen,inputmode,leave,join?channel=}, /sound?id=&guild=, /share/{app,pick,stop},
       /chat/choose, /chat/open, /watch?guilds=            200 {ok} / 400 {error[, code]}
  POST /api/widget/{page}/{widget}/discord-favorite?kind=&id=&on=&version=   200 {version} / 400 / 404 / 409
  GET  /api/controls/spotify/state, /api/controls/spotify/library?view=&id=&page=
  POST /api/controls/spotify/action/{play-queued,play-playlist,play-track,favorite}
  GET  /api/controls/plex/state;  POST /api/controls/plex/action/play-queued?id=
Control switches (control port): /obs/off|on, /obs/control/off|on, /discord/off|on, /discord/control/off|on,
/discord/ping?title=&body=, /spotify/off|on, /spotify/reconnect, /plex/off|on.
"""

import copy
import json
import os
import time
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
SYNTH = os.path.join(HERE, "..", "..", "Packages", "DeskPanelKit", "Tests", "DeskPanelKitTests", "Fixtures", "synthetic")


def load(name):
    with open(os.path.join(SYNTH, name)) as f:
        return json.load(f)


def now_ms():
    return int(time.time() * 1000)


class Integrations:
    PREFIXES = ("/api/obs", "/api/controls/obs", "/api/discord", "/api/controls/spotify", "/api/controls/plex")

    def __init__(self, agent):
        self.agent = agent
        # OBS
        self.obs_enabled = True
        self.obs_control = True
        status = load("obs/obs-status.json")
        self.obs = status["snapshot"]
        deck = load("obs/controls-obs.json")
        self.obs_inputs = deck["inputs"]
        self.obs_sources = {s: copy.deepcopy(deck["sources"]) for s in self.obs["scenes"]}
        self.obs_transitions = deck["transitions"]
        self.obs_transition, self.obs_duration = deck["transition"], deck["duration"]
        self.obs_replay = {"available": True, "active": False}
        self.obs_camera = {"available": True, "active": False}
        t = time.monotonic()
        self.stream_started = t - self.obs["streamMs"] / 1000 if self.obs["streaming"] else None
        self.record_started = t - self.obs["recordMs"] / 1000 if self.obs["recording"] else None
        self.record_paused_ms = None
        # Discord
        self.discord = load("discord/discord.json")
        base = now_ms()
        for i, n in enumerate(self.discord["snapshot"]["notifications"]):
            n["ts"] = base - [60_000, 5 * 60_000, 5 * 3600_000][i % 3]  # two recent pings, one too old to show
        self.discord_chat = load("discord/discord-chat.json")
        for i, m in enumerate(self.discord_chat["messages"]):
            m["ts"] = base - (len(self.discord_chat["messages"]) - i) * 90_000
        self.discord_sounds = load("discord/discord-sounds.json")
        self.discord_share = {"active": False, "name": None}
        self.discord_apps = load("discord/discord-share-apps.json")["apps"] if agent.args.os == "windows" else []
        self.discord_last = None
        self.chat_channel = None  # chosen with /api/discord/chat/choose; None follows the voice channel
        self.watched = []
        # Spotify and Plex
        self.spotify_on = True
        self.spotify_reconnect = False
        self.spotify = load("spotify/spotify-state.json")
        self.spotify_saved = []
        self.plex_on = True
        self.plex = load("plex/plex-state.json")
        actions = load("spotify/deck-actions.json")
        agent.deck.state.setdefault("actions", []).extend(actions)

    # ---------------------------------------------------------------- helpers
    def handles(self, path):
        return path.startswith(self.PREFIXES) or (path.startswith("/api/widget/") and path.endswith("/discord-favorite"))

    @staticmethod
    def ok():
        return 200, {"ok": True}

    @staticmethod
    def deck_ok(error=None):
        return 200, {"ok": error is None, "error": error, "lease": None}

    # ---------------------------------------------------------------- reads
    def get(self, path, q):
        with self.agent.lock:
            if path == "/api/obs":
                return 200, {"enabled": self.obs_enabled, "snapshot": self.obs_snapshot(), "control": self.obs_control}
            if path == "/api/controls/obs":
                return 200, self.obs_deck()
            if path == "/api/discord":
                return 200, self.discord_status()
            if path == "/api/discord/chat":
                if not self.discord["chat"]:
                    return 200, {"enabled": False}
                body = copy.deepcopy(self.discord_chat)
                if self.chat_channel:
                    body.update(channel=self.chat_channel, voice=False, callName=None)
                if q.get("picker") == "true":
                    body["messages"] = []
                    body["picker"] = True
                    if q.get("guild"):
                        body["channels"] = [{"id": "13%s%02d" % (q["guild"][-15:], i), "name": n, "unread": i == 1}
                                            for i, n in enumerate(["general", "raids", "memes"])]
                return 200, body
            if path == "/api/discord/sounds":
                if not self.discord["snapshot"]["channelId"]:
                    return 200, {"ready": False, "code": "noCall", "control": self.discord["control"]}
                return 200, {**copy.deepcopy(self.discord_sounds), "control": self.discord["widgetControl"]}
            if path == "/api/discord/share":
                if not self.discord["share"] and not self.discord["shareState"]:
                    return 200, {"enabled": False}
                apps = q.get("apps") == "true" and self.discord["widgetControl"]
                return 200, {"enabled": True, "ready": True, "inCall": bool(self.discord["snapshot"]["channelId"]),
                             "active": self.discord_share["active"], "name": self.discord_share["name"] if apps else None,
                             "apps": copy.deepcopy(self.discord_apps) if apps else None}
            if path == "/api/discord/img":
                return 404, None
            if path == "/api/controls/spotify/state":
                if not self.spotify_on:
                    return 200, {"connected": False, "error": "Connect Spotify in desktop settings"}
                body = copy.deepcopy(self.spotify)
                if self.spotify_reconnect:
                    body["libraryReconnect"] = True
                return 200, body
            if path == "/api/controls/spotify/library":
                return 200, self.spotify_library(q)
            if path == "/api/controls/plex/state":
                if not self.plex_on:
                    return 200, load("plex/plex-state-error.json")
                return 200, copy.deepcopy(self.plex)
        return 404, None

    def obs_snapshot(self):
        s = copy.deepcopy(self.obs)
        t = time.monotonic()
        s["connected"] = self.obs_enabled
        s["streamMs"] = int((t - self.stream_started) * 1000) if self.stream_started else 0
        if self.record_started:
            s["recordMs"] = self.record_paused_ms if self.record_paused_ms is not None else int((t - self.record_started) * 1000)
        else:
            s["recordMs"] = 0
        return s

    def obs_deck(self):
        if not self.obs_enabled:
            return {"connected": False, "error": "Configure the OBS connection in desktop settings"}
        s = self.obs_snapshot()
        return {"connected": True, "scene": s["scene"], "scenes": s["scenes"], "inputs": copy.deepcopy(self.obs_inputs),
                "sources": copy.deepcopy(self.obs_sources.get(s["scene"], [])), "streaming": s["streaming"],
                "recording": s["recording"], "recordPaused": s["recordPaused"], "streamMs": s["streamMs"],
                "recordMs": s["recordMs"], "transitions": copy.deepcopy(self.obs_transitions),
                "transition": self.obs_transition,
                "duration": None if self.obs_transition == "Cut" else self.obs_duration,
                "replayAvailable": self.obs_replay["available"],
                "replayActive": self.obs_replay["active"] if self.obs_replay["available"] else None,
                "cameraAvailable": self.obs_camera["available"],
                "cameraActive": self.obs_camera["active"] if self.obs_camera["available"] else None}

    def discord_status(self):
        body = copy.deepcopy(self.discord)
        if not body["enabled"]:
            return load("discord/discord-off.json")
        return body

    def spotify_library(self, q):
        if not self.spotify_on:
            return {"connected": False, "error": "Connect Spotify in desktop settings"}
        if self.spotify_reconnect:
            return {"connected": True, "reconnect": True, "error": "Reconnect Spotify to allow playlists"}
        view, page = q.get("view"), int(q.get("page") or 0)
        if view == "playlists":
            if page > 1:
                return {"connected": False, "error": "No more items"}
            return load(f"spotify/spotify-library-playlists-{page}.json")
        if view == "liked":
            return load("spotify/spotify-library-liked-0.json") if page == 0 else {"connected": False, "error": "No more items"}
        if view == "playlist":
            pid = q.get("id") or ""
            listed = [p["id"] for n in (0, 1) for p in load(f"spotify/spotify-library-playlists-{n}.json")["items"]]
            if pid not in listed:
                return {"connected": False, "error": "That item is no longer available; refresh the list"}
            if pid.endswith("02"):  # one playlist "made by Spotify": its tracks are not listed
                return load("spotify/spotify-library-playlist-note.json")
            n = int(pid[-2:])
            items = [{"id": "spotify:track:%s" % ("X" * 18 + "%04d" % (n * 10 + i)), "name": f"Track {i + 1} of Playlist {n + 1}",
                      "artist": "Fixture Artist", "image": None} for i in range(8)]
            return {"connected": True, "items": items, "more": False}
        return {"connected": False, "error": "Unknown Spotify library view"}

    # ---------------------------------------------------------------- commands
    def post(self, path, q):
        with self.agent.lock:
            if path.startswith("/api/controls/obs/"):
                return self.obs_deck_act(path.rsplit("/", 1)[1], q)
            if path.startswith("/api/obs/"):
                return self.obs_act(path.rsplit("/", 1)[1], q)
            if path.startswith("/api/widget/"):
                return self.favorite(path, q)
            if path.startswith("/api/discord/"):
                return self.discord_act(path[len("/api/discord/"):], q)
            if path.startswith("/api/controls/spotify/action/"):
                return self.spotify_act(path.rsplit("/", 1)[1], q)
            if path.startswith("/api/controls/plex/action/"):
                return self.plex_act(path.rsplit("/", 1)[1], q)
        return 404, None

    def toggle_record(self):
        s, t = self.obs, time.monotonic()
        s["recording"] = not s["recording"]
        s["recordPaused"] = False
        self.record_paused_ms = None
        self.record_started = t if s["recording"] else None

    def toggle_pause(self):
        s, t = self.obs, time.monotonic()
        if not s["recording"]:
            return "recording is not active"
        if s["recordPaused"]:
            self.record_started = t - self.record_paused_ms / 1000
            self.record_paused_ms = None
        else:
            self.record_paused_ms = int((t - self.record_started) * 1000)
        s["recordPaused"] = not s["recordPaused"]
        return None

    def toggle_stream(self):
        s = self.obs
        s["streaming"] = not s["streaming"]
        self.stream_started = time.monotonic() if s["streaming"] else None

    def obs_act(self, action, q):
        if not self.obs_control:
            return 400, {"error": "controlling OBS is turned off in the widget's settings"}
        if not self.obs_enabled:
            return 400, {"error": "OBS is not connected"}
        if action == "record":
            self.toggle_record()
        elif action == "pause":
            error = self.toggle_pause()
            if error:
                return 400, {"error": error}
        elif action == "stream":
            self.toggle_stream()
        elif action == "mic" and self.obs.get("micMuted") is not None:
            self.obs["micMuted"] = not self.obs["micMuted"]
            for i in self.obs_inputs:
                if i["id"] == self.obs.get("micName"):
                    i["muted"] = self.obs["micMuted"]
        elif action == "scene" and q.get("scene") in self.obs["scenes"]:
            self.obs["scene"] = q["scene"]
        else:
            return 400, {"error": "unknown action"}
        return self.ok()

    def obs_deck_act(self, action, q):
        if not self.obs_control:
            return self.deck_ok("Enable OBS control in the widget's desktop settings")
        if not self.obs_enabled:
            return self.deck_ok("OBS is not connected")
        did, value, enabled = q.get("id"), q.get("value"), q.get("enabled") == "true"
        unavailable = "This OBS control is unavailable"
        if action == "volume":
            item = next((i for i in self.obs_inputs if i["id"] == did and i["volume"] is not None), None)
            if not item or value is None or not value.isdigit() or not 0 <= int(value) <= 100:
                return self.deck_ok(unavailable)
            item["volume"] = int(value)
        elif action == "mute":
            item = next((i for i in self.obs_inputs if i["id"] == did and i["muted"] is not None), None)
            if not item:
                return self.deck_ok(unavailable)
            item["muted"] = enabled
            if did == self.obs.get("micName"):
                self.obs["micMuted"] = enabled
        elif action == "source":
            item = next((s for s in self.obs_sources.get(self.obs["scene"], []) if str(s["id"]) == did), None)
            if not item:
                return self.deck_ok(unavailable)
            item["enabled"] = enabled
        elif action == "scene" and did in self.obs["scenes"]:
            self.obs["scene"] = did
        elif action == "transition" and any(t["transitionName"] == did for t in self.obs_transitions):
            self.obs_transition = did
        elif action == "duration" and value and value.isdigit() and 50 <= int(value) <= 10000:
            self.obs_duration = int(value)
        elif action == "record":
            self.toggle_record()
        elif action == "pause":
            if self.toggle_pause():
                return self.deck_ok(unavailable)
        elif action == "stream":
            self.toggle_stream()
        elif action == "replay" and self.obs_replay["available"]:
            self.obs_replay["active"] = not self.obs_replay["active"]
        elif action == "save-replay" and self.obs_replay["active"]:
            pass
        elif action == "camera" and self.obs_camera["available"]:
            self.obs_camera["active"] = not self.obs_camera["active"]
        else:
            return self.deck_ok(unavailable)
        return self.deck_ok()

    def discord_act(self, action, q):
        st, s = self.discord, self.discord["snapshot"]
        if action == "watch":
            ids = [g for g in (q.get("guilds") or "").split(",") if g.isdigit() and 15 <= len(g) <= 21][:10]
            self.watched = ids
            return 200, {"watched": ids}
        if action == "sound":
            if not s["channelId"]:
                return 400, {"error": "not in a voice channel", "code": "noCall"}
            if not st["widgetControl"]:
                return 400, {"error": "controlling Discord is turned off", "code": "off"}
            if not any(x["id"] == q.get("id") for x in self.discord_sounds["sounds"]):
                return 400, {"error": "unknown sound", "code": "unknown"}
            return self.ok()
        if action.startswith("share/"):
            op = action[len("share/"):]
            if op == "stop":
                if not (st["control"] or st["widgetControl"]):
                    return 400, {"error": "control is off", "code": "control"}
                self.discord_share.update(active=False, name=None)
                return self.ok()
            if not st["share"]:
                return 400, {"error": "control is off", "code": "control"}
            if not s["channelId"]:
                return 400, {"error": "not in a call", "code": "noCall"}
            if self.discord_share["active"]:
                return 400, {"error": "already sharing", "code": "sharing"}
            if op == "app":
                app = next((a for a in self.discord_apps if str(a["pid"]) == q.get("pid")), None)
                if not app:
                    return 400, {"error": "that app is gone", "code": "gone"}
                self.discord_share.update(active=True, name=app["name"])
                return self.ok()
            if op == "pick":
                return 400, {"error": "Discord opened its own picker", "code": "notDirect"}
            return 400, {"error": "unknown", "code": "unknown"}
        if action == "chat/choose":
            if not st["chat"]:
                return 400, {"error": "the chat is turned off"}
            channel = q.get("channel") or ""
            if channel == "voice":
                self.chat_channel = None
                return self.ok()
            guild = next((sv for sv in self.discord_chat["servers"] if channel.startswith("13" + sv["id"][-15:])), None)
            if not guild or not channel[-2:].isdigit() or int(channel[-2:]) > 2:
                return 400, {"error": "unknown channel"}
            name = ["general", "raids", "memes"][int(channel[-2:])]
            self.chat_channel = {"id": channel, "name": name, "guild": guild["name"], "voice": False}
            return self.ok()
        if action == "chat/open":
            if not st["chatControl"]:
                return 400, {"error": "controlling Discord is turned off in the widget's settings"}
            return self.ok()
        if not st["enabled"] or not s["connected"]:
            return 400, {"error": "Discord is not connected"}
        refused = {"error": "controlling Discord is turned off in the widget's settings and in Settings › General › Discord"}
        if action in ("mute", "deafen", "leave"):
            if not st["control"]:
                return 400, refused
            if action == "mute":
                s["muted"] = not s["muted"]
                if not s["muted"]:
                    s["deafened"] = False
            elif action == "deafen":
                s["deafened"] = not s["deafened"]
                s["muted"] = s["deafened"] or s["muted"]
            else:
                if not s["channelId"]:
                    return 400, {"error": "unknown action"}
                self.discord_last = s["channelId"]
                s.update(channelId=None, channelName=None, channelKind=None, members=[])
                self.discord_share.update(active=False, name=None)
            self.me_state()
            return self.ok()
        if action in ("inputmode", "join"):
            if not st["joinControl"]:
                return 400, refused
            if action == "inputmode":
                if s["inputMode"] is None:
                    return 400, {"error": "Discord has not reported its input mode yet"}
                s["inputMode"] = "PUSH_TO_TALK" if s["inputMode"] == "VOICE_ACTIVITY" else "VOICE_ACTIVITY"
                return self.ok()
            channel = next((c for c in s["channels"] if c["id"] == q.get("channel")), None)
            if not channel:
                return 400, {"error": "unknown action"}
            me = {"id": "200000000000000001", "name": s["user"], "muted": s["muted"], "deafened": s["deafened"],
                  "avatar": None, "speaking": False}
            others = channel.get("people") or []
            s.update(channelId=channel["id"], channelName=channel["name"], channelKind="voice", members=[me] + copy.deepcopy(others))
            return self.ok()
        return 400, {"error": "unknown action"}

    def me_state(self):
        s = self.discord["snapshot"]
        for m in s["members"]:
            if m["name"] == s["user"]:
                m["muted"], m["deafened"] = s["muted"], s["deafened"]

    def favorite(self, path, q):
        parts = path.split("/")  # ['', 'api', 'widget', page, widget, 'discord-favorite']
        page_id, widget_id = urllib.parse.unquote(parts[3]), urllib.parse.unquote(parts[4])
        version, kind, fid, on = q.get("version"), q.get("kind"), q.get("id") or "", q.get("on", "true") != "false"
        if not version:
            return 400, {"error": "version is missing"}
        if kind not in ("guild", "channel"):
            return 400, {"error": "kind must be guild or channel"}
        if not (fid.isdigit() and 1 <= len(fid) <= 24):
            return 400, {"error": "not a Discord id"}
        channels = self.discord["snapshot"]["channels"]
        known = {c["id"] for c in channels} | {c.get("guildId") for c in channels}
        if on and fid not in known:
            return 400, {"error": "unknown server or channel"}
        config = self.agent.resources.get("config", {}).get("config", {})
        widget = next((w for p in config.get("pages", []) if p["id"] == page_id for w in p.get("widgets", []) if w["id"] == widget_id), None)
        if not widget:
            return 404, {"error": "widget not found"}
        if widget["type"] != "discord":
            return 400, {"error": "option not allowed"}
        if version != self.agent.cfg_version:
            return 409, {"error": "The settings changed on the computer; reload them and try again"}
        options = widget.get("options") or {}
        key = "favGuilds" if kind == "guild" else "favChannels"
        items = [x for x in options.get(key, []) if x != fid]
        if on:
            if fid in options.get(key, []):
                return 200, {"version": self.agent.cfg_version}
            if len(items) >= 30:
                return 400, {"error": "too many favourites"}
            items.append(fid)
        elif fid not in options.get(key, []):
            return 200, {"version": self.agent.cfg_version}
        options[key] = items
        widget["options"] = options
        self.agent.cfg_version = str(int(time.time() * 1000))
        return 200, {"version": self.agent.cfg_version}

    def spotify_act(self, action, q):
        if not self.spotify_on:
            return self.deck_ok("Connect Spotify in desktop settings")
        sid = q.get("id") or ""
        if action == "favorite":
            current = self.spotify.get("current")
            if not current:
                return self.deck_ok("No Spotify item is playing")
            self.spotify_saved.append(current["id"])
            return self.deck_ok()
        if action == "play-queued":
            queue = self.spotify["queue"]
            index = next((i for i, x in enumerate(queue) if x["id"] == sid), None)
            if index is None:
                return self.deck_ok("That queue item is no longer available")
            self.spotify["current"] = queue[index]
            self.spotify["queue"] = queue[index + 1:]
            self.spotify["playing"] = True
            return self.deck_ok()
        if action in ("play-playlist", "play-track"):
            if self.spotify_reconnect:
                return self.deck_ok("Reconnect Spotify to allow playlists")
            name = "Playlist" if action == "play-playlist" else "Track"
            self.spotify["current"] = {"id": sid, "name": f"{name} from the library", "artist": "Fixture Artist", "image": None}
            self.spotify["playing"] = True
            return self.deck_ok()
        return self.deck_ok("Unknown Spotify control")

    def plex_act(self, action, q):
        if not self.plex_on:
            return self.deck_ok("Connect Plex in desktop settings")
        if action != "play-queued":
            return self.deck_ok("Unknown Plex control")
        queue = self.plex["queue"]
        index = next((i for i, x in enumerate(queue) if x["id"] == q.get("id")), None)
        if index is None:
            return self.deck_ok("That queue item is no longer available")
        self.plex["current"] = queue[index]
        self.plex["queue"] = queue[index + 1:]
        self.plex["playing"] = True
        return self.deck_ok()

    # ---------------------------------------------------------------- scenario switches (control port)
    def control(self, path, q):
        with self.agent.lock:
            st = self.discord
            if path in ("/obs/off", "/obs/on"):
                self.obs_enabled = path.endswith("on")
            elif path in ("/obs/control/off", "/obs/control/on"):
                self.obs_control = path.endswith("on")
            elif path in ("/discord/off", "/discord/on"):
                st["enabled"] = path.endswith("on")
            elif path in ("/discord/control/off", "/discord/control/on"):
                on = path.endswith("on")
                st.update(control=on, joinControl=on, widgetControl=on, chatControl=on, share=on)
            elif path == "/discord/ping":
                st["snapshot"]["notifications"].insert(0, {"ts": now_ms(), "title": q.get("title", "Alex (#general, Friends)"),
                                                           "body": q.get("body", "")})
                del st["snapshot"]["notifications"][20:]
            elif path in ("/spotify/off", "/spotify/on"):
                self.spotify_on = path.endswith("on")
            elif path == "/spotify/reconnect":
                self.spotify_reconnect = not self.spotify_reconnect
            elif path in ("/plex/off", "/plex/on"):
                self.plex_on = path.endswith("on")
            else:
                return False
        return True
