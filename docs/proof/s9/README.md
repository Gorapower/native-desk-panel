# Proof record — S9 agent-fed integrations (2026-12-08)

Reviewed with gpt-6.2-sol (3 rounds). Review fixed a crash on pushed numbers beyond `Int`, matched MQTT sliders and
toggles to the agent's own rules (decimal steps, `DataIsOn`), made Home Assistant, dashboard and photo widgets follow
option changes, tied the camera's Screen badge to the frame shown, and tightened the fake agent's fixture overrides.
Declined as a follow-up: pausing the camera behind the night screen (widgets get no night signal without changing S2/S13
files).

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode. Simulators driven only
through the T3 Device tools.

No Docker, Home Assistant, MQTT broker, Slack, GitHub account, website, printer, camera, Immich album, calendar or
Steam account was connected or acted on. Live behaviour against those services is **pending real-host validation**
(see the end of this page). The fixtures for live data are synthetic, written from the agent 0.10.19 C# records and the
web panel (`Fixtures/synthetic/<area>/`); the off states and refusals were recorded from a stock agent
(`Fixtures/stock-0.10.19/agent-fed/`).

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): decoding and rules of Docker (rows, filter, stopped, tones, readings, action paths), Home Assistant (state words, switchable domains, item `control`, legacy list, batched `ids=`, dashboard addresses and paths), MQTT (status lines, `mqttActions` offered only with `control`, slider snapping, toggle state, `widget=` path, every refusal code), pushed values (`pushView` styles, levels, gauge, list), Slack (text rule, refresh answers), clipboard history (Windows-only, recording, `widget=`), GitHub (review requests, CI and review state, links built from repo and number), GitHub stars, websites (detail, selection, auto-hide), Klipper/OctoPrint/Bambu cards (time left, layers, temperatures, error codes), camera (`config.cameras`, every `{state}` answer and pacing), photo frame (list, order, interval, name path), calendar (all-day dates, Next up, Agenda), Steam (friends order, lines, library tiles, favourites, launch rules and codes); a 403 is "Not allowed on the computer."; a lost answer is never resent | Stock 0.10.19 answers and synthetic fixtures | 494 run, 491 passed, 3 skipped (the stock tests without a link); after review and rebasing on S4: 530 run, 527 passed, 3 skipped |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17 / iOS 27.2 | Same | 494 run, 0 failed, 3 skipped; after rebasing on S4: 530 run, 0 failed, 3 skipped |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17 / iOS 27.2 | none | 11 passed, among them the registry contract (S9 registers only its own 21 types) |
| `StockIntegrationsTests` with `NDP_STOCK_S9_PAIR_LINK` (macOS → Linux over the LAN) | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated `HOME`/config, no integration set up | Passed. Paired over the Wi-Fi port, decoded every S9 route, got the agent's refusals (Docker and Home Assistant 400 with their text, MQTT 403 shown as "Not allowed on the computer: this widget may not send this action.", clipboard 403, Steam launch 400 `code: off`), camera 404 `{state: unknown}`; a value sent to the webhook API (`POST /api/push/ndp-s9-check`) reached the session: `STOCK-S9 docker.available=true mqtt=off calendar.updated=1796744945285 push=passed level=ok` |
| Capture with `curl` | Same stock agent, local port | The answers in `Fixtures/stock-0.10.19/agent-fed/` (see its README), including `POST /api/push/build` and the `GET /api/push` that followed |
| App on iPhone 17 and iPad mini, portrait and landscape | Fake agent on Linux over the LAN: `--os windows --config synthetic/config/agent-fed.json --resource work=synthetic/github/work-github.json` (eight pages, all 21 S9 types) | Screenshots below; the actions in the next table were read back from the fake agent's action log |

## Actions in the app and what the agent received

| Done in the app | Fake agent log |
| --- | --- |
| Docker: tap backup-job, Start | `POST /api/docker/9b8a7c6d5e4f/start` 200; the row turned green, the header went from 4/7 to 5/7 running |
| Home Assistant: tap Desk lamp | `POST /api/ha/toggle/light.desk_lamp` 200; the tile went to Off |
| MQTT: Garage door (ask first) tapped twice | First tap showed "Tap again to send" and sent nothing; second: `POST /api/mqtt/action/garage-door?widget=home%2Fmq` 200, once |
| MQTT: Desk lamp toggle after `curl localhost:18767/mqtt/deny` | `POST /api/mqtt/action/desk-lamp?widget=home%2Fmq` 403 `code: not-allowed`; the widget said "Not allowed on the computer: this widget may not send this action." |
| Game library (iPad): Tiny Farm Tales tapped twice | First tap: "Tap again to play"; second: `POST /api/steam/launch?id=1145360&widget=steam%2Fgames` 200; the tile showed "Playing now" ([screenshot](ipad-portrait-game-launch-ask-first.png)) |

Every command went once to the host whose page it was on. The Home Assistant dashboard (`hadash`) loaded the fake
agent's simulated dashboard from `config.homeAssistant` in its web view; the camera showed the generated frames; the
photo frame showed the file name the agent returned for that widget.

## Screenshots

iPhone 17, landscape: [home](iphone-landscape-1-home.png), [pushed](iphone-landscape-2-pushed.png),
[work](iphone-landscape-3-work.png), [GitHub](iphone-landscape-4-github.png), [printers](iphone-landscape-5-printers.png),
[cameras](iphone-landscape-6-cameras.png), [calendar](iphone-landscape-7-calendar.png), [Steam](iphone-landscape-8-steam.png).

iPhone 17, portrait: [home](iphone-portrait-1-home.png), [pushed](iphone-portrait-2-pushed.png),
[work](iphone-portrait-3-work.png), [GitHub](iphone-portrait-4-github.png), [printers](iphone-portrait-5-printers.png),
[cameras](iphone-portrait-6-cameras.png), [calendar](iphone-portrait-7-calendar.png), [Steam](iphone-portrait-8-steam.png).

iPad mini, landscape: [home](ipad-landscape-1-home.png), [pushed](ipad-landscape-2-pushed.png),
[work](ipad-landscape-3-work.png), [GitHub](ipad-landscape-4-github.png), [printers](ipad-landscape-5-printers.png),
[cameras](ipad-landscape-6-cameras.png), [calendar](ipad-landscape-7-calendar.png), [Steam](ipad-landscape-8-steam.png).

iPad mini, portrait: [home](ipad-portrait-1-home.png), [pushed](ipad-portrait-2-pushed.png),
[work](ipad-portrait-3-work.png), [GitHub](ipad-portrait-4-github.png), [printers](ipad-portrait-5-printers.png),
[cameras](ipad-portrait-6-cameras.png), [calendar](ipad-portrait-7-calendar.png), [Steam](ipad-portrait-8-steam.png).

## Pending real-host validation

- Docker or Podman with real containers and the agent's `control` switch on.
- Home Assistant entities and toggles with a real server and token; the dashboard widget against a real Home
  Assistant (its own sign-in in the web view; plain `http://` works for `.local` names and IP addresses, which App
  Transport Security exempts).
- An MQTT broker with subscriptions and actions (buttons, toggles, sliders).
- Slack with a user token; GitHub with `gh` signed in (review requests, CI) and GitHub stars from api.github.com.
- Website checks, Klipper/Moonraker, OctoPrint and Bambu Lab printers.
- IP cameras through ffmpeg and the screen camera on Windows; a photo folder and an Immich album.
- ICS calendars; Steam with a Web API key; a Steam library and games from other launchers; clipboard history on Windows.

## Not done here

- Own games (shortcut tiles from the library widget's `games` option) are not shown; they run their shortcut through
  S6's deck and are listed as a follow-up.
- The Home Assistant dashboard's web view takes horizontal swipes over it (like the upstream panel's frame); swipe
  elsewhere on the page to turn it.
