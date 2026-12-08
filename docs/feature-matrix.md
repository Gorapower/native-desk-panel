# Phase 1 feature matrix

Every feature group the upstream Android app offers, mapped to the behavior this native iPhone and iPad client
reproduces, the agent surface it depends on, where it works on the desktop side, and how iOS does it.
The protocol details are in [agent-compatibility.md](agent-compatibility.md); the order of work is in
[parity-plan.md](parity-plan.md).

## How to read this page

**Source.** Upstream `ersinkoc/phonebox` at `93f0f1f2` (agent code identical to tag v0.10.19). Upstream's Android
app is a native shell around a web panel (`android/app/src/main/assets/www`); the panel holds the widget and page
behavior, the shell holds the phone hardware features. Citations are paths relative to the upstream root;
`A/` = `agent/PhoneBox.Agent/`, `www/` = `android/app/src/main/assets/www/`,
`kt/` = `android/app/src/main/java/net/oxog/phonebox/deskpanel/`.

**Since.** The first agent tag that contains the feature, found with `git log -S` and `git tag --contains`.
`≤0.6.2` means the feature predates the widget catalog file that appeared in v0.6.2. Every row was read in the
v0.10.19 source; where no earlier tag was traced, the column says `0.10.19 (verified)`.

**Hosts.** Desktop OS the agent runs on: `W` Windows, `L` Linux, `M` macOS. `◐` means partial or needing an
extra tool on that OS; an absent letter means the feature is not available there. Source: `docs/SETUP.md`
"What works where", `docs/CONTROL-DECK.md` "Platforms", and the OS guards in the agent code.

**Status.**

| Status | Meaning |
|---|---|
| **Supported target** | Reproducible on iOS with public APIs. Phase 1 builds it |
| **iOS exception** | Not possible on iOS (or not possible against the stock agent). The technical reason and evidence are in [iOS exceptions](#ios-exceptions) |
| **Needs investigation** | Possible in part, or blocked on an entitlement or a fact we have not confirmed. Tracked in [Investigation items](#investigation-items) |

"Not possible" and "not yet implemented" are kept apart: **nothing in this repository is implemented yet** (as of `main` at `8e01c3c`), so
every supported-target row is also "not yet implemented". The **Slice** column says which [parity slice](parity-plan.md)
implements it. A row never becomes an iOS exception because it is hard or late.

## Pairing and transport

| ID | Feature | Client behavior to reproduce | Agent endpoint or message | Since | Hosts | iOS approach | Status | Slice |
|---|---|---|---|---|---|---|---|---|
| PT-1 | QR and link pairing | Scan the QR from Settings › Pair a phone over Wi-Fi, or paste the link; show the computer name and the `XXXX XXXX` check code; pair only after the user confirms | Link `https://ersinkoc.github.io/phonebox/pair/#v=1&pc=&fp=&port=&h=&c=` (`A/Pairing.cs:83-89`) | 0.9.8 | W L M | VisionKit `DataScannerViewController` or AVFoundation metadata scanner; paste field for the Simulator. Accept only private and Tailscale IPv4 hosts, as `ios/PhoneBox/PhoneBoxKit/Sources/PhoneBoxKit/PairLink.swift` does | Supported target | S0 |
| PT-2 | Claim and store | Pin the link's fingerprint, `POST /api/pair/claim`, check the answer's fingerprint, store name, hosts, port, MACs and token | `POST /api/pair/claim {"code"}` → `{pc,port,token,fingerprint,hosts,macs}`; 403 on any failure (`A/Program.cs:1880-1899`) | 0.9.8 (`macs` 0.9.25) | W L M | Keychain item per host, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` | Supported target | S0; `macs` in S16 |
| PT-3 | Certificate pinning | Trust only the agent certificate whose DER SHA-256 equals the stored pin; no system-trust fallback | Self-signed ECDSA P-256, no SAN (`A/Lan.cs:17-39`) | 0.6.0 | W L M | `URLSessionDelegate` server-trust challenge comparing the leaf DER hash; same delegate for SSE and WebSocket tasks | Supported target | S0 |
| PT-4 | Phone identity headers | Send token, app version, platform, stable device id and model on every request | `Authorization`, `X-PhoneBox-App`, `X-PhoneBox-Platform: ios`, `X-PhoneBox-Device`, `X-PhoneBox-Model`; never `Origin` (`A/RequestGate.cs:25-40,109-123`, `A/Lan.cs:210`) | 0.6.3; `Platform` 0.9.30 | W L M | Per-install id in the Keychain or `UserDefaults`; model from `UIDevice` | Supported target | S0 |
| PT-5 | Wi-Fi and Tailscale | Reach the computer at any paired address, LAN or Tailscale, and report which one answers | Wi-Fi listener `:8766`, off by default; enabling needs an agent restart (`A/Config.cs:481-482`) | 0.6.0 | W L M | `URLSession` to each host in order; Local Network usage string; Tailscale is the user's own VPN app on the phone | Supported target | S0 (LAN); S14 (Tailscale) |
| PT-6 | Connection settings | Add manual addresses per computer and, opt-in, search the local subnet for the computer's certificate when every address fails | none (client probes with the pin) (`kt/AgentLink.kt:131-314`, `kt/MainActivity.kt:627-694`) | 0.10.19 (verified) | W L M | `getifaddrs` for the Wi-Fi subnet, pinned TLS probes, backoff | Supported target | S14 |
| PT-7 | USB cable (iPhone) | Use the cable when the agent dials in; fall back to Wi-Fi when unplugged; show "USB cable: Connected" | usbmuxd → phone `127.0.0.1:8765`, `PhoneBox-USB 1 <nonce>` / `AUTH <hmac>` / `GO`, then TLS to the Wi-Fi listener (`A/IosUsbBridge.cs`) | 0.9.30 (0.10.0 recommended) | W◐ L◐ M | `NWListener` on loopback 8765 with the HMAC handshake, as `ios/PhoneBox/PhoneBox/USB/USBLink.swift`; foreground only. Windows needs Apple Mobile Device Support, Linux needs usbmuxd | Supported target | S15 |
| PT-8 | Android USB extras | Pair over the cable without Wi-Fi, wake the phone and open the panel on plug-in, install or update the app over adb | `GET /api/pair` (USB tunnel only), `adb` commands (`A/AdbReverse.cs`, `A/UsbLink.cs:104-106`) | 0.6.0 | W L M | None: the agent cannot run adb against an iPhone | iOS exception (EX-12) | — |
| PT-9 | Transport indicator | Show whether the current computer is reached over USB, Wi-Fi or not at all | client-side (`kt/MainActivity.kt:1239`) | 0.10.19 (verified) | W L M | Report from the client's own transport | Supported target | S15 |

## Status and metrics

| ID | Feature | Client behavior to reproduce | Agent endpoint or message | Since | Hosts | iOS approach | Status | Slice |
|---|---|---|---|---|---|---|---|---|
| ST-1 | Connection state | "Computer not connected" overlay with last-seen state kept on screen; reconnect quietly | stream or poll failures | ≤0.6.2 | W L M | Overlay view per host session | Supported target | S0 |
| ST-2 | Live stream | Update every second from the event stream | `GET /api/stream` SSE: `state`, `event`, `work`, `spectrum` (`A/Program.cs:1142-1226`) | 0.6.3 | W L M | `URLSession.bytes(for:)` line reader on the pinned session; reconnect on foreground | Supported target | S1 |
| ST-3 | Polling fallback | Poll every 1 s while the stream is down, back off 2/4/8/10 s, replay events after an agent restart | `GET /api/state?ev=<seq>` (`www/main.js:4235-4258`) | ≤0.6.2 | W L M | Same decoder as the stream | Supported target | S1 |
| ST-4 | Config and push reload | Reload layout when `cfgVersion` changes and every 60 s; reload pushed values when `pushVersion` changes | `GET /api/config`, `GET /api/push` | ≤0.6.2 | W L M | Per-host stores | Supported target | S1 |
| ST-5 | Foreground lifecycle | Stop polling and streams in the background; refresh config, approvals and media on return | client-side (`www/main.js:4210-4232`) | — | W L M | `scenePhase` | Supported target | S1 |
| ST-6 | System metrics | CPU, per-core load and clocks (0.10.14), GPU (load, VRAM, temperature, power, fan, clocks), RAM and swap, disks, network rates, ping, uptime, 90 s history | `state.pc`, `state.ping` (`A/SystemMonitor.cs`, `A/Gpus.cs`, `A/PingMonitor.cs`) | ≤0.6.2 | W L M (CPU temperature: W via LibreHardwareMonitor, L hwmon, M Apple silicon; GPU detail varies) | Swift Charts for history; show only fields the agent sends | Supported target | S3 |
| ST-7 | Agent update notice | Show that a newer agent is available | `state.update.latest` (`A/Program.cs:736`) | 0.10.19 (verified) | W L M | Text only; updating runs on the desktop | Supported target | S3 |

## Dashboards and widgets

| ID | Feature | Client behavior to reproduce | Agent endpoint or message | Since | Hosts | iOS approach | Status | Slice |
|---|---|---|---|---|---|---|---|---|
| DB-1 | Pages from the agent | Render the pages, widgets and options defined on the desktop; this phone may get its own subset and home page | `GET /api/config` `pages[]`, filtered by `X-PhoneBox-Device` (`A/Config.cs:115-209`) | ≤0.6.2; per-phone 0.6.3 | W L M | Codable models; unknown widget types render a neutral "not supported yet" card | Supported target | S2 |
| DB-2 | Grid | 12 × 6 landscape grid; optional tablet rows (6 to 18) when the shorter side is ≥ 600 pt and `display.tabletRows` is on | `widgets[].{x,y,w,h}` (`www/grid.js:7-58`) | ≤0.6.2 | W L M | Custom SwiftUI `Layout` | Supported target | S2 |
| DB-3 | Portrait layouts | Auto portrait packs landscape widgets into 6 columns in reading order; a page with `upright` uses each widget's own 6 × 12 placement; `landscapeHidden` hides a widget in landscape | `pages[].upright`, `widgets[].upright`, `landscapeHidden` (`www/grid.js:63-101`) | upright 0.9.15; `landscapeHidden` 0.10.3 | W L M | Same `Layout`, switched on size class and aspect | Supported target | S2 |
| DB-4 | Paging | Horizontal paging that wraps at the ends; sliders and lists keep their own gestures; page dots, page bar (icons and names), or hidden, on the bottom, left or right | `display.pageBar` (`www/main.js:3160-3240,3338-3410`) | ≤0.6.2 | W L M | `ScrollView` paging or `TabView(.page)` with custom indicator | Supported target | S2 |
| DB-5 | Overview | Page thumbnails; buttons for rules pause, always-on display, phone bridge (macOS agent), connection settings and computer switch | client-side (`www/main.js:3095-3155`) | 0.10.19 (verified) | W L M | Sheet or grid view | Supported target | S2 |
| DB-6 | Home and idle return | Go to the phone's home page after `idleSec` (page) or `display.idleReturnSec` (90 s) without touch | `homePage`, `display.idleReturnSec` (`www/main.js:2787,2835-2845`) | 0.10.19 (verified) | W L M | Idle timer reset by any touch | Supported target | S2 |
| DB-7 | Auto rotation and page pause | Rotate through chosen pages every `rotationSec`; a pause button stops rotation, idle return and rule switches on the current page | `display.rotation*` (`www/main.js:2583-2633,2943-2998`) | 0.10.19 (verified) | W L M | Timer in the page controller | Supported target | S12 |
| DB-8 | Templates | The 31 templates the desktop applies render correctly on the phone | `A/templates.json` (expanded on the agent) | ≤0.6.2 | W L M | Covered by rendering every widget type; proof screenshots per template | Supported target | S2 |
| DB-9 | Widget catalog | 155 widget types; per-type status in [Widget catalog](#widget-catalog) | `A/widgets.json`; per-widget routes | see table | see table | Native SwiftUI view per type | see table | S2 (registry); S3–S16 per type |
| DB-10 | Smart Stack | Several widgets in one slot; timed rotation (`interval`, default 10 s, 0 = manual), vertical swipe, dots, pause by long-press; inactive cards stay mounted | `stack` widget `options.widgets[]` (`www/widgets/stack.js`, `A/StackWidgets.cs`) | 0.7.0 | W L M | Paged container; child keys `<stackId>:<cardId>`. Upstream has no relevance ranking, only time | Supported target | S12 |
| DB-11 | Page buttons | Buttons that jump to listed pages, current one highlighted | `pagebuttons` widget | 0.9.28 | W L M | Native buttons | Supported target | S12 |
| DB-12 | Custom HTML widget | Show a URL (`options.url`) as a plain web page with no bridge, or user HTML (`options.html`); only the HTML form gets `phonebox.data`, `phonebox.on(kind)` for state, push, weather, work and quotas, `phonebox.run(id[, value])` for configured shortcuts only, and `phonebox.goto(page)`; it can never call the agent itself | `html` widget; `POST /api/run/{id}` (`www/widgets/pc.js:5-130`) | 0.6.3 | W L M | `WKWebView` with a non-persistent data store and a message handler that implements only those calls; HTML mode in an opaque-origin sandboxed iframe inside a local wrapper; no token or pin reaches web content | Supported target | S11 |
| DB-13 | Phone-side widget edits | Edit note text and checklist items, star Discord favorites; reject with a refresh on version conflict | `POST /api/widget/{page}/{widget}/note\|checklist\|discord-favorite?…&version=` → 409 on conflict (`A/Program.cs:552-600`) | note ≤0.6.2; checklist 0.10.13 | W L M | Text editor sheet | Supported target | S4, S10 |

## Saved controls and Control Deck

| ID | Feature | Client behavior to reproduce | Agent endpoint or message | Since | Hosts | iOS approach | Status | Slice |
|---|---|---|---|---|---|---|---|---|
| CD-1 | Shortcut keys | Grid or single big key; tap runs the saved shortcut with busy, done and error feedback; haptic tap | `POST /api/run/{id}`; labels, icons, colors from `config.shortcuts` (`A/Program.cs:1606-1607,1901-1916`) | ≤0.6.2 | W L◐ M◐ (Linux key injection needs xdotool or ydotool; macOS needs Accessibility) | Buttons; `UIImpactFeedbackGenerator` | Supported target | S6 |
| CD-2 | Hold action | Long-press (500 ms) runs the shortcut's `longPress` target | `POST /api/run/{id}?hold=true` | 0.10.19 (verified) | W L M | `LongPressGesture` | Supported target | S6 |
| CD-3 | Toggles and cycles | Toggle keys show on/off; cycle keys show the step that ran last | `state.toggles`, `state.cycles` (`A/Shortcuts.cs:49-110`) | 0.10.19 (verified) | W L M | Bind to state | Supported target | S6 |
| CD-4 | Value keys | Send a number within the shortcut's range; 429 when too fast | `POST /api/run/{id}?value=<n>` | 0.10.19 (verified) | W L M | Stepper or slider; throttle | Supported target | S6 |
| CD-5 | Shortcut icons | Uploaded or program icon, emoji fallback on 404 | `GET /api/shortcuts/icon?id=&upload=` | 0.10.19 (verified) | W L M | Cached image loader on the pinned session | Supported target | S6 |
| CD-6 | Macros | Multi-step macros run on the computer; a `page:` step switches the phone's page | `POST /api/run/{id}`; `goto` event (`A/Shortcuts.cs:277-330`) | 0.10.19 (verified) | W L◐ M◐ | Nothing beyond CD-1 and EV-2 | Supported target | S6 |
| CD-7 | Audio deck | Per-app mixer, app and device faders, balance, meters, microphone, input and output pickers, profiles, ducking | `GET /api/controls/state[?levels=true]`, `GET /api/controls/levels` (100 ms while visible), `POST /api/controls/command/{device,session,default,profile,duck}` (`A/ControlDeck.cs:199-480`) | 0.8.0 | W L (macOS: master volume only; ducking Windows only; Linux meters opt-in) | Native sliders; meters from a 100 ms poll only while visible | Supported target | S6 |
| CD-8 | Push-to-talk | Hold to open the microphone; renew the lease every second; end on release, backgrounding or scroll-off | `command/ptt?op=begin\|renew\|end&lease=` (`A/ControlDeck.Leases.cs:3-71`) | 0.8.0 | W L | Gesture plus `scenePhase` and `onDisappear` end paths | Supported target | S6 |
| CD-9 | Emergency mute | Mute every output and microphone; then offer "Unmute microphones"; "mics and camera off" also stops the OBS virtual camera | `command/panic`, `mics-on`, `mics-camera-off` | 0.8.0; camera 0.9.30 | W L | Buttons with result toast | Supported target | S6 |
| CD-10 | Media deck | Pick the player, transport, seek, shuffle and repeat, sleep timer | `command/media`, `command/sleep` | 0.8.0 | W L M (Linux and macOS: current player only) | Native controls | Supported target | S6 |
| CD-11 | System deck | Monitor brightness, power plans, virtual desktops, lock and display off, sleep / restart / shut down / hibernate behind a hold-to-confirm | `command/brightness`, `power-plan`, `desktop`, `lock`, `monitor-off`, `power-arm` then `power` with nonce 1.5–6 s later (`A/ControlDeck.Leases.cs:72-99`) | 0.8.0 | brightness W L◐ (KDE Plasma 6.2+); lock and display off W L M; others W | Hold gesture with progress; send `power` inside the window | Supported target | S6 |
| CD-12 | Action groups | 25 group widgets (app dock, hotkeys, macro pad, window layouts, project launcher, snippets, presentation, display profiles, focus and meeting profiles, meeting and Discord keybinds, task runner, dev servers with Stop, services, workflow runner, script pad, soundboard with Stop, radio with logos, Spotify and Plex playlists, audio routing, external mixer, MIDI pad, OSC pad) filtered by action kind | `command/action?id=&op=`, `command/sound-stop`, `GET /api/controls/radio-logo` (`A/ControlDeck.cs:672-736`) | 0.8.0 | W L M per kind (window, display, service, presentation, MIDI, Voicemeeter: W; audio routing W◐ L) | One list or grid view parameterised by kinds | Supported target | S6 |
| CD-13 | Trackpad | Cursor moves, tap, hold-drag, two-finger scroll and right-click, edge scroll bar, three and four finger swipes, pinch and spread; tuning options; haptics per gesture | WebSocket `GET /api/trackpad` or `POST /api/trackpad` JSON `{type,dx,dy,delta}`; 403 unless a `trackpad` widget has `control: true` (`A/TrackpadHandler.cs`) | 0.9.22 | W L◐ M (gestures act on macOS only) | `URLSessionWebSocketTask` on the pinned session, POST fallback; UIKit multi-touch view | Supported target | S7 |
| CD-14 | OBS deck | Mixer, scenes, sources, recording and streaming with timers, replay buffer, transitions, virtual camera | `GET /api/controls/obs`, `POST /api/controls/obs/{action}` (`A/ObsMonitor.Controls.cs`) | 0.8.0 | W L M | Native views | Supported target | S10 |
| CD-15 | Spotify | Queue, play from queue, library (playlists, liked songs, paging), save current track | `GET /api/controls/spotify/state`, `…/library` (0.10.14), `POST …/action/{action}` | 0.8.0; library 0.10.14 | W L M | Native lists; covers from `i.scdn.co` | Supported target | S10 |
| CD-16 | Plex | Queue and playlists of a Plex player | `GET /api/controls/plex/state`, `POST …/action/{action}` | 0.9.28 | W L M | Native lists | Supported target | S10 |
| CD-17 | Equalizer | Ten-band EQ, on, off, reset | `command/equalizer?op=band&id=&value=` | 0.10.14 | L (PipeWire) | Vertical sliders | Supported target | S6 |
| CD-18 | Listen to PC audio | Play the computer's output on the phone while the widget is visible | `GET /api/controls/listen?widget=` NDJSON `{rate,channels,bits,encoding,data(base64)}`; desktop opt-in, max two listeners (`A/ControlDeck.cs:783-849`) | 0.8.0 | W L◐ (PipeWire) | `AVAudioEngine` player node fed from the decoded PCM; stops when hidden | Supported target | S6 |

## Automation rules and events

Rules are edited and evaluated on the computer (23 triggers, `A/RuleEngine.cs`). The phone receives their effects
as events and state.

| ID | Feature | Client behavior to reproduce | Agent endpoint or message | Since | Hosts | iOS approach | Status | Slice |
|---|---|---|---|---|---|---|---|---|
| AR-1 | Rule effects | React to `goto`, `back` and `notify` events from rules and webhooks (see EV rows) | `PanelEvent` via stream or `state.events` (`A/RuleEngine.cs:161-212`) | 0.6.3 | W L M (front-app trigger: W, L◐, M) | Event router per host | Supported target | S12 |
| AR-2 | Night rule | Show the night screen while a rule with `then: night` is active | `state.rules[]` + `config.rules[].then` (`www/main.js:3740-3745`) | 0.6.3 | W L M | Display controller input | Supported target | S13 |
| AR-3 | Rules widget and pause | List rules, active first; pause all for an hour and resume | `POST /api/rules/pause?minutes=60\|0`, `state.rulesPaused` | 0.6.4 | W L M | Native list | Supported target | S12 |
| AR-4 | Phone battery temperature trigger | Rules that fire when the phone's battery runs hot | `POST /api/phone/battery?temp=` feeds `phone-battery-temp-above` | 0.10.19 (verified) | W L M | iOS exposes no battery temperature | iOS exception (EX-11) | — |
| EV-1 | Event delivery | Deduplicate by `seq`; hold events until the first state arrives | `evSeq`, `events[]` (`www/main.js:140-158`) | 0.6.3 | W L M | Per-host sequence tracker | Supported target | S1 |
| EV-2 | Calm page switching | Queue `goto` requests by priority; wait for touch grace and minimum dwell; show "Switching to X in 3…" with Stay and Go now; hold while the rule is active, return on `back`; give up after `holdMaxMin` | `goto {page,rule,priority,countdown,hold}`, `back {rule}` (`www/main.js:2789-2940,3000-3036`) | 0.6.3 | W L M | Page controller state machine | Supported target | S12 |
| EV-3 | Targeted page switch | Obey a `goto` that names this phone; ignore one for other phones | `goto.devices[]`, delivered only to streams with a matching `X-PhoneBox-Device` (`A/PushStore.cs:17-25`) | 0.10.16 | W L M | Send the device header on the stream | Supported target | S12 |
| EV-4 | Notifications on the panel | Toast with level and title; optional chime or custom sound; vibration pattern; wake the night screen when asked; keep the last 30 in the inbox | `notify {title,text,level,wake,sound,vibrate,page}`; `GET /api/sound/{kind}` (0.10.14) (`www/main.js:1762-1788`) | 0.6.3 | W L M | In-app toast; `AVAudioPlayer`; Core Haptics on iPhone. These are panel toasts, not iOS notifications | Supported target | S12 |
| EV-5 | Refresh and reload | Reload data or rebuild the panel on request | `refresh`, `reload` events (`A/Program.cs:725-729`) | 0.10.19 (verified) | W L M | Re-fetch config and state | Supported target | S12 |
| EV-6 | Relative page steps | Next and previous page on request | `goto {step}` (`A/Program.cs:722-723`) | 0.10.19 (verified) | W L M | Page controller | Supported target | S12 |

## Integrations

| ID | Feature | Client behavior to reproduce | Agent endpoint or message | Since | Hosts | iOS approach | Status | Slice |
|---|---|---|---|---|---|---|---|---|
| IN-AI-1 | AI coding sessions | Sessions of Claude Code, Codex, Cursor, OpenCode, Antigravity, Grok, Pi, Gentle Shell, WorkBuddy and Mistral Vibe with status counts; tap for model, timing and tokens; Claude conversation view (read-only) | `GET /api/work`, stream `work`, `GET /api/work/conversation?id=` (`A/SessionMonitor.cs:17-23,1296-1320`) | ≤0.6.2; Vibe 0.10.13 | W L M (WSL sessions on Windows) | Native list and detail sheet | Supported target | S8 |
| IN-AI-2 | Permission prompts | Full-screen card for the oldest pending prompt with "1 of N"; Allow and Deny; Always with countdown where offered; question options with descriptions; free text where allowed; Claude "reply" card at the end of a turn; second tap for high-risk tools; wake, vibrate and play the approval sound | `GET /api/approvals` → `{items,now}`; `POST /api/approvals/{id}?decision=allow\|deny\|always\|skip\|answer&value=`; `approval`, `approval-done` events (`A/ApprovalStore.cs:22-193`) | 0.6.3 | W L M | Overlay above every page; 5 s poll while visible plus events | Supported target | S8 |
| IN-AI-3 | Prompt routing | Prompts reach the phone only while it was seen in the last 5 s; otherwise the tool asks in the terminal | `X-PhoneBox-App` presence (`A/ApprovalStore.cs:44-46`) | 0.6.3 | W L M | Keep requests flowing while in the foreground. In the background iOS suspends the app, so prompts fall back to the terminal (EX-7) | Supported target | S8 |
| IN-AI-4 | Quotas | Usage limits with reset times, pace marker and burn-rate forecast for Claude, Codex, Antigravity, Grok, Ollama, Vibe and CodexBar providers; CodexBar 30-day cost; single-limit ring; llama-swap router stats | `GET /api/quotas` (30 s), `GET /api/llamaswap` (`A/QuotaMonitor.cs:15-38`) | ≤0.6.2; llama-swap 0.10.0 | W L M | Native cards and rings | Supported target | S8 |
| IN-AI-5 | Finish toast | Toast and rising tone when a session goes from busy to idle | `work` changes (`www/main.js:1458-1530`) | 0.10.19 (verified) | W L M | Same toast system as EV-4 | Supported target | S8 |
| IN-GH | GitHub | Review requests, my PRs with CI state, notifications; tap opens the PR; repository stars with daily and weekly change | `work.github` (`gh` CLI on the computer); `GET /api/github-stars` | ≤0.6.2; stars 0.10.9 | W L M | Open `https://github.com/<repo>/pull/<n>` with `openURL` (GitHub app takes it when installed) | Supported target | S9 |
| IN-DOCKER | Docker and Podman | Containers with state, CPU and memory; start, stop, restart when allowed | `GET /api/docker`, `POST /api/docker/{id}/{action}` | 0.6.3 | W L M | Native list | Supported target | S9 |
| IN-HA | Home Assistant | Entity list with toggles (lights, switches, covers, scenes, scripts, locks, vacuums…); full dashboard widget | `GET /api/ha/states?ids=`, `POST /api/ha/toggle/{id}`; dashboard: phone loads `config.homeAssistant.url` itself | 0.6.3; dashboard 0.9.32 | W L M | Native toggles; dashboard in a `WKWebView` with Home Assistant's own login | Supported target | S9 |
| IN-MQTT | MQTT | Connection state, subscribed values (as pushed values), action buttons, toggles and sliders with optional confirmation | `GET /api/mqtt/status`, `POST /api/mqtt/action/{id}?widget=&value=` | 0.10.0 | W L M | Native controls | Supported target | S9 |
| IN-PUSH | Webhooks | Pushed values as text, gauge or list; "on air" sign from a pushed key; inbox of `notify` messages | `GET /api/push`, `push` events; senders use `/api/push`, `/api/notify`, `/api/goto` with the webhook key | ≤0.6.2 | W L M | Per-host push store | Supported target | S9 |
| IN-DISCORD | Discord | Voice channel and members with mute, deafen, leave and join; chat peek and open; mentions ticker; soundboard; screen share; favorites | `/api/discord*` (`A/DiscordMonitor*.cs`) | 0.9.13 | W L M (screen-share sources: W) | Native views | Supported target | S10 |
| IN-OBS | OBS status | Live and recording state with timers, scene switch, start and stop | `GET /api/obs`, `POST /api/obs/{action}`, `state.obs` | 0.6.3 | W L M | Native view | Supported target | S10 |
| IN-MISC-1 | Calendar | Upcoming events, next event countdown | `GET /api/calendar` (2 min) | 0.6.3 | W L M | Native list | Supported target | S9 |
| IN-MISC-2 | Slack | Unread mentions and DMs | `GET /api/slack`, `POST /api/slack/refresh` | 0.10.4 | W L M | Native list | Supported target | S9 |
| IN-MISC-3 | Steam | Friends and activity; game library from Steam and other stores with covers and launch | `GET /api/steam`, `/steam/avatar`, `/steam/library`, `/steam/cover`, `POST /steam/launch` | 0.9.25 | W L M (other stores W L) | Native grid | Supported target | S9 |
| IN-MISC-4 | Printers and websites | Klipper, OctoPrint and Bambu Lab progress and temperatures; website up/down and latency | `GET /api/klipper`, `/octoprint` (0.10.13), `/bambu`, `/websites` (0.10.14) | 0.10.9 | W L M | Native cards | Supported target | S9 |
| IN-MISC-5 | Photos and cameras | Photo frame from a PC folder or Immich album; IP cameras at 1–10 fps; this computer's screen as a camera | `GET /api/photos*`, `GET /api/camera?widget=&fresh=&screen=` | 0.9.15; cameras 0.9.18 | W L M (screen camera W) | Image views polling only while visible | Supported target | S9 |
| IN-MISC-6 | Clipboard history | Last 10 texts copied on the PC; tap puts one back | `GET /api/clipboard`, `POST /api/clipboard/{id}` | 0.10.10 | W | Native list | Supported target | S9 |
| IN-MISC-7 | Feed fallback through the agent | When the phone has no internet, fetch weather, air quality, Hacker News, exchange rates and crypto through the computer | `GET /api/proxy?url=`, allowed only on the Android USB tunnel (`A/UsbLink.cs:104-106`) | 0.10.19 (verified) | W L M | The phone fetches those services directly; the agent refuses the fallback to iOS | iOS exception (EX-3) | — |

## Display behavior

| ID | Feature | Client behavior to reproduce | Agent endpoint or message | Since | Hosts | iOS approach | Status | Slice |
|---|---|---|---|---|---|---|---|---|
| DS-1 | Keep awake | Keep the screen on while the panel is in front | client-side (`kt/MainActivity.kt:462`) | ≤0.6.2 | W L M | `UIApplication.shared.isIdleTimerDisabled = true` (the upstream iOS shell does not set it) | Supported target | S13 |
| DS-2 | Power standby: release | When the computer is gone (no answer for the grace period, or charging stopped), stop holding the screen so iOS Auto-Lock sleeps it | `display.standby` `off\|power\|data`, `standbyGraceSec` (`kt/MainActivity.kt:136-416`) | 0.10.19 (verified) | W L M | Clear `isIdleTimerDisabled`; `data` from agent silence (12 s, then the grace), `power` from `UIDevice.batteryState` becoming `.unplugged` (`Kit/Appearance/Standby.swift`). A stock agent sends `standby: "off"` to every client except the Android phone on its adb USB port (`A/Program.cs:1402-1410`, `A/Config.cs:153,385-396`), so against stock 0.10.19 the panel always holds the screen; the release works as soon as an agent sends `data` or `power` (fake agent fixture) | Supported target | S13 |
| DS-3 | Power standby: wake | Light the screen, dismiss a swipe lock and bring the panel to the front when the computer returns | agent adb `KEYCODE_WAKEUP`, `wm dismiss-keyguard`, `am start` (`A/AdbReverse.cs:444-583`) | 0.10.19 (verified) | W L M | No API | iOS exception (EX-8) | — |
| DS-4 | Night mode | Night clock with date at low brightness on a schedule, after the computer is unreachable for N minutes, or by rule; tap wakes for 30 s | `config.night`, `display.nightWhenUnreachable` (`www/main.js:3607-3627,3732-3750`) | ≤0.6.2 | W L M | Full-screen view; `UIScreen.brightness` saved and restored | Supported target | S13 |
| DS-5 | Night when dark | Enter night mode when the room is dark | light sensor lux (`kt/LightRelay.kt`) | 0.10.19 (verified) | — (phone) | No ambient light API | iOS exception (EX-10) | — |
| DS-6 | Always-on display | Night screen on demand from the overview, with weather; prompts and `wake` notifications light it for 60 s | client-side (`www/main.js:3629-3682`) | 0.10.19 (verified) | W L M | Same view as DS-4; **Always On** in the overview, kept per host. The weather line under the clock waits for the phone-fetched weather of S11 | Supported target | S13 |
| DS-7 | Night flashlight | Torch or white screen from the night clock, auto-off after 1, 5 or 15 minutes | `config.night.torch` (`www/main.js:3684-3730`) | 0.10.19 (verified) | — (phone) | `AVCaptureDevice` torch (`lockForConfiguration`, no capture session, no camera input) on iPhone; white screen at full brightness on iPad, in the Simulator and whenever the flash cannot be lit | Supported target (INV-5 settled; no-prompt check on a device pending) | S13 |
| DS-8 | Brightness | Set panel brightness for night mode; return to the system level otherwise | `setBrightness` (`kt/MainActivity.kt:1164`) | ≤0.6.2 | — (phone) | `UIScreen.brightness`, restored on resign-active | Supported target | S13 |
| DS-9 | Auto brightness | Map room lux to panel brightness | `display.autoBrightness` + lux | 0.10.19 (verified) | — (phone) | No ambient light API; leave iOS auto-brightness in charge | iOS exception (EX-10) | — |
| DS-10 | Proximity wake | Wave a hand to wake the night or dimmed screen | `display.proximityWake` (`www/main.js:3774-3787`) | 0.10.19 (verified) | — (phone) | `UIDevice.isProximityMonitoringEnabled` only while the night screen or the dim shows; the "object removed" change wakes it. iOS blanks the screen while the sensor is covered, so a wave reads as cover then uncover. iPhone only | Supported target on iPhone (INV-4 settled; device check pending); iPad: iOS exception (EX-14) | S13 |
| DS-11 | Burn-in care | Pixel shift every 2 minutes; dim after `idleDimMin` minutes without touch, first touch only undims | `display.pixelShift`, `display.idleDimMin` (`www/main.js:3789-3849`) | 0.9.9; per phone 0.10.14 | W L M | Offset modifier; dim overlay | Supported target | S13 |
| DS-12 | E-ink mode | Refresh every 5 s instead of continuously; no animations | `display.eInk` | 0.10.19 (verified) | W L M | Lower update cadence | Supported target | S13 |
| DS-13 | Clock format | 12 h, 24 h or the phone's setting; optional seconds | `display.hour12`, `showSeconds` | ≤0.6.2 | W L M | `DateFormatter.dateFormat(fromTemplate: "j", …)` | Supported target | S4 |
| DS-14 | Appearance | Theme (nine themes), accent color, album-art tint, appearance presets, font, size, radius, gap, padding, border, shadow, tile fill at global, page and widget level | `display.theme/accent/appearance`, `pages[].appearance`, `widgets[].appearance` (`docs/APPEARANCE.md`) | ≤0.6.2; fill 0.10.14 | W L M | Original native rendering of each setting, not upstream's CSS | Supported target | S13 |
| DS-15 | Wallpaper and page photos | Global wallpaper with dim and blur; per-page picture with crop, or rotating photo-frame pictures | `GET /api/wallpaper?v=&page=` (page 0.10.14), `GET /api/photos*` | ≤0.6.2 | W L M | Background layer per page | Supported target | S13 |
| DS-16 | Sounds and vibration | Finish, approval and notify tones; custom uploaded sounds; vibration patterns, never at night | `display.*Sound`, `GET /api/sound/{kind}` (0.10.14), `display.vibrate` | ≤0.6.2 | — (phone) | `AVAudioPlayer`; Core Haptics on iPhone; iPad has no haptics (EX-13). Quiet on the night screen (S13); the finish and approval sounds play with the S8 prompts | Supported target | S13 |
| DS-17 | Orientation and full screen | Lock landscape, portrait or auto; hide system bars | `display.orientation` (`kt/MainActivity.kt:1375`) | 0.10.19 (verified) | — (phone) | `supportedInterfaceOrientations` from the shown host plus `requestGeometryUpdate` (iOS 16+); status bar hidden; home indicator auto-hidden (it fades, it is not removed). An iPad in a resizable window (Stage Manager, Split View) keeps the window's orientation | Supported target | S13 |
| DS-18 | Screen pinning (kiosk) | Keep the panel pinned so other apps cannot be opened | `display.pin` → `startLockTask()` (`kt/MainActivity.kt:1316-1324`) | 0.10.19 (verified) | — (phone) | `UIAccessibility.requestGuidedAccessSession` (Single App Mode) when `display.pin` is on: works on supervised devices with an MDM profile that allows it. Otherwise the connection screen shows that Guided Access is off and how to start it; `isGuidedAccessEnabled` is shown | Supported target: Single App Mode on supervised devices, Guided Access detection and guidance elsewhere (INV-2 settled); programmatic pinning on an unsupervised device: iOS exception (EX-15) | S13 |
| DS-19 | Panel as home screen | Offer the panel as the launcher | `display.homeScreen` → `HomeAlias` (`kt/MainActivity.kt:1389-1395`) | 0.10.19 (verified) | — (phone) | No launcher role | iOS exception (EX-6) | — |
| DS-20 | Volume keys flip pages | Volume up and down change page | `display.volumeKeys` (`kt/VolumeKeys.kt`) | 0.10.19 (verified) | — (phone) | None: no public API reads the volume buttons outside a camera capture session (INV-1 settled) | iOS exception (EX-16) | — |
| DS-21 | Languages | 24 languages including right-to-left Arabic; follow the phone or the agent setting | `display.language` (`www/i18n.js:6-31`) | 0.10.19 (verified) | W L M | String catalogs; layout mirroring | Supported target | S18 |
| DS-22 | Battery reminders | Reminder card when the phone's charge leaves the configured band (when the agent's charge guard is off) | `config.charge` (`www/main.js:4359-4377`) | 0.10.19 (verified) | W L M | `UIDevice.batteryLevel` while in front; built in S16 (`BatteryReminder`, per host in its `HostLocalStore`; like upstream, only for a phone on that computer's USB cable) | Supported target | S16 |

## Multiple devices and computers

| ID | Feature | Client behavior to reproduce | Agent endpoint or message | Since | Hosts | iOS approach | Status | Slice |
|---|---|---|---|---|---|---|---|---|
| MC-1 | Several paired computers | Pair another computer; list them; forget one (local data only: the agent has no per-phone revoke) | per-host pairing (PT-1, PT-2) | 0.9.6 | W L M | `PairedHost` list keyed by fingerprint | Supported target | S14 |
| MC-2 | Switch computer | Pick the computer from the overview or the Computers widget; disabled while the cable decides | client-side (`kt/AgentLink.kt:56-129`, `www/widgets/pc.js:2341-2369`) | 0.9.6 | W L M | Scene's selected host | Supported target | S14 |
| MC-3 | Failover | When the shown computer is silent for 30 s, show the first other paired computer that answers; go back to the user's pick when it answers (checked every 15 s); never resend a request to another computer | client-side (`ios/PhoneBox/PhoneBoxKit/Sources/PhoneBoxKit/Failover.swift`) | — | W L M | Port the upstream iOS rules (MIT); Android has no automatic failover | Supported target | S14 |
| MC-4 | Cable wins | The computer on the USB cable is used first | client-side (`kt/AgentLink.kt:774-826`) | 0.9.30 | W◐ L◐ M | Prefer the host whose relay is authenticated | Supported target | S15 |
| MC-5 | Wake the computer | "Wake the PC" under "PC not connected" sends a magic packet from the phone, only on one of the computer's own networks; waits up to 3 minutes | `macs` from the claim and `GET /api/wake/macs` (`kt/WakePacket.kt`, `www/main.js:4079-4117`) | 0.9.25 | W L M (machine must be set up for Wake-on-LAN) | Built in S16: a **Wake** button beside the Offline badge (and on the waiting screen) while the host is offline and the phone is on one of its paired or certificate-found networks; three rounds of the 102-byte packet for the host's own MACs to 255.255.255.255, the subnet broadcast and the computer's own address, from a BSD socket bound to that interface (`Kit/Phone/`). Broadcasts from a device need Apple's multicast entitlement (not granted yet); the direct send does not (INV-3) | Supported target (broadcast part pending the entitlement, INV-3) | S16 |
| MC-6 | Several phones per computer | Each phone gets its own pages, home page and display settings; page switches can target one phone | `X-PhoneBox-Device` (`A/PhoneRegistry.cs`, `A/Config.cs:115-134`) | 0.6.3; targeting 0.10.16 | W L M | Stable device id (PT-4) | Supported target | S1 |
| MC-7 | Two computers at once (phase 2 readiness) | Data model allows two live host sessions side by side | client-side | — | W L M | Host-scoped stores from S0/S1 ([data model](parity-plan.md#data-model)) | Supported target | S1 |

## Phone-specific controls

| ID | Feature | Client behavior to reproduce | Agent endpoint or message | Since | Hosts | iOS approach | Status | Slice |
|---|---|---|---|---|---|---|---|---|
| PH-1 | Dictation | Speak on the phone, text is typed on the computer; optional Enter and key rows; language and offline option | `POST /api/dictate?widget=&text=` (`key`, `mods` 0.10.14) | 0.9.15 | W L◐ M◐ | `SFSpeechRecognizer` with `AVAudioEngine`; `requiresOnDeviceRecognition` when supported; built in S16 (`Kit/Phone/Dictation.swift`, `App/Sources/Widgets/Phone/`); the microphone path itself is a physical-device follow-up | Supported target | S16 |
| PH-2 | Battery report | Report the phone's battery level and charging state every 30 s, plus the panel size for the desktop editor | `POST /api/phone/battery?level=&plugged=&viewWidth=&viewHeight=` (`A/Program.cs:1113-1118`) | 0.6.4 | W L M | `UIDevice.batteryLevel`, `batteryState`; temperature, charger type and USB state are not available (EX-11). Built in S16: every 30 s to each connected host while the app is in front; accepted by a stock 0.10.19 agent (`docs/proof/s16/`) | Supported target | S16 |
| PH-3 | Battery widgets | Phone battery dial, and the battery-care band | `battery`, `chargecare` widgets | ≤0.6.2; chargecare 0.6.4 | — (phone) | As PH-2 | Supported target | S16 |
| PH-4 | Haptics | Tap ticks and notification vibration patterns | `haptic`, `buzz` (`kt/MainActivity.kt:1179-1196`) | ≤0.6.2 | — (phone) | `UIImpactFeedbackGenerator`, Core Haptics on iPhone through `PhoneHaptics` (`Kit/Phone/`), a no-op where `supportsHaptics` is false; iPad exception (EX-13) | Supported target | S16 |
| PH-5 | Open links | Open a GitHub PR or an external page in the right app | `openGitHubPullRequest` (`kt/MainActivity.kt:1269`) | 0.10.19 (verified) | — (phone) | `openURL` | Supported target | S9 (`GitHubLink.pullRequest`, `openURL` in the GitHub widget); nothing left for S16 |
| PH-6 | Phone's own music | Show and control what the phone itself plays in the Now Playing widget | `phoneMedia*` bridge (`kt/PhoneMediaMonitor.kt`) | 0.10.19 (verified) | — (phone) | Cannot read or control other apps' playback | iOS exception (EX-2) | — |
| PH-7 | Phone apps launcher | List and launch the phone's apps | `phoneapps` widget (`kt/PhoneApps.kt`) | 0.10.11 | — (phone) | Cannot enumerate or launch other apps | iOS exception (EX-4) | — |
| PH-8 | Next alarm | Show the phone's next alarm; open the Clock app to add one | `alarm` widget (`kt/MainActivity.kt:1286-1309`) | 0.10.5 | — (phone) | No read access to Clock alarms | iOS exception (EX-5) | — |
| PH-9 | App updates from the agent | Install a newer app build served by the agent | `GET /api/app/apk` (404 for iOS), `updateApp` (`kt/AppUpdate.kt`) | 0.10.14 | W L M | App Store or TestFlight only | iOS exception (EX-9) | — |
| PH-10 | Phone as microphone | Use the phone as the computer's microphone | `/api/phone-mic*`, scrcpy over adb (`A/PhoneMic.cs:16-23`) | 0.10.19 (verified) | W | The agent captures only over adb; no endpoint accepts client audio | iOS exception (EX-12) | — |
| PH-11 | Battery care switching | Keep a permanently plugged-in phone between two charge levels: the agent switches a Home Assistant smart plug, or runs two shortcuts (for example `uhubctl` on a switchable USB hub), from the phone's reports; it turns power back on if the phone goes silent | `POST /api/phone/battery?level=&plugged=` every 30 s; `config.charge` (`A/ChargeGuard.cs:1-12,70-77`) | 0.6.4 | W L M | Send level and charging state from `UIDevice` (PH-2); `source` and `usb` are optional and the decision does not use them | Supported target | S16 |

## macOS phone bridge

Runs only when the agent is on macOS; elsewhere the agent answers 501 (`A/Config.cs:750`).

| ID | Feature | Client behavior to reproduce | Agent endpoint or message | Since | Hosts | iOS approach | Status | Slice |
|---|---|---|---|---|---|---|---|---|
| MB-1 | Mac → phone clipboard | Text copied on the Mac lands on the phone's clipboard | `GET /api/bridge/stream` SSE `event: clipboard`, `Last-Event-ID` replay (`A/BridgeApi.cs:188-264`) | 0.9.30 | M | `UIPasteboard.general.string` while the app is in front; replay on return. Background delivery is EX-7 | Supported target | S17 |
| MB-2 | Phone → Mac clipboard | Send text from the phone: a button in the app, and "Send to Mac" from the share sheet | `POST /api/bridge/clipboard {"text"}`; 403 switch off, 501 not macOS (`A/BridgeApi.cs:69-91`) | 0.9.30 | M | SwiftUI `PasteButton` (no paste prompt); Share extension; Control Center control is INV-7 | Supported target | S17 |
| MB-3 | Phone notifications and calls on the Mac | Mirror the phone's notifications, ringing and missed calls, and copy one-time codes to the Mac clipboard | `POST /api/bridge/notification` (`A/BridgeApi.cs:136-160`) | 0.9.30 | M | Apps cannot read other apps' notifications or call details | iOS exception (EX-1) | — |
| MB-4 | Bridge screen | Switches and states: connected, Mac switch off, pair again, not supported | `GET /api/config` `bridge{clipboard,notifications,supported}` | 0.9.30 | M | Native settings view | Supported target | S17 |

## Widget catalog

All 155 widget types in `A/widgets.json` at v0.10.19, in catalog order. "Since" is the first tag whose
`widgets.json` has the type. Supported-target widgets can still show "unavailable" when the agent's host lacks the
feature; the client renders that state rather than hiding it.

| Category | Widget (`type`) | Since | Hosts | Status | Slice | Notes |
|---|---|---|---|---|---|---|
| Web & data | Stocks (`stocks`) | 0.9.30 | W L M | Supported target | S11 |  |
| Web & data | Stock forum (`guba`) | 0.9.30 | W L M | Supported target | S11 |  |
| Web & data | Slack (`slack`) | 0.10.4 | W L M | Supported target | S9 |  |
| Web & data | Custom HTML (`html`) | 0.6.3 | W L M | Supported target | S11 | sandboxed web view with the `phonebox` bridge |
| Web & data | Home Assistant (`ha`) | 0.6.3 | W L M | Supported target | S9 |  |
| Web & data | Home Assistant dashboard (`hadash`) | 0.9.32 | W L M | Supported target | S9 | phone loads the Home Assistant dashboard itself |
| Web & data | Pushed value (`push`) | ≤0.6.2 | W L M | Supported target | S9 |  |
| Web & data | Klipper printer (`klipper`) | 0.10.9 | W L M | Supported target | S9 |  |
| Web & data | Bambu Lab printer (`bambu`) | 0.10.9 | W L M | Supported target | S9 |  |
| Web & data | OctoPrint printer (`octoprint`) | 0.10.13 | W L M | Supported target | S9 |  |
| Web & data | Website status (`websites`) | 0.10.14 | W L M | Supported target | S9 |  |
| Web & data | MQTT (`mqtt`) | 0.10.0 | W L M | Supported target | S9 |  |
| Web & data | Notifications (`inbox`) | ≤0.6.2 | W L M | Supported target | S9 |  |
| Web & data | News feeds (`feeds`) | 0.9.14 | W L M | Supported target | S11 |  |
| Web & data | Hacker News (`hackernews`) | ≤0.6.2 | W L M | Supported target | S11 | phone fetches directly |
| Web & data | Exchange rates (`exchange`) | ≤0.6.2 | W L M | Supported target | S11 | phone fetches directly |
| Web & data | Crypto prices (`crypto`) | ≤0.6.2 | W L M | Supported target | S11 | phone fetches directly |
| Web & data | Image (`image`) | ≤0.6.2 | W L M | Supported target | S11 | phone fetches directly |
| Web & data | Camera (`camera`) | 0.9.18 | W L M | Supported target | S9 | screen-as-camera is Windows-only |
| Time | Clock (`clock`) | ≤0.6.2 | W L M | Supported target | S4 |  |
| Time | Analog clock (`analog`) | ≤0.6.2 | W L M | Supported target | S4 |  |
| Time | World clocks (`worldclock`) | ≤0.6.2 | W L M | Supported target | S4 |  |
| Time | Calendar (`calendar`) | ≤0.6.2 | W L M | Supported target | S4 |  |
| Time | Time progress (`progress`) | ≤0.6.2 | W L M | Supported target | S4 |  |
| Time | Countdown (`countdown`) | ≤0.6.2 | W L M | Supported target | S4 |  |
| Time | Pomodoro (`pomodoro`) | ≤0.6.2 | W L M | Supported target | S4 | keeps running off-screen; sound and vibration |
| Time | Focus history (`focushistory`) | 0.9.31 | W L M | Supported target | S4 | keeps running off-screen; sound and vibration |
| Time | Quick timer (`timer`) | ≤0.6.2 | W L M | Supported target | S4 | keeps running off-screen; sound and vibration |
| Time | Next alarm (`alarm`) | 0.10.5 | phone | iOS exception | — | EX-5: no API to read the Clock app alarms |
| Time | Water intake (`water-intake`) | 0.9.30 | W L M | Supported target | S4 | keeps running off-screen; sound and vibration |
| Time | Stopwatch (`stopwatch`) | ≤0.6.2 | W L M | Supported target | S4 | keeps running off-screen; sound and vibration |
| Time | Word clock (`wordclock`) | 0.6.4 | W L M | Supported target | S4 |  |
| Time | Next up (`nextup`) | 0.6.4 | W L M | Supported target | S9 | ICS calendars fetched by the agent |
| Time | Prayer times (`prayer-times`) | 0.10.2 | W L M | Supported target | S4 |  |
| Personal | Agenda (`agenda`) | 0.6.3 | W L M | Supported target | S9 | ICS calendars fetched by the agent |
| Personal | Note (`note`) | ≤0.6.2 | W L M | Supported target | S4 | edits on the phone, version-checked |
| Personal | Checklist (`checklist`) | ≤0.6.2 | W L M | Supported target | S4 | edits on the phone, version-checked |
| Personal | Counter (`counter`) | ≤0.6.2 | W L M | Supported target | S4 |  |
| Personal | Pet (`pet`) | 0.10.14 | W L M | Supported target | S4 | reacts to sessions, CI, quotas, load, music |
| Personal | Breathe (`breathe`) | ≤0.6.2 | W L M | Supported target | S4 | keeps running off-screen; sound and vibration |
| Personal | Quote (`quote`) | ≤0.6.2 | W L M | Supported target | S4 |  |
| Personal | Title (`label`) | ≤0.6.2 | W L M | Supported target | S4 |  |
| Personal | Phone battery (`battery`) | ≤0.6.2 | W L M | Supported target | S16 | level and charging only (EX-11) |
| Personal | Apps (this device) (`phoneapps`) | 0.10.11 | phone | iOS exception | — | EX-4: iOS apps cannot list or launch other apps |
| Personal | Computers (`pcswitch`) | 0.9.6 | W L M | Supported target | S14 |  |
| Personal | Photo frame (`photos`) | 0.9.15 | W L M | Supported target | S9 |  |
| Weather & sky | Weather (`weather`) | ≤0.6.2 | W L M | Supported target | S11 | phone fetches Open-Meteo directly |
| Weather & sky | Forecast (`forecast`) | ≤0.6.2 | W L M | Supported target | S11 | phone fetches Open-Meteo directly |
| Weather & sky | Sun & moon (`sun`) | ≤0.6.2 | W L M | Supported target | S11 | phone fetches Open-Meteo directly |
| Weather & sky | Air quality (`air`) | ≤0.6.2 | W L M | Supported target | S11 | phone fetches Open-Meteo directly |
| Weather & sky | Moon (`moon`) | 0.6.4 | W L M | Supported target | S11 | phone fetches Open-Meteo directly |
| Computer | Metric tile (`stat`) | ≤0.6.2 | W L M | Supported target | S3 |  |
| Computer | Gauge (`gauge`) | ≤0.6.2 | W L M | Supported target | S3 |  |
| Computer | Chart (`chart`) | ≤0.6.2 | W L M | Supported target | S3 |  |
| Computer | Memory & disks (`meters`) | ≤0.6.2 | W L M | Supported target | S3 |  |
| Computer | GPU details (`gpu`) | 0.9.5 | W L M | Supported target | S3 | Apple silicon: load only |
| Computer | Top processes (`topprocs`) | ≤0.6.2 | W L M | Supported target | S3 | kill needs `allowKill` |
| Computer | Processes (`processes`) | ≤0.6.2 | W L M | Supported target | S3 | kill needs `allowKill` |
| Computer | Now playing (`media`) | ≤0.6.2 | W L M | Supported target | S5 | PC player; the phone-player source is EX-2 |
| Computer | Synced lyrics (`lyrics`) | 0.9.28 | W L M | Supported target | S5 |  |
| Computer | Volume (`volume`) | ≤0.6.2 | W L M | Supported target | S5 |  |
| Computer | Spectrum bars (`spectrum`) | 0.9.15 | W, L◐ | Supported target | S5 | Linux needs opt-in levels on PipeWire |
| Computer | Shortcut grid (`shortcuts`) | ≤0.6.2 | W L M | Supported target | S6 | Linux needs xdotool or ydotool; macOS needs Accessibility |
| Computer | Big button (`button`) | ≤0.6.2 | W L M | Supported target | S6 | Linux needs xdotool or ydotool; macOS needs Accessibility |
| Computer | Trackpad (`trackpad`) | 0.9.22 | W, L◐, M | Supported target | S7 | multi-finger gestures act on macOS only |
| Computer | Docker (`docker`) | 0.6.3 | W L M | Supported target | S9 |  |
| Computer | Discord (`discord`) | 0.9.13 | W L M | Supported target | S10 | screen-share source list is Windows-only |
| Computer | Discord current channel (`discord-bar`) | 0.9.30 | W L M | Supported target | S10 | screen-share source list is Windows-only |
| Computer | Discord quick view (`discord-chat`) | 0.10.9 | W L M | Supported target | S10 | screen-share source list is Windows-only |
| Computer | Discord ping ticker (`discord-pings`) | 0.10.9 | W L M | Supported target | S10 | screen-share source list is Windows-only |
| Computer | Clipboard history (`clipboard`) | 0.10.10 | W | Supported target | S9 | clipboard history is Windows-only |
| Computer | Steam friends (`steam`) | 0.9.25 | W L M | Supported target | S9 |  |
| Computer | Steam friend activity (`steam-activity`) | 0.9.25 | W L M | Supported target | S9 |  |
| Computer | Game library (`steam-library`) | 0.9.28 | W L M | Supported target | S9 | non-Steam stores: Windows and Linux only |
| Computer | All apps (`apps`) | 0.9.13 | L M | Supported target | S3 | Windows uses configured shortcuts instead |
| Computer | OBS Studio (`obs`) | 0.6.3 | W L M | Supported target | S10 |  |
| Computer | App console (`app-console`) | 0.9.15 | W | Supported target | S3 |  |
| Computer | Dictation (`dictate`) | 0.9.15 | W L M | Supported target | S16 | SFSpeechRecognizer on the phone |
| Computer | Command (`command`) | ≤0.6.2 | W L M | Supported target | S3 | script stays on the PC |
| Computer | Device batteries (`batteries`) | 0.6.3 | W L M | Supported target | S3 |  |
| Computer | On air (`onair`) | 0.6.3 | W L M | Supported target | S3 |  |
| Computer | Rules (`rules`) | 0.6.4 | W L M | Supported target | S12 |  |
| Computer | Battery care (`chargecare`) | 0.6.4 | W L M | Supported target | S16 | level and charging only (EX-11) |
| AI & code | AI quotas (`quotas`) | ≤0.6.2 | W L M | Supported target | S8 |  |
| AI & code | CodexBar (`codexbar`) | 0.7.0 | W L M | Supported target | S8 |  |
| AI & code | llama-swap (`llama-swap`) | 0.10.0 | W L M | Supported target | S8 |  |
| AI & code | Quota ring (`quotaring`) | ≤0.6.2 | W L M | Supported target | S8 |  |
| AI & code | AI sessions (`sessions`) | ≤0.6.2 | W L M | Supported target | S8 |  |
| AI & code | GitHub (`github`) | ≤0.6.2 | W L M | Supported target | S8 |  |
| AI & code | GitHub stars (`github-stars`) | 0.10.9 | W L M | Supported target | S9 |  |
| Layout | Smart Stack (`stack`) | 0.7.0 | W L M | Supported target | S12 | timed rotation, swipe, dots |
| Layout | Page buttons (`pagebuttons`) | 0.9.28 | W L M | Supported target | S12 |  |
| Control Deck | Application mixer (`audio-mixer`) | 0.8.0 | W L | Supported target | S6 | macOS: master volume only |
| Control Deck | Application volume (`app-volume`) | 0.8.0 | W L | Supported target | S6 | macOS: master volume only |
| Control Deck | Device volume (`device-volume`) | 0.8.0 | W L | Supported target | S6 | macOS: master volume only |
| Control Deck | Channel balance (`audio-balance`) | 0.8.0 | W L | Supported target | S6 | macOS: master volume only |
| Control Deck | Equalizer (`equalizer`) | 0.10.14 | L | Supported target | S6 | PipeWire |
| Control Deck | Audio levels (`audio-meter`) | 0.8.0 | W, L◐ | Supported target | S6 | Linux meters are opt-in, PipeWire only |
| Control Deck | Emergency mute (`panic-mute`) | 0.8.0 | W L | Supported target | S6 | macOS: master volume only |
| Control Deck | Mics off, camera off (`mics-camera-off`) | 0.9.30 | W L | Supported target | S6 | camera part needs OBS |
| Control Deck | Microphone (`microphone`) | 0.8.0 | W L | Supported target | S6 | macOS: master volume only |
| Control Deck | Microphone selection (`audio-inputs`) | 0.8.0 | W L | Supported target | S6 | macOS: master volume only |
| Control Deck | Output selection (`audio-outputs`) | 0.8.0 | W L | Supported target | S6 | macOS: master volume only |
| Control Deck | Push to talk (`push-to-talk`) | 0.8.0 | W L | Supported target | S6 | macOS: master volume only |
| Control Deck | Audio profiles (`audio-profiles`) | 0.8.0 | W L | Supported target | S6 | macOS: master volume only |
| Control Deck | Audio ducking (`audio-ducking`) | 0.8.0 | W | Supported target | S6 |  |
| Control Deck | Media sources (`media-sources`) | 0.8.0 | W L M | Supported target | S6 | Linux and macOS list only the current player |
| Control Deck | Media remote (`media-remote`) | 0.8.0 | W L M | Supported target | S6 | Linux and macOS list only the current player |
| Control Deck | Playback position (`media-seek`) | 0.8.0 | W L M | Supported target | S6 | Linux and macOS list only the current player |
| Control Deck | Shuffle and repeat (`media-modes`) | 0.8.0 | W L M | Supported target | S6 | Linux and macOS list only the current player |
| Control Deck | Music sleep timer (`media-sleep`) | 0.8.0 | W L M | Supported target | S6 | Linux and macOS list only the current player |
| Control Deck | Display brightness (`brightness`) | 0.8.0 | W, L◐ | Supported target | S6 | Linux: KDE Plasma 6.2+ |
| Control Deck | Power plans (`power-plans`) | 0.8.0 | W | Supported target | S6 |  |
| Control Deck | Virtual desktops (`desktops`) | 0.8.0 | W | Supported target | S6 |  |
| Control Deck | Lock and displays (`system-keys`) | 0.8.0 | W L M | Supported target | S6 |  |
| Control Deck | Power controls (`power-controls`) | 0.8.0 | W | Supported target | S6 |  |
| Control Deck | Listen to PC audio (`pc-listen`) | 0.8.0 | W, L◐ | Supported target | S6 | desktop opt-in; Linux needs PipeWire |
| Control Deck | Application dock (`app-dock`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Keyboard shortcuts (`hotkeys`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Macro pad (`macro-pad`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Window layouts (`window-layouts`) | 0.8.0 | W | Supported target | S6 |  |
| Control Deck | Project launcher (`project-launcher`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Text snippets (`snippets`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Presentation remote (`presentation`) | 0.8.0 | W | Supported target | S6 |  |
| Control Deck | Display profiles (`display-profiles`) | 0.8.0 | W | Supported target | S6 |  |
| Control Deck | Focus profiles (`focus-profile`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Meeting controls (`meeting-controls`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Discord controls (`discord-controls`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Meeting profiles (`meeting-profile`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Build and test (`task-runner`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Development servers (`dev-servers`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Computer services (`services`) | 0.8.0 | W | Supported target | S6 |  |
| Control Deck | GitHub workflows (`workflow-runner`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Script pad (`script-pad`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Soundboard (`soundboard`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Internet radio (`radio`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Playlists (`playlists`) | 0.8.0 | W L M | Supported target | S10 | Spotify account on the agent |
| Control Deck | Application routing (`audio-routing`) | 0.8.0 | W◐, L | Supported target | S6 | Windows needs SoundVolumeView |
| Control Deck | External mixer (`external-mixer`) | 0.8.0 | W | Supported target | S6 | Voicemeeter |
| Control Deck | MIDI pad (`midi-pad`) | 0.8.0 | W | Supported target | S6 |  |
| Control Deck | OSC pad (`osc-pad`) | 0.8.0 | W L M | Supported target | S6 | actions configured on the desktop |
| Control Deck | Meeting status (`meeting-status`) | 0.8.0 | W L M | Supported target | S3 |  |
| Control Deck | OBS mixer (`obs-mixer`) | 0.8.0 | W L M | Supported target | S10 |  |
| Control Deck | OBS scenes (`obs-scenes`) | 0.8.0 | W L M | Supported target | S10 |  |
| Control Deck | OBS sources (`obs-sources`) | 0.8.0 | W L M | Supported target | S10 |  |
| Control Deck | OBS recording and stream (`obs-recording`) | 0.8.0 | W L M | Supported target | S10 |  |
| Control Deck | OBS replay buffer (`obs-replay`) | 0.8.0 | W L M | Supported target | S10 |  |
| Control Deck | OBS transition (`obs-transition`) | 0.8.0 | W L M | Supported target | S10 |  |
| Control Deck | OBS virtual camera (`obs-camera`) | 0.8.0 | W L M | Supported target | S10 |  |
| Control Deck | Spotify queue (`media-queue`) | 0.8.0 | W L M | Supported target | S10 | Spotify account on the agent |
| Control Deck | Spotify library (`spotify-library`) | 0.10.14 | W L M | Supported target | S10 | Spotify account on the agent |
| Control Deck | Plex queue (`plex-queue`) | 0.9.28 | W L M | Supported target | S10 |  |
| Control Deck | Plex playlists (`plex-playlists`) | 0.9.28 | W L M | Supported target | S10 |  |
| Control Deck | Spotify favorites (`media-favorites`) | 0.8.0 | W L M | Supported target | S10 | Spotify account on the agent |
| Control Deck | Meeting timer (`meeting-timer`) | 0.8.0 | W L M | Supported target | S6 | phone-local timer |

## iOS exceptions

Each exception names the upstream code that provides the Android behavior and the Apple limitation that blocks it.
"Not possible" here means not possible for an App Store app on an unsupervised iPhone or iPad talking to the stock
agent. Several items could be restored by changing the upstream agent (for example Bluetooth ANCS/AMS on the
computer, or an audio ingest endpoint); that is out of scope for a client-only project and noted as such.

| ID | Android behavior (rows) | Upstream evidence | Apple limitation and evidence | Not possible because |
|---|---|---|---|---|
| EX-1 | Mirror the phone's notifications, ringing and missed calls to the Mac; copy one-time codes (MB-3) | `kt/PhoneNotificationListener.kt:90-150` (a `NotificationListenerService` reading every app's notifications), `kt/NotificationFilter.kt`, `kt/ContactNames.kt`; agent side `A/BridgeApi.cs:136-160` | No notification-listener API exists. ANCS ([spec](https://developer.apple.com/library/archive/documentation/CoreBluetooth/Reference/AppleNotificationCenterServiceSpecification/Introduction/Introduction.html)) gives notifications to Bluetooth LE accessories, not to apps on the phone. [Accessory Notifications](https://developer.apple.com/documentation/accessorynotifications) (iOS 26.5+) forwards notifications to an accessory's companion-app extension, on iPhone, in the EU only | The phone app cannot see other apps' notifications. Routes that could work need either a computer acting as an ANCS accessory (an upstream agent change, out of scope) or the EU-only framework (INV-8) |
| EX-2 | Show and control what the phone itself plays; set the phone's media volume (PH-6, phone source of the `media` widget) | `kt/PhoneMediaMonitor.kt:85-278` (reads other apps' `MediaSession`s through notification access), `kt/MainActivity.kt:1117-1135` | [`MPNowPlayingInfoCenter`](https://developer.apple.com/documentation/mediaplayer/mpnowplayinginfocenter) only publishes the app's own playback; [`systemMusicPlayer`](https://developer.apple.com/documentation/mediaplayer/mpmusicplayercontroller/systemmusicplayer) controls only the Music app; [`outputVolume`](https://developer.apple.com/documentation/avfaudio/avaudiosession/outputvolume): "Only the user can directly set the system volume" | There is no API to read or control another app's playback. A Music-app-only subset is possible but is not the Android behavior |
| EX-3 | Fetch weather, air quality, Hacker News, exchange rates and crypto through the agent when the phone has no internet | `www/main.js:171-184` (`safeFetch` falls back to `/api/proxy`), `A/WidgetFeedProxy.cs`; the route is allowed only on the Android USB tunnel (`A/UsbLink.cs:104-106`) | Not an Apple limit: the iOS USB bridge ends on the agent's Wi-Fi listener (`A/IosUsbBridge.cs:125-138`), whose allow-list excludes `/api/proxy` (`A/Lan.cs:147-182`) | The stock agent refuses the route to every iOS transport. The phone fetches those services directly, as Android does first |
| EX-4 | List and launch the phone's own apps (PH-7, `phoneapps` widget) | `kt/PhoneApps.kt:55-80,170-274`, `kt/MainActivity.kt:1423-1427` | No API lists installed apps. [`canOpenURL`](https://developer.apple.com/documentation/uikit/uiapplication/canopenurl(_:)) answers only for declared schemes (50, or 25 when linked against iOS 27) | Apps and icons cannot be enumerated. Opening a fixed list of known URL schemes is a different feature, not parity |
| EX-5 | Show the phone's next alarm; open the Clock app to add one (PH-8, `alarm` widget) | `kt/MainActivity.kt:1286-1309` (`AlarmManager.nextAlarmClock`, `SET_ALARM` intent) | [AlarmKit](https://developer.apple.com/documentation/alarmkit/alarmmanager/alarms) (iOS 26) "fetches all alarms … that belong to the current client"; nothing reads the Clock app's alarms; there is no documented URL to open its alarm editor | The system alarm list is not readable |
| EX-6 | Make the panel the home screen (DS-19) | `kt/MainActivity.kt:1389-1395` (`HomeAlias` activity alias), agent `cmd package set-home-activity` (`A/AdbReverse.cs:861`) | iOS has no replaceable launcher role | No API exists |
| EX-7 | Keep working in the background and after a reboot: clipboard bridge service, start at boot, permission prompts while another app is in front (IN-AI-3, MB-1) | `kt/ClipboardService.kt` (foreground service), `kt/BridgeBootReceiver.kt` (`BOOT_COMPLETED`) | ["iOS Background Execution Limits"](https://developer.apple.com/forums/thread/685525): the system suspends an app shortly after it leaves the foreground, and there is no general mechanism to run continuously or resume on a network request. [Local Push Connectivity](https://developer.apple.com/documentation/networkextension/local-push-connectivity) keeps a connection only on configured Wi-Fi networks with an Apple-granted entitlement and suits notifications, not this traffic. No launch-at-boot API | The client works only while it is in front. The foreground behavior is a supported target; only the background part is the exception |
| EX-8 | Light the screen, dismiss a swipe lock and bring the panel to the front when the computer returns; sleep the phone when the computer locks (DS-3) | `kt/MainActivity.kt:418-457` (`requestDismissKeyguard`, reorder to front), agent adb `KEYCODE_WAKEUP`, `wm dismiss-keyguard`, `am start`, `KEYCODE_SLEEP` (`A/AdbReverse.cs:444-609`) | No API wakes the display, unlocks the device or foregrounds an app; app-set [brightness](https://developer.apple.com/documentation/uikit/uiscreen/brightness) is reset by the system when the device locks | No API exists. The release half of standby (DS-2) is a supported target |
| EX-9 | Update the app from the agent (PH-9) | `kt/AppUpdate.kt` (`PackageInstaller` with an APK from `GET /api/app/apk`) | [App Review Guideline 2.5.2](https://developer.apple.com/app-store/review/guidelines/): apps may not "download, install, or execute code which introduces or changes features or functionality of the app" | Updates come from the App Store or TestFlight only; the agent answers 404 to iOS anyway (`A/UpdateService.cs:381-394`) |
| EX-10 | Auto brightness and night mode from the room's light level (DS-5, DS-9) | `kt/MainActivity.kt:911,977-1011`, `kt/LightRelay.kt` (light sensor lux) | No ambient light API for App Store apps; [SensorKit lux](https://developer.apple.com/documentation/sensorkit/srambientlightsample/lux) needs the [research entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.sensorkit.reader.allow) for an Apple-approved study | The reading is not available. iOS's own auto-brightness stays in charge; schedule, unreachable and rule triggers for night mode remain supported targets |
| EX-11 | Report battery temperature, charger type and USB data state; rules on phone battery temperature (AR-4, part of PH-2) | `kt/MainActivity.kt:1205-1235` (`ACTION_BATTERY_CHANGED`, sticky `USB_STATE`); agent trigger `phone-battery-temp-above` | [`batteryLevel`](https://developer.apple.com/documentation/uikit/uidevice/batterylevel) and [`batteryState`](https://developer.apple.com/documentation/uikit/uidevice/batterystate-swift.property) exist (with battery monitoring enabled); there is no temperature, charger-type or USB-state API | Only level and charging state are reported; the temperature trigger never fires for an iPhone |
| EX-12 | Everything the agent does to the phone over adb: USB-only pairing, wake and open on plug-in, stay-awake-while-charging and screensaver settings, app install, phone as the computer's microphone (PT-8, PH-10) | `A/AdbReverse.cs` (adb reverse, `content query` for the USB key, `settings put`, `am start`), `A/UsbLink.cs:28-32`, `A/PhoneMic.cs:16-23` (scrcpy-server pushed over adb), `A/Program.cs:669` | usbmuxd only lets the computer open TCP connections into the iPhone (`ios/PhoneBox/README.md` "USB cable"); there is no shell, settings or package service equivalent to adb for an App Store app | The stock agent implements these only through adb. A phone-microphone route for iOS would need a new agent endpoint, which this client-only project cannot add |
| EX-13 | Haptic ticks and vibration patterns on iPad (part of PH-4, DS-16) | `kt/MainActivity.kt:1179-1196` | [Core Haptics](https://developer.apple.com/documentation/corehaptics/preparing-your-app-to-play-haptics): "Some devices don't support haptic feedback, including iPad"; check `supportsHaptics` | No haptic hardware on iPad (Apple Pencil Pro and some trackpads can play haptics, which is not the same feedback). iPhone haptics are a supported target |
| EX-14 | Wave a hand to wake the night or dimmed screen on iPad (DS-10) | `kt/MainActivity.kt:912,987-991` (`Sensor.TYPE_PROXIMITY` to `onAndroidSensor('proximity')`), `www/main.js:3782-3787` | [`isProximityMonitoringEnabled`](https://developer.apple.com/documentation/uikit/uidevice/isproximitymonitoringenabled): "Not all iOS devices have proximity sensors"; setting it to `true` on such a device leaves it `false`. No iPad has the sensor | No sensor. Tap the screen instead; iPhone is a supported target |
| EX-15 | Pin the panel so Home and the app switcher stay on it, from the computer's switch, on an unsupervised device (DS-18) | `kt/MainActivity.kt:1316-1324` (`startLockTask()` from `display.pin`), `A/Config.cs` `DisplayConfig.Pin` | [`requestGuidedAccessSession(enabled:completionHandler:)`](https://developer.apple.com/documentation/uikit/uiaccessibility/requestguidedaccesssession(enabled:completionhandler:)) succeeds only on a supervised device whose MDM profile allows the app in Autonomous Single App Mode; elsewhere the completion reports `false`. [Guided Access](https://support.apple.com/guide/iphone/use-guided-access-iph7fad0d10/ios) can only be started by the user (triple-click) | An app cannot pin itself on a personal device. The panel asks anyway (a supervised device says yes), shows whether Guided Access is on and how to start it |
| EX-16 | Volume up and down turn pages (DS-20) | `kt/VolumeKeys.kt:12-16` (`KEYCODE_VOLUME_UP`/`DOWN` to next/prev, flipped when the phone is upside down), `www/main.js:3965` (`setVolumeKeys` from `display.volumeKeys`) | No public API intercepts the volume buttons. [`AVCaptureEventInteraction`](https://developer.apple.com/documentation/avkit/avcaptureeventinteraction) delivers button events only to an app with an active camera capture session, for capture; running the camera to turn pages would light the camera indicator and is not a capture use. Watching `AVAudioSession.outputVolume` sees a change only after the volume changed (and shows the volume HUD), and [App Review Guideline 2.5.9](https://developer.apple.com/app-store/review/guidelines/#software-requirements) rejects apps that "alter or disable the functions of standard switches, such as the Volume Up/Down" | Not possible without changing the phone's volume or using the camera. Swipe, the page dots, the computer's `goto/next` and `/prev`, and rotation turn pages instead; the connection screen says so when the computer has the switch on |

## Investigation items

Each item has a preliminary finding from the documentation and the check that settles it. The owner slice records
the outcome here, turning the item into a supported target or an iOS exception with evidence.

| ID | Row | Preliminary finding | Settle by |
|---|---|---|---|
| INV-1 | Volume keys flip pages (DS-20) | No public API intercepts the volume buttons. [`AVCaptureEventInteraction`](https://developer.apple.com/documentation/avkit/avcaptureeventinteraction) delivers hardware-button events "only to apps that actively use the camera" and only "for capture use cases" | **Settled (S13): iOS exception EX-16.** No route outside a camera capture session exists, `outputVolume` only reports a change that already happened to the phone's volume, and Guideline 2.5.9 forbids repurposing the buttons. Not built |
| INV-2 | Screen pinning / kiosk (DS-18) | [`requestGuidedAccessSession`](https://developer.apple.com/documentation/uikit/uiaccessibility/requestguidedaccesssession(enabled:completionhandler:)) works only on supervised, MDM-managed devices with the app allowed for Single App Mode. Any user can start [Guided Access](https://support.apple.com/guide/iphone/use-guided-access-iph7fad0d10/ios) by triple-click; `UIAccessibility.isGuidedAccessEnabled` tells the app | **Settled (S13).** Programmatic pinning on unsupervised devices is iOS exception EX-15. Built: with `display.pin` on, the panel asks for Single App Mode (granted on a supervised device with an allowing MDM profile), and the connection screen shows whether Guided Access is on and how to start it. Chosen as the parity for this row (the plan's proposal; the user was not asked, per the slice brief). Device follow-up: Guided Access and a supervised device |
| INV-3 | Wake the computer (MC-5) | Sending to the broadcast address needs the [multicast entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.multicast), granted by Apple on request, plus Local Network permission ([TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)). Unicast to the sleeping computer's IP does not wake it | **Settled for S16 (build), device check pending.** Built without the entitlement: the burst tries 255.255.255.255, the subnet broadcast and the computer's own address, each on its own, and reports what left. Without the entitlement iOS answers a broadcast `sendto` with `EHOSTUNREACH` (Apple DTS, [Broadcasts and Multicasts, Hints and Tips](https://developer.apple.com/forums/thread/772642); [thread 714211](https://developer.apple.com/forums/thread/714211)); the app then says only direct packets went out. A direct (unicast) packet needs no entitlement but reaches a sleeping computer only while the phone still has its hardware address or its NIC answers ARP while asleep, so it is a fallback, not parity. Not possible on iOS: nothing; not yet done: (1) the owner requests the entitlement from Apple and adds it to `App/Support/NativeDeskPanel.entitlements` once granted, (2) a physical-device check of both sends. In the Simulator (the Mac's own network stack, no entitlement check) all three sends leave and a listener on the Mac received valid packets (`docs/proof/s16/`) |
| INV-4 | Proximity wake (DS-10) | [`isProximityMonitoringEnabled`](https://developer.apple.com/documentation/uikit/uidevice/isproximitymonitoringenabled) exists; devices without a sensor (iPads) leave it `false`. Observed behavior, not documented, is that iOS blanks the screen while something is near | **Settled (S13): supported on iPhone, iOS exception on iPad (EX-14).** Built: monitoring runs only while the night screen or the dim shows (so iOS never blanks the panel otherwise), and the "object removed" change (`proximityState` back to `false`) wakes it; AOD stays, like a tap. Device follow-up: an iPhone check that the change arrives reliably |
| INV-5 | Night flashlight torch (DS-7) | The [`torchMode`](https://developer.apple.com/documentation/avfoundation/avcapturedevice/torchmode-swift.property) docs require only `lockForConfiguration`; Apple says nothing about camera permission; developer reports say torch alone shows no prompt | **Settled (S13): supported target.** Built with `lockForConfiguration` + `setTorchModeOn(level:)` only: no `AVCaptureSession`, no `AVCaptureDeviceInput` and no `requestAccess`, the calls that [camera authorization](https://developer.apple.com/documentation/avfoundation/requesting-authorization-to-capture-and-save-media) covers. `NSCameraUsageDescription` is in the Info.plist (QR pairing already needs it). If the flash cannot be lit the white screen is used. Device follow-up: confirm no prompt on an iPhone |
| INV-6 | `phonebox://` pairing scheme (PT-1) | Any app may register a [custom scheme](https://developer.apple.com/documentation/xcode/defining-a-custom-url-scheme-for-your-app); if two apps register the same one, "the app the system targets is undefined". The upstream iOS shell registers `phonebox://`; the upstream pairing page's button opens it | Settled by this repository's `AGENTS.md` (PR 2): the app registers its own `nativedeskpanel` scheme and parses `phonebox://pair` links only when scanned or pasted. The pairing page's "Open in PhoneBox" button therefore does not open this app |
| INV-7 | Send the clipboard from Control Center (MB-2) | iOS 18 Control Center controls run App Intents; whether an intent can read the pasteboard without opening the app and triggering the [paste prompt](https://developer.apple.com/documentation/uikit/uipasteboard) is not documented | Prototype. If it cannot, the control opens the app to its `PasteButton` |
| INV-9 | Android USB power and device controls (PT-8, DS-2, DS-3, PH-2, PH-11) | Investigated for this page, item by item. Charge switching runs on the agent from the phone's level and charging reports (`A/ChargeGuard.cs:70-77`), so it works from iOS: PH-11 is a supported target. Standby release works from `isIdleTimerDisabled` and `batteryState`: DS-2 is a supported target. Waking, unlocking and sleeping the screen, `stay_on_while_plugged_in`, the screensaver switch, the home activity and app installs are adb commands (`A/AdbReverse.cs:444-683,861`) with no iOS equivalent: EX-8 and EX-12. Charger type and USB data state have no iOS API: EX-11 | Settled as listed; re-check if the agent adds a non-adb path |
| INV-8 | Phone notifications through Accessory Notifications (MB-3) | [Accessory Notifications](https://developer.apple.com/documentation/accessorynotifications) (iOS 26.5+, EU devices, iPhone only) forwards notification content to an accessory companion app's extension with the user's consent | Check whether a desktop agent can count as the "accessory" under its terms and transport. Even if so, it is EU-only, so EX-1 stays for everyone else |
