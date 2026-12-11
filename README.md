# Native Desk Panel

An independent, open-source, fully native SwiftUI app for iPhone and iPad that connects to computers running the
[PhoneBox](https://github.com/ersinkoc/phonebox) desktop agent. It pairs over Wi-Fi with the agent's own pairing
flow, shows the pages each computer's agent sets up for this device (12 × 6 grid, tablet rows, upright layouts,
paging that wraps, page bar and overview), and each computer's status and live metrics (CPU, GPU, memory, disks,
network) with native Swift Charts, including clear stale and offline states. Every stock widget type has a native
view except the two that iOS cannot support (Next alarm and the phone's own app list). Phase 1 status:
[docs/phase-1-handoff.md](docs/phase-1-handoff.md).

This project is a client only. The desktop agent stays upstream and unmodified; you install it from the PhoneBox
project. Native Desk Panel is not affiliated with or endorsed by PhoneBox.

| iPhone | iPad |
| --- | --- |
| ![Live metrics on iPhone](docs/proof/iphone-3-metrics-live.png) | ![Live metrics on iPad](docs/proof/ipad-4-sidebar-metrics.png) |

## PhoneBox compatibility

The app speaks the stock agent's Wi-Fi protocol:

- pairing links from the agent's QR code (`https://ersinkoc.github.io/phonebox/pair/#v=1…`), `phonebox://pair?…`
  links, and this app's own `nativedeskpanel://pair?…` scheme;
- `POST /api/pair/claim` over TLS pinned to the certificate fingerprint in the link, with the one-time code;
- `GET /api/stream` (server-sent events: `state` every second, `event`, `work`, `spectrum`) with the agent's Wi-Fi
  key as a Bearer token, falling back to `GET /api/state?ev=<seq>` every second while the stream is down and
  replaying `?ev=0` after an agent restart;
- `GET /api/config` (reloaded when `cfgVersion` changes and every 60 s), `/api/push`, `/api/work`, `/api/approvals`
  and `/api/quotas`, kept per computer in its own `HostSession`; the config's pages for this device (`X-PhoneBox-Device`),
  home page and page navigation settings drive the panel;
- `POST /api/rules/pause?minutes=` from the overview, sent once and never retried;
- system widgets (Metric tile, Gauge, Chart, Memory & disks, GPU details, Top processes, Processes, All apps, App
  console, Command, Device batteries, On air, Meeting status) from each computer's `state` and its 120 s history,
  showing only the readings that computer reports; `GET /api/procs`, `/api/procs/detail`, `/api/apps`,
  `/api/console`, `/api/batteries` and `/api/widget/<page>/<widget>` while a widget shows; `POST /api/procs/kill`,
  `/api/apps/open` and `/api/console/<profile>/<slot>` sent once, after a confirmation for ending a process, to the
  computer whose page shows the widget; and the agent update notice (`state.update`) on the Connection screen;
- the iPhone USB cable relay of `IosUsbBridge` (agent 0.9.30+): while in front, the app listens on `127.0.0.1:8765`,
  answers each agent pipe with a fresh nonce (`PhoneBox-USB 1 …` / `AUTH <HMAC>` / `GO`), and sends that computer's
  requests over the cable first, with the same pinned TLS and key, falling back to Wi-Fi when it is unplugged.
- the macOS phone bridge (agent 0.9.30+, macOS agents): per computer, `GET /api/bridge/stream` with `Last-Event-ID`
  puts text copied on the Mac on this device's clipboard while the app is in front; a `PasteButton` and the Share
  extension ("Native Desk Panel" in the share sheet, the computer picked by name) send text with
  `POST /api/bridge/clipboard`, once, never retried. 403 (switch off), 501 (not a Mac) and a refused key are shown.
- Discord, OBS, Spotify and Plex widgets (agent 0.6.3+ for OBS status, 0.8.0+ deck, 0.9.13+ Discord, 0.9.28+ Plex,
  0.10.14+ Spotify library): reads of `/api/discord*`, `/api/obs`, `/api/controls/obs`, `/api/controls/spotify/state`
  and `/library`, `/api/controls/plex/state` while a widget is on screen; their commands sent once to the computer whose
  page shows them; Discord favourites written with `POST /api/widget/{page}/{widget}/discord-favorite` over the loaded
  settings version (409 asks to try again). Controls follow what the agent reports (`control`, `joinControl`, `share`,
  `chat`…); a 403 reads "Not allowed on the computer."

| Agent version | How it was checked |
| --- | --- |
| 0.10.19 (Linux x64 release zip) | Fixtures recorded from the stock agent (`stock-0.10.19/state/`, `sse/`: live stream with events, config change, restart and `?ev=0` replay); live runs of the integration tests (again at the phase 1 gate) against an isolated stock agent (pair, pinned TLS, wrong pin refused, `/api/state`, wrong key refused, `/api/stream` over the pinned session, config matching `cfgVersion`, a notification delivered live, and the stream over the USB relay with a test dialer in usbmuxd's place, then back on Wi-Fi); `/api/config` recorded with all 31 templates, an upright page, tablet rows and per-phone pages (`stock-0.10.19/config/`), and the rules pause answers; Control Deck answers (`stock-0.10.19/deck/`: `/api/controls/state` and `/levels`, `/api/run` 400/429/500, refused push-to-talk and power) and a live run of the deck client against an isolated agent (a test shortcut by tap, long press, toggle, cycle and value, each writing a marker file in a scratch folder). A real cable with usbmuxd is not checked yet (needs a physical iPhone). Bridge routes: the Linux release answers both with 501 `{"error":"not supported on this system"}` and a wrong key with 403 (`stock-0.10.19/bridge/`); the macOS bridge itself is checked against the fake agent and fixtures written from `A/BridgeApi.cs`, not a stock macOS agent; panel events (`stock-0.10.19/events/`): two phones' streams and `?ev=0` answers with `notify` (levels, sound, vibrate, page, countdown), `goto` (countdown, targeted `devices[]` left out of the other phone's stream and poll, `step` next/prev), `refresh`, `reload`, a push rule's held `goto` and its `back`, and `state.rules` while active and while paused. System widgets: `/api/state` (with `ping` and `update`), `/api/procs`, `/api/procs/detail`, `/api/apps`, `/api/batteries`, `/api/console` (200 unsupported, 404 not on this phone), a Command widget's output and `POST /api/procs/kill` on a throwaway process (200, then 409 when gone) recorded from the stock agent (`stock-0.10.19/system/`), and the app paired with it showed its system page and the 0.10.20 update notice; Windows and macOS payloads are written from `A/SystemMonitor.cs`, `A/Gpus.cs` and `A/PrivacyMonitor.cs` (`synthetic/system/`); integrations (`stock-0.10.19/integrations/`): `/api/obs`, `/api/controls/obs`, `/api/discord` (and `/sounds`, `/share`, `/chat`), Spotify state and library, Plex state with nothing configured, their refusals (400 / `ok:false` / `discord-favorite` 409 and 400), and the Wi-Fi gate's 403 for settings-only paths; live Discord, OBS, Spotify and Plex are not checked (no account connected); AI permission prompts (`stock-0.10.19/ai/`): `/api/approvals` with a high-risk Bash card and a question with options and typed answers raised by synthetic Claude Code hook requests (no real coding agent), the answers' statuses (`always` not offered → 404, `allow` → 200, again → 404, a typed answer → 200), `approval` / `approval-done` events and a withdrawal; sessions, quotas and llama-swap with data are written from `A/SessionMonitor.cs`, `A/QuotaMonitor.cs` and `A/CodexBar.cs` (`synthetic/ai/`) Media (S5): `GET /api/media`, `/api/spectrum` (levels switch off), `/api/lyrics` (lookup off), `/api/art` 404 and a refused `POST /api/media/select` recorded from the stock Linux agent with no player (`stock-0.10.19/media/`); players, per-app volume, lyrics and spectrum frames are checked against the fake agent and fixtures written from `A/Models.cs` and `A/LyricsService.cs` (`synthetic/media/`); no media or volume was changed on a real computer; phone-side Note and Checklist writes (`stock-0.10.19/edits/`): a note saved over the loaded version (200 `{version}`), the same write over the old version (409), a checklist add (200 `{version, items}`), a remove whose `expect` no longer matches (409 `the list changed`), a write over an older version (409), no version (400) and an unknown widget (404), and the config that holds the new text and items; agent-fed integrations (S9, `stock-0.10.19/agent-fed/`): Docker, Home Assistant, MQTT, Slack, clipboard, GitHub stars, websites, printers, camera, photos, calendar and Steam answers with nothing set up, their refusals (Docker and Home Assistant 400, MQTT and clipboard 403, Steam launch 400 `code: off`) and a webhook push (`POST /api/push/build`); a live run of the S9 reads, refusals and a pushed value against an isolated agent over its Wi-Fi port (`StockIntegrationsTests`); live services are not checked (none connected); phone extras (S16, `stock-0.10.19/phone/`, `StockPhoneIntegrationTests`): a battery report `POST /api/phone/battery?level=63&plugged=true&viewWidth=852&viewHeight=393` taken by the charge guard (`GET /api/charge` shows `phone.level 63, plugged true`), `GET /api/wake/macs` and the claim's `macs`, and a dictation refused with 403 `typing is off` (nothing typed); no Wake-on-LAN packet was sent to a real machine; web data (S11, `stock-0.10.19/web/`): `/api/feeds` with one working and one broken feed, `/api/stocks` and `/api/stocks/minutes` for a three-symbol watchlist, `/api/guba` (200, and 404 for a code no widget shows) and a refused `POST /api/feeds/open` (400 `{error}`); the phone-fetched services (Open-Meteo, Hacker News, Frankfurter, CoinGecko) are tested from responses recorded from the services (`synthetic/web/recorded/`); Trackpad (S7): with the trackpad's control off the stock Linux agent refuses both the WebSocket upgrade and `POST /api/trackpad` with an empty 403 (`stock-0.10.19/trackpad/`); frames, POST fallback and the socket's life are checked against the fake agent's recorder; a real pointer is not checked (pending real-host validation) |
| Gorapower/phonebox fork, main 6f45960c (PRs #1, #2) | AI sessions rows with tool `t3` (T3 Code threads: project, status, model, a title only when shared) and the sessions widget's `layout: "summary"`, from fixtures written from the fork's `T3Sessions.cs` and `widgets/basic.js` (`synthetic/ai/work-t3.json`, `synthetic/config/ai-summary.json`); a live run against the fork is not checked. Both are read from what the agent sends, not from a version: stock agents send neither and behave as before, and any other layout value is Grid |
| 0.10.19, phase 2 (2026-12-11) | All Computers: an isolated stock Linux agent and a fake agent paired together on both simulators; favorite actions (`POST /api/run/{id}`) reached only the computer they named (the stock agent's log and marker files), the stock agent stopped (`SIGSTOP`) and resumed while the other kept updating ([docs/proof/p2/README.md](docs/proof/p2/README.md)) |
| 0.10.13 (Linux x64 release zip) | Phase 1 gate (2026-12-08): the four stock-agent tests run against an isolated agent with `NDP_STOCK_AGENT_VERSION=0.10.13` (pairing, pinned TLS, stream and live event, USB relay leg, deck runs, battery report, agent-fed reads and a webhook push); routes added in 0.10.14 (`/api/websites`, the equalizer) are absent there, as expected |
| 0.10.14 – 0.10.18 | Claimed from source reading only (`docs/agent-compatibility.md`: every change after 0.10.13 is additive); not run |

To pair, turn on **Wi-Fi & Tailscale** in the agent's settings and choose **Pair a phone over Wi-Fi**, then scan
the QR code (on a device) or paste the link under it, check that the check code matches, and tap **Pair**. The
computer's key, address list and certificate pin are stored in the iOS Keychain, one item per computer.

Several computers can be paired and remembered. **All Computers** (in the list once two are paired) shows them at
the same time: on iPad side by side, on iPhone as compact rows with one computer's full card at a time. Each card
shows that computer's connection status, CPU, memory, GPU, temperature and network (disk and uptime on request), the
permission prompts and AI sessions waiting for you, a few favorite actions, and, when its data stops updating, a
stale or offline marker with the time of the last update. A favorite runs once, after a confirmation that names the
computer, on that computer only: an action for a computer that is offline is not sent, and is never redirected or
retried elsewhere. Favorites, shown metrics, hidden computers and card order are kept on this device for each
computer. Tapping **Open** shows that computer's own pages; on iPad a computer can also open in a window of its own.

A window that shows one computer keeps the phase 1 failover: when that computer answers nothing for 30 seconds, the
window shows the first other paired computer that answers and goes back to your pick once it answers again (checked
every 15 seconds); a request is never resent to another computer. All Computers never fails over. Each computer's
connection settings take extra addresses (tried first) and can search this device's Wi-Fi network for the computer's
certificate, on request or (opt-in) automatically. Forgetting a computer deletes its key, its addresses and this
device's widget and overview data for it.

| iPad, two computers side by side | iPhone |
| --- | --- |
| ![All Computers on iPad](docs/proof/p2/ipad-06-landscape-full.png) | ![All Computers on iPhone](docs/proof/p2/iphone-01-overview-portrait.png) |

Phase 2 status: [docs/phase-2-handoff.md](docs/phase-2-handoff.md).

## Requirements

- iOS and iPadOS **17.0** or later (deployment target 17.0), one universal app.
- Building: macOS with Xcode (tested with Xcode 27.2) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).
  The `.xcodeproj` is generated from `project.yml` and not checked in.

## Layout

```
project.yml                 XcodeGen definition of the app and its app-hosted tests
App/Sources                 SwiftUI app: host list, pairing, pages and widget registry, metrics
App/Tests                   app-hosted tests (Keychain)
Packages/DeskPanelKit       core logic: protocol, pinned transport, host-scoped state + unit tests and fixtures
Tools/fake-agent            fixture-driven fake agent (Python standard library + openssl)
Tools/usb-dialer            plays the agent's USB relay side against a Simulator (no cable needed)
Tools/mac-remote.sh         build and test on a Mac over SSH from Linux
docs/proof                  simulator screenshots and the proof record
```

See [AGENTS.md](AGENTS.md) for the project rules and exact build, test and simulator steps.

## License

MIT, see [LICENSE](LICENSE). Some files are adapted from PhoneBox (MIT, © 2026 Ersin KOÇ); their notices are kept
in those files and in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). Any further code copied from PhoneBox must
keep its upstream notice in the same way. "PhoneBox" is the upstream project's name; this app uses its own name,
icon and bundle identifier (`io.github.gorapower.nativedeskpanel`).
