# Proof record — S10 Discord, OBS, Spotify and Plex (2026-12-08)

Reviewed with gpt-6.2-sol (4 rounds; approved). Review added the chat channel picker, stricter OBS and share gating, a 20 s
budget for Spotify and Plex, and safer library paging; each fix was rechecked in the Simulator (rows marked "after review").

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode. Simulators driven only
through the T3 Device tools.

No Discord, OBS, Spotify or Plex account or program was connected or acted on. Live behaviour against those services
is **pending real-host validation** (see the end of this page).

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): decoding of `/api/obs`, `/api/controls/obs`, `/api/discord`, `/chat`, `/sounds`, `/share`, `/api/controls/spotify/state`, `/library`, `/api/controls/plex/state`; every command path (ids percent-encoded); 400 `{error}`, 200 `{ok:false}`, 403, 404, 501 and a lost answer (sent once, never again); per-host, per-path feeds with backoff; OBS timers; Discord servers and favourites filter, watch list, soundboard order, ping parsing and clearing, mentions, quick view; favourite write (path, 200/409/400/403, the returned version used until the config reloads); Spotify library paging (cap, duplicates, reconnect, notes, retry times); playlist widgets through S6's action groups | Stock 0.10.19 answers (`Fixtures/stock-0.10.19/integrations/`) and fixtures written from the agent's C# records (`Fixtures/synthetic/{obs,discord,spotify,plex}/`) | 318 run, 316 passed, 2 skipped (the stock tests without a link); after rebasing on S3 and S13: 387 run, 385 passed, 2 skipped |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17 / iOS 27.2 | Same | 315 passed, 2 skipped; after rebasing on S3 and S13: 385 passed, 2 skipped |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17 / iOS 27.2 | none | 9 passed, among them the registry contract (S10 registers only its own 18 types); after rebasing on S3 and S13: 11 passed |
| Capture with `curl` | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated `HOME`/config, OBS, Discord, Spotify and Plex not configured, a page with `obs`, `discord`, `media-queue`, `spotify-library`, `plex-queue`, `obs-scenes` | Off states of every read; refusals: `POST /api/obs/record` 400 "controlling OBS is turned off…", `/api/controls/obs/record` 200 `ok:false`, `/api/discord/mute` 400, Spotify `favorite` and Plex `play-queued` `ok:false`, `discord-favorite` 409 on a stale version and 400 without one. Over the Wi-Fi port with the paired key: the same reads; `/api/controls/plex/check`, `/plex/playlists`, `/api/obs-test` 403 with no body (shown as "Not allowed on the computer."); any `Origin` 403 |
| App on iPhone 17 and iPad mini, portrait and landscape | Fake agent on Linux over the LAN, `--os windows --config synthetic/config/streaming.json` (six pages, all 18 S10 types) | Screenshots below; each action in the next table was read back from the fake agent's action log |

## Actions in the app and what the agent received

| Done in the app | Fake agent log |
| --- | --- |
| Discord: Mute (twice) | `POST /api/discord/mute` 200, once per tap; the button turned to Unmute and back |
| Soundboard sheet: airhorn | `POST /api/discord/sound?id=1400000000000000001&guild=1000000000000000001` 200 |
| Screen share sheet: Choose on the computer | `POST /api/discord/share/pick` 400 `code: notDirect`, shown as "Discord opened its own picker on the computer." |
| Screen share sheet: Firefox (Windows app list) | `POST /api/discord/share/app?pid=4312` 200; the sheet said "Sharing Firefox"; the bar showed LIVE and Stop |
| Chat sheet: Channel → Big Server → #raids (after review) | `GET /api/discord/chat?picker=true&guild=…` listed the text channels; `POST /api/discord/chat/choose?channel=1300000000000000201` 200; the chat switched to #raids ([picker](iphone-portrait-discord-chat-picker.png), [chosen](iphone-portrait-discord-chat-chosen.png)) |
| Chat picker: Follow the voice channel (offered in or out of a call; the picker reads `?picker=true` only, so no message is marked seen) | `POST /api/discord/chat/choose?channel=voice` 200 |
| Playlists (after review: 20 s, single attempt): Focus mix | `POST /api/controls/command/action?id=pl-focus` 200 |
| Bar: Stop screen share | `POST /api/discord/share/stop` 200 |
| Favourites: star a server, then a channel | `POST /api/widget/voice/dc2/discord-favorite?kind=guild&id=…&on=true&version=1796725162958` 200 → `{version: …588480}`; the next star went over `version=1796725588480` 200 |
| OBS scenes (deck): Camera; OBS Studio: Desk | `POST /api/controls/obs/scene?id=Camera` 200; `POST /api/obs/scene?scene=Desk` 200 |
| OBS with control off on the agent | buttons disabled and dimmed with "Control is off…"; tapping a scene sent nothing |
| Spotify queue: Take It Slow | `POST /api/controls/spotify/action/play-queued?id=spotify%3Atrack%3A0sNOF9WDwhWunNAHPD3Baj` 200 |
| Library: open Playlist 4, tap Track 1, Play playlist | `play-track?id=…0030&playlist=spotify%3Aplaylist%3A…03` 200; `play-playlist?id=spotify%3Aplaylist%3A…03` 200 |
| Library: Liked songs, tap a song | `play-track?id=spotify%3Atrack%3ATT…02` 200 (no `playlist`) |
| Library (iPad): Load more | page 1 appended (Playlist 51–57, one duplicate dropped); Load more gone at the end ([screenshot](ipad-portrait-spotify-load-more.png)) |
| Plex queue: Morning Light; Plex playlists: Chill evening | `POST /api/controls/plex/action/play-queued?id=10433` 200; `POST /api/controls/command/action?id=plex-12345` 200 (the `ids` option hid the third playlist) |
| Spotify "reconnect", Plex player off on the agent | the library shows "Reconnect Spotify to allow playlists"; the Plex queue shows the agent's reason |

### Each control reaches only the computer whose page it is on (iPhone, two agents paired)

A second fake agent, **Linux Box** (`--os linux`, own port and key), paired beside **Studio PC**:

| Done in the app | Studio PC log | Linux Box log |
| --- | --- | --- |
| On Linux Box: Mute, then OBS scene Camera | none | `POST /api/discord/mute` 200, `POST /api/obs/scene?scene=Camera` 200 |
| On Studio PC: Deafen | `POST /api/discord/deafen` 200 | none |

## Screenshots

| | iPhone 17 portrait | iPhone 17 landscape | iPad mini portrait | iPad mini landscape |
| --- | --- | --- | --- | --- |
| Discord, ping ticker, quick view | ![](iphone-portrait-1-discord.png) | ![](iphone-landscape-1-discord.png) | ![](ipad-portrait-1-discord.png) | ![](ipad-landscape-1-discord.png) |
| Current-channel bar, Discord "Side by side" | ![](iphone-portrait-2-voice.png) | ![](iphone-landscape-2-voice.png) | ![](ipad-portrait-2-voice.png) | ![](ipad-landscape-2-voice.png) |
| OBS Studio, recording, replay, virtual camera, scenes | ![](iphone-portrait-3-obs.png) | ![](iphone-landscape-3-obs.png) | ![](ipad-portrait-3-obs.png) | ![](ipad-landscape-3-obs.png) |
| OBS mixer, sources, transition | ![](iphone-portrait-4-obs-mixer.png) | ![](iphone-landscape-4-obs-mixer.png) | ![](ipad-portrait-4-obs-mixer.png) | ![](ipad-landscape-4-obs-mixer.png) |
| Spotify queue, library, favourites, playlists | ![](iphone-portrait-5-spotify.png) | ![](iphone-landscape-5-spotify.png) | ![](ipad-portrait-5-spotify.png) | ![](ipad-landscape-5-spotify.png) |
| Plex queue and playlists | ![](iphone-portrait-6-plex.png) | ![](iphone-landscape-6-plex.png) | ![](ipad-portrait-6-plex.png) | ![](ipad-landscape-6-plex.png) |

Gating (iPhone landscape): [OBS control off](iphone-landscape-gated-obs.png), [Discord control off](iphone-landscape-gated-discord.png),
[Spotify needs reconnecting](iphone-landscape-gated-spotify.png).

## Pending real-host validation

- Discord: a real Discord client (voice, mute, deafen, join, input mode, soundboard, screen share on Windows, chat).
- OBS Studio with obs-websocket: scenes, mixer, sources, recording, streaming, replay buffer, virtual camera.
- Spotify (an account listed in a Development Mode app): queue, library pages, saving, playing; covers from `i.scdn.co`.
- Plex with Caldera Amp: queue and playlists.

The covers in the screenshots are placeholders: the fixtures' cover addresses do not exist on Spotify's image host.
