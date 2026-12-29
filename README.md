# Native Desk Panel

An independent, open-source, fully native SwiftUI app for iPhone and iPad that connects to computers running the
[PhoneBox](https://github.com/ersinkoc/phonebox) desktop agent. It pairs over Wi-Fi with the agent's own pairing
flow, shows the pages each computer's agent sets up for this device (12 × 6 grid, tablet rows, upright layouts,
paging that wraps, page bar and overview), and each computer's status and live metrics (CPU, GPU, memory, disks,
network) with native Swift Charts, including clear stale and offline states. Every stock widget type has a native
view except the two that iOS cannot support (Next alarm and the phone's own app list). Several computers can be shown
at once (**All Computers**).

This project is a client only. The desktop agent stays upstream and unmodified; you install it from the PhoneBox
project. Native Desk Panel is not affiliated with or endorsed by PhoneBox.

| iPhone | iPad |
| --- | --- |
| ![The stock System page on iPhone](docs/images/iphone-system-page.png) | ![The stock System page on iPad](docs/images/ipad-system-page.png) |
| ![Live metrics on iPhone](docs/images/iphone-metrics.png) | ![Live metrics on iPad](docs/images/ipad-metrics.png) |

## What it supports

The app speaks the stock agent's Wi-Fi protocol, kept per computer in its own `HostConnection` and `HostSession`:

- **Pairing**: links from the agent's QR code (`https://ersinkoc.github.io/phonebox/pair/#v=1…`), `phonebox://pair?…`
  links and this app's own `nativedeskpanel://pair?…` scheme; `POST /api/pair/claim` over TLS pinned to the
  certificate fingerprint in the link, with the one-time code.
- **Live data**: `GET /api/stream` (server-sent events: `state` every second, `event`, `work`, `spectrum`) with the
  agent's Wi-Fi key as a Bearer token, falling back to `GET /api/state?ev=<seq>` every second while the stream is down
  and replaying `?ev=0` after an agent restart; `GET /api/config` (reloaded when `cfgVersion` changes and every 60 s),
  `/api/push`, `/api/work`, `/api/approvals` and `/api/quotas`.
- **Pages** for this device (`X-PhoneBox-Device`): the 12 × 6 grid, tablet rows, upright layouts, home page, page bar,
  overview, events (`notify`, `goto`, rules, countdowns) and the rules pause.
- **Widgets** (153 of the 155 stock types): system and processes, time and personal (timers, notes, checklists),
  media and audio, shortcuts and the Control Deck, trackpad, AI coding sessions and permission prompts, Discord, OBS,
  Spotify and Plex, agent-fed integrations (Docker, Home Assistant, MQTT, Slack, GitHub, printers, cameras, Steam…),
  phone-fetched web data and Custom HTML, Smart Stack, phone battery, dictation. Every command is a POST sent once to
  the computer whose page shows it, never retried; a refusal (403, 404, 501) is explained by the app, and commands that
keep the agent's reason (Control Deck, services) show it.
- **Display**: themes, keep-awake with power standby, the night screen and AOD, idle dim, pixel shift, flashlight,
  brightness, orientation and Guided Access, from each computer's display settings.
- **USB cable** (iPhone, agent 0.9.30+): while in front the app listens on `127.0.0.1:8765` for the agent's
  `IosUsbBridge` (`PhoneBox-USB 1 …` / `AUTH <HMAC>` / `GO`) and sends that computer's requests over the cable first,
  with the same pinned TLS and key, falling back to Wi-Fi when it is unplugged.
- **macOS phone bridge** (macOS agents, 0.9.30+): text copied on the Mac reaches this device's clipboard while the app
  is in front; a Paste button and the Share extension send text to a computer picked by name.
- **Phone extras**: battery reports for the agent's charge guard, Wake-on-LAN, haptics; 24 languages, following each
  computer's `display.language`.

What each upstream feature maps to, and its verification status, is in
[docs/feature-matrix.md](docs/feature-matrix.md); the protocol and release notes are in
[docs/agent-compatibility.md](docs/agent-compatibility.md).

## Agent versions checked

| Agent version | How it was checked |
| --- | --- |
| 0.10.19 (Linux x64 release zip) | Fixtures recorded from the stock agent for each area that has agent routes, and live runs of the four stock-agent tests against an isolated agent (pairing, pinned TLS, stream and live events, the USB relay with a simulated dialer, the Control Deck with harmless marker shortcuts, battery report, agent-fed reads, a webhook push); both simulators paired with it for All Computers |
| 0.10.13 (Linux x64 release zip) | The same four stock-agent tests (2026-12-08); routes added in 0.10.14 (`/api/websites`, the equalizer) are absent, as expected |
| 0.10.14 – 0.10.18 | Source reading only: every change after 0.10.13 is additive |
| 0.11.1 computer notifications | Source reading only: `notify` with `source: "computer"` is shown and listed for the session, never stored on the phone (fixture written from the agent's source) |
| Windows and macOS agents | Not run: their own features are checked against fixtures written from the agent's source |
| Gorapower/phonebox fork (main `6f45960c`) | T3 Code rows and the Summary layout of AI sessions, from fixtures written from the fork; stock agents send neither and behave as before |

Details: [docs/verification.md](docs/verification.md). Open checks (Windows and macOS agents, live services, a real
pointer, Tailscale, physical devices) and other open items: [docs/pending-validation.md](docs/pending-validation.md).

## Pairing and several computers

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

A window that shows one computer fails over: when that computer answers nothing for 30 seconds, the
window shows the first other paired computer that answers and goes back to your pick once it answers again (checked
every 15 seconds); a request is never resent to another computer. All Computers never fails over. Each computer's
connection settings take extra addresses (tried first) and can search this device's Wi-Fi network for the computer's
certificate, on request or (opt-in) automatically. Forgetting a computer deletes its key, its addresses and this
device's widget and overview data for it.

| iPad, two computers side by side | iPhone |
| --- | --- |
| ![All Computers on iPad](docs/images/ipad-all-computers.png) | ![All Computers on iPhone](docs/images/iphone-all-computers.png) |

## Requirements

- iOS and iPadOS **17.0** or later (deployment target 17.0), one universal app.
- Building: macOS with Xcode (tested with Xcode 27.2) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).
  The `.xcodeproj` is generated from `project.yml` and not checked in.

## Layout

```
project.yml                 XcodeGen definition of the app and its app-hosted tests
App/Sources                 SwiftUI app: host list, pairing, pages, widgets, overlays, display, All Computers
App/Resources               string catalogs (24 languages)
App/Tests                   app-hosted tests (Keychain, URL scheme, widget registry)
ShareExtension              "Native Desk Panel" in the share sheet (sends text to a computer)
Packages/DeskPanelKit       core logic: protocol, pinned transport, host-scoped state + unit tests and fixtures
Tools/fake-agent            fixture-driven fake agent (Python standard library + openssl)
Tools/usb-dialer            plays the agent's USB relay side against a Simulator (no cable needed)
Tools/l10n                  string catalog tool (missing, apply, check)
Tools/mac-remote.sh         build and test on a Mac, over SSH from Linux or directly on it
docs                        feature matrix, agent compatibility, decisions, verification, pending validation
```

See [AGENTS.md](AGENTS.md) for the project rules, where things live and the exact build, test and simulator steps
(`## Proof`). Design decisions and their reasons: [docs/decisions.md](docs/decisions.md).

## License

MIT, see [LICENSE](LICENSE). Some files are adapted from PhoneBox (MIT, © 2026 Ersin KOÇ); their notices are kept
in those files and in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). Any further code copied from PhoneBox must
keep its upstream notice in the same way. "PhoneBox" is the upstream project's name; this app uses its own name,
icon and bundle identifier (`io.github.gorapower.nativedeskpanel`).
