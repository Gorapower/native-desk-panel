# Proof record — S5 Media and audio (2026-12-08)

Build host: Mac mini over SSH, Xcode 27.2. Linux worker without Xcode. Simulators driven only through the T3
Device tools. No media was played, paused or seeked and no volume or audio device was changed on a real computer:
every control was exercised against the fake agent, and the stock agent was only read.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS, rebased on S10 and S8): `state.media`/`audio`/`mediaAudio` from Windows, Linux and macOS payloads (players and `playerIndex`, a stream without a length, a muted master, no per-app volume on macOS, no audio backend, broken fields that cost nothing else); the playhead (sample age counted in and capped, small drift kept, medium drift eased, seeks and other songs snap, a seek held until the agent agrees or 2.5 s pass, play/pause shown at once, playback rate); every route (`/api/media/playpause`, `next`, `prev`, `seek?ms=`, `select?step=±1`, `/api/volume?level=`/`op=`, `/api/media/volume?level=`/`op=`), each one POST to its own host only and never sent again after a lost answer; refusals explained (404 without the widget's opt-in, 400 on a computer that cannot switch players, 500 from the app's mixer); the per-app answer falling back to the master volume; art, lyrics, spectrum and `/api/media` read over the pinned transport; LRC parsing (tags, repeated lines, gaps), the lit line following the position and moving at once after a seek, per-player offsets, tap-to-seek targets, what the lyrics widget shows for each status; spectrum band merging, fall and peak caps, palettes and options; `spectrum` stream frames | `Fixtures/synthetic/media/` (Windows, Linux, macOS, written from `A/Models.cs`, `A/LyricsService.cs` and `Program.cs`) and `Fixtures/stock-0.10.19/media/` | 464 run, 462 passed, 2 skipped (the stock tests without a link) |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17e / iOS 27.2 | Same | 417 run, 415 passed, 2 skipped (before the S8 rebase) |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17e / iOS 27.2 | none | 11 passed, among them the registry contract (S5 registers only `media`, `lyrics`, `volume`, `spectrum`) |
| `curl` against the stock agent (GETs, plus one `select`) | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated `HOME`/config with a Now playing (`volume` on), a Synced lyrics (lookup off) and a Spectrum widget; no playerctl, no audio backend | `GET /api/media` = `{"media":null}`; `GET /api/spectrum` = `{"shown":true,"active":false,"fps":30,"b":null}` (Linux levels switch off); `GET /api/lyrics?widget=home/ly` = `status: off`; `GET /api/art` 404; `state.media`/`audio`/`mediaAudio` null; `POST /api/media/select?step=1` 400 (Linux cannot switch players). Recorded in `stock-0.10.19/media/` |
| App on iPhone 17e (iOS 27.2) and iPad mini (A17 Pro, iOS 27.0) | Fake agents on Linux over the LAN, `--config synthetic/config/media.json`: **Studio PC** `--os windows` (iPhone), **Mac Studio** `--os macos` (iPad) | Screens below; each action checked in the agents' action logs |

## Actions and where they landed

| Done in the app | Agent log |
| --- | --- |
| iPhone, Studio PC: tap the lyric line "Counting boats that never call" (1:36.0, widget offset 300 ms) | `POST /api/media/seek?ms=95700` 200 (the lit line moved there at once) |
| iPhone: tap the player counter `‹ 1 / 2 ›` | `POST /api/media/select?step=1` 200: Chrome shown, `2 / 2`, its own volume (55) in the row, lyrics "No lyrics found" for the video |
| iPhone, Volume widget: +, mute, unmute, a tap in the middle of the bar | `POST /api/volume?op=up`, `op=mute`, `op=mute`, `level=50` (each once) |
| iPhone, small tiles: two quick taps on the 2×2 Volume bar | `POST /api/volume?level=14`, then `level=89` (both sent, in order) |
| iPhone: drag the position thumb on the 4×2 Now playing and on the 6×4 one | `POST /api/media/seek?ms=43000`, `…ms=110000` (compact) and `…ms=66000` (full size), one each on release |
| iPhone: page swipes across the Volume bar (portrait and landscape) | nothing (before the fix the bar took the swipe and sent `level=95` and `level=0`; it now sets a level on a tap or after a short hold) |
| iPad, Mac Studio: Volume up, Next track | Mac Studio: `POST /api/volume?op=up`, `POST /api/media/next`; Studio PC (also running): nothing |

Gated on what the agent reports: the macOS agent sends no `mediaAudio` and `players: 0`, so the iPad shows no player
counter and the opted-in row shows the master volume; its spectrum answer says `active: false` and every Spectrum
widget says "This computer cannot read its audio levels"; the widget with lookup off says so instead of asking.

| iPhone portrait: Music (Windows, per-app volume, timed lyrics) | Listen (master volume, Volume, Spectrum, lookup off) | Spectrum styles |
| --- | --- | --- |
| ![](iphone-portrait-music.png) | ![](iphone-portrait-listen.png) | ![](iphone-portrait-bars.png) |

| iPhone landscape: Music | Listen | Spectrum |
| --- | --- | --- |
| ![](iphone-landscape-music.png) | ![](iphone-landscape-listen.png) | ![](iphone-landscape-bars.png) |

| iPhone portrait: stock default and minimum sizes (Now playing 4×2 and 6×4, Volume 2×3 and 2×2, Lyrics 3×2, Spectrum 2×1) | iPhone landscape: same page |
| --- | --- |
| ![](iphone-portrait-small.png) | ![](iphone-landscape-small.png) |

| iPad portrait: macOS, plain lyrics | macOS spectrum (no analyzer) | iPad landscape: Listen | Music |
| --- | --- | --- | --- |
| ![](ipad-portrait-music-macos.png) | ![](ipad-portrait-bars-macos.png) | ![](ipad-landscape-listen-macos.png) | ![](ipad-landscape-music-macos.png) |

Found on the way: the position slider without a `step` (and inside a `TimelineView`) never reported the end of a drag on iOS 27, so it showed "Seek to …" and sent nothing; it now moves in whole seconds and is redrawn by a timer.

Review: 5 rounds with gpt-6.2-sol; fixed volume writes bound to the gesture and the player shown, one queue for levels, cancelled holds, short tiles keeping volume and seek, steady spectrum frames, lyrics lookup changes, cover retries, upstream notices.

Not covered here: Spotify and Plex libraries, Discord and OBS (S10); the phone's own player as a source (EX-2); the
panel background tinted by the album colour (the widget tints its own card; the page background belongs to S13's
`App/Display/`); audio device selection and per-app mixers beyond Now playing's own row are the S6 deck widgets.
