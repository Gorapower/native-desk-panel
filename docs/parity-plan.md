# Phase 1 parity plan

Phase 1 reproduces every supported Android panel behavior on iPhone and iPad with an original native SwiftUI
interface, except where iOS makes it impossible. [feature-matrix.md](feature-matrix.md) lists each behavior,
its status and the slice below that delivers it; [agent-compatibility.md](agent-compatibility.md) defines the
protocol. This page splits the remaining work into worker-sized slices.

Every slice is one PR and must be provable on its own in the iPhone and iPad Simulators, against recorded fixtures
or a local stock agent (v0.10.19, Wi-Fi & Tailscale on, reached at `https://127.0.0.1:8766` because the Simulator
shares the Mac's network). Start that agent with `--port 18765` (any free port from 1024 to 65535,
`A/AgentEndpoint.cs`) so its settings listener does not take `127.0.0.1:8765`, which the app's USB relay listens on
in S15. No slice depends on a physical device to merge; device-only checks are listed as
follow-ups.

## Ground rules for every slice

- **Host-scoped from the first line.** Phase 2 shows two computers at once, so nothing may assume a single
  computer (see [Data model](#data-model)).
- **Read-only against the agent's layout.** Pages, widgets, shortcuts and rules are edited on the desktop settings
  page; the phone renders `/api/config`. The only phone-side writes are note, checklist and Discord favorites.
- **Never retry a POST** that may have reached the agent.
- **Gate on what the agent reports** (config entries, state fields, 403/404/501), never on a version string or
  on the host OS.
- **Original UI.** Reproduce behavior, not upstream's look: no copied CSS, icons, artwork or layouts from the web
  panel. Upstream is MIT, so protocol logic from `ios/PhoneBox/PhoneBoxKit` may be ported with the notice kept.
- **Fixtures** live with the slice that first needs them: JSON captured from a v0.10.19 agent (or written from
  the C# records when a host cannot produce it, e.g. Windows-only payloads on a Mac), plus SSE transcripts
  replayed by a test transport. Secrets and real machine names are scrubbed.
- **Proof** in each PR: unit tests for decoding and rules, plus Simulator screenshots on one iPhone and one iPad
  in portrait and landscape for anything visible.

## Data model

S0 (T2) delivered the first five types in `Packages/DeskPanelKit`; later slices extend them rather than adding
parallel ones. `AGENTS.md` makes the rule binding: no global or singleton "current host"; views receive the
`HostConnection` they act on.

| Type | Scope | Status | Notes |
|---|---|---|---|
| `ClientIdentity` | app install | S0 (`Kit/Protocol/ClientIdentity.swift`) | App version, `X-PhoneBox-Device` id (kept in `UserDefaults`) and model, sent to every computer |
| `HostID` | computer | S0 (`Kit/Hosts/HostCredentials.swift`) | The certificate's SHA-256 fingerprint (lowercase hex). Stable across address changes and the same key Android uses. A dual-boot PC paired from each OS is two hosts |
| `HostCredentials` | computer | S0; `macs[]` added in S16 (from the claim, refreshed from `GET /api/wake/macs` at most once a minute) | `name, hosts[], port, token, fingerprint, pairedAt`, stored as one Keychain item per host (`Kit/Hosts/CredentialStore.swift`, `AfterFirstUnlockThisDeviceOnly`) |
| `HostConnection` | computer | S0 polls `/api/state`; S1 adds the stream, events, config and push | Owns one host's pinned transport, address choice, poll and retry schedule, health, `state` and metrics history. Later slices add that host's `config`, `push`, `work`, `approvals`, `quotas`, deck state and caches here or in stores it owns, never in a singleton. S15 adds the USB relay as a transport choice |
| `HostRegistry` | app | S0 (`Kit/Hosts/HostRegistry.swift`) | All connections keyed by `HostID`; add, remove, start and stop |
| `WidgetKey` | widget | S2 | `HostID / pageID / widgetID` (Smart Stack children add `:cardID`). Keys phone-local widget state (timers, counters, inbox, selected player) so two hosts never share it |
| `PanelScene` | window | S2; P2 | Which host and page one window shows; navigation state only. Phase 2 (P2) adds All Computers (no host picked: every computer's card, each bound to its own `HostConnection`) and, on iPad, a second window (`WindowGroup(id: "computer")`) with its own `HostPicker`, `PanelScene` and failover |
| `OverviewHostSettings` | computer | P2 (`Kit/Overview/OverviewSettings.swift`) | Favorites, metric tiles, hidden and card place of one computer in All Computers, in that host's `HostLocalStore` |
| `TargetedActionRunner` | computer | P2 (`Kit/Overview/TargetedAction.swift`) | Runs an overview action once on the one host it was made for; refuses another host's action and sends nothing to a host that is offline, connecting or refusing this phone |

Things that are per phone (display settings, per-phone pages, home page) come from that host's `/api/config` for
this device id, so they are per host too. Appearance and themes come from each host's config.

## Slices

`S0` is T2's foundation ([PR 2](https://github.com/Gorapower/native-desk-panel/pull/2)): an XcodeGen app
(`project.yml`, iOS 17.0) with a thin SwiftUI target and the `DeskPanelKit` Swift package. It delivers QR and
paste pairing with the check code and the pinned claim, one Keychain item per host, several paired computers in a
sidebar, a `/api/state` poll with stale and offline states, a first metrics screen with Swift Charts, fixtures
recorded from a stock v0.10.19 agent, and a TLS fake agent for Simulator runs.

Paths below use `Kit/` = `Packages/DeskPanelKit/Sources/DeskPanelKit/`, `App/` = `App/Sources/`,
`Tests/` = `Packages/DeskPanelKit/Tests/DeskPanelKitTests/` and `Fixtures/` = `Tests/Fixtures/`. Protocol, decoding and
rules go in `Kit/` with tests in `Tests/`; SwiftUI views go in `App/`. New fixtures go in `Fixtures/stock-0.10.19/`
when recorded from a stock agent and `Fixtures/synthetic/` otherwise. `Tools/fake-agent/fake_agent.py` is shared:
S1 should make it serve any fixture file by route, so later slices add fixture files instead of editing it.

| ID | Slice | Delivers (matrix rows) | Depends on | Main files touched | Proof |
|---|---|---|---|---|---|
| S0 | Foundation, pairing, first metrics (T2, PR 2) | PT-1, PT-2 (claim and credential storage, without MAC addresses), PT-3, PT-4, PT-5 (LAN; Tailscale addresses are accepted but not yet exercised), ST-1 | — | `project.yml`, `App/Pairing/`, `App/Hosts/`, `App/Metrics/`, `Kit/Hosts/`, `Kit/Pairing/`, `Kit/Protocol/`, `Kit/Transport/`, `Tools/fake-agent/` | done: claim against the stock agent and the fake agent; pin mismatch refused before sending; stale and offline on iPhone, offline on iPad (`docs/proof/README.md`) |
| S1 | Live data core | ST-2…ST-5, EV-1, MC-6, MC-7 | S0 | `Kit/Transport/` (SSE reader), `Kit/Hosts/HostConnection.swift`, `Kit/Protocol/` (config, events), `Tools/fake-agent/`, `Fixtures/stock-0.10.19/` (config, SSE transcripts) | SSE replay → state; drop stream → 1 s polling and back; `evSeq` reset replays `?ev=0` even when a new stream is already live, and a failed or stale first replay stays armed until one applies; `cfgVersion` change reloads config |
| S2 | Layout engine and navigation | DB-1…DB-6, DB-8, DB-9 (registry) | S1 | `Kit/Layout/`, `App/Pages/`, `App/Widgets/Registry/` | grid placement tests (12×6, tablet rows, portrait auto-pack, custom upright, `landscapeHidden`); screenshots of every template on iPhone and iPad, both orientations, with placeholder cards |
| S3 | Widget host and system widgets | ST-6, ST-7, catalog rows marked S3 | S2 | `App/Widgets/System/`, `App/Widgets/Registry/System.swift` (moves the S0 metric cards into widgets) | each widget renders from `state` fixtures (Windows, Linux, macOS payloads) |
| S4 | Time and personal widgets | DB-13 (note, checklist), DS-13, catalog rows marked S4 | S2 | `App/Widgets/Time/`, `App/Widgets/Personal/`, `Kit/Widgets/Edits/` | timers survive relaunch; note and checklist writes send `version` and handle 409 |
| S5 | Media and audio | catalog rows marked S5 | S2 | `App/Widgets/Media/`, `Kit/Media/` | controls hit the right routes; art loads; seek and lyrics follow position; `players`/`playerIndex` switch |
| S6 | Shortcuts and Control Deck | CD-1…CD-12, CD-17, CD-18, catalog rows marked S6 | S2 | `App/Widgets/Deck/`, `Kit/Deck/` (commands, leases) | run with hold and value; toggle/cycle state; PTT lease renew/end on release and backgrounding; power arm → confirm window; deck fixtures for Windows and Linux |
| S7 | Trackpad | CD-13, catalog rows marked S7 | S1, S2 | `App/Widgets/Trackpad/`, `Kit/Trackpad/` (WebSocket on the pinned session) | widget mounts from a configured-page fixture on both Simulators; WebSocket frames recorded by a fixture server; POST fallback with a JSON body; 403 shows "turn on control" |
| S8 | AI coding and approvals | IN-AI-1…IN-AI-5, catalog rows marked S8 | S2 | `App/Widgets/AI/`, `App/Overlays/`, `Kit/AI/` | approval card from fixture: allow, deny, always countdown, question options, custom text, reply card, high-risk double tap; queue order; withdrawal via `approval-done` |
| S9 | Agent-fed integrations | IN-GH, IN-DOCKER, IN-HA, IN-MQTT, IN-PUSH, IN-MISC-1…IN-MISC-6, catalog rows marked S9 | S2 | `App/Widgets/Integrations/`, `Kit/Integrations/` | one fixture per integration; actions send the right query; 403 renders as "not allowed on the computer" |
| S10 | Discord, OBS, Spotify, Plex | IN-DISCORD, IN-OBS, CD-14…CD-16, DB-13 (Discord favorites), catalog rows marked S10 | S6 | `App/Widgets/Discord/`, `App/Widgets/OBS/`, `App/Widgets/Streaming/`, matching `Kit/` folders | fixtures; Discord voice controls; OBS scenes and recording; Spotify library paging |
| S11 | Phone-fetched web widgets and Custom HTML | DB-12, catalog rows marked S11 | S2 | `App/Widgets/Web/`, `App/Widgets/CustomHTML/`, `Kit/Web/` | weather and feeds from recorded responses; Custom HTML in a sandboxed `WKWebView` with the `phonebox` data/run/goto bridge and shortcut allow-list |
| S12 | Smart Stack, events and rules on the phone | DB-7, DB-10, DB-11, EV-2…EV-6, AR-1, AR-3, catalog rows marked S12 | S2 | `App/Widgets/Stack/`, `Kit/Events/`, `Kit/Rules/` | stack rotation and swipe; `goto` queue with countdown, Stay/Go, dwell, touch grace; `back`; targeted `goto` by device id; notify toast, chime, buzz, inbox; rules pause |
| S13 | Display behavior | DS-1, DS-2, DS-4, DS-6…DS-8, DS-10…DS-12, DS-14…DS-18, DS-20, AR-2 | S2, S12 | `App/Display/`, `Kit/Appearance/` | keep-awake toggles with standby (agent silent 12 s → idle timer back on); night schedule and AOD; idle dim; pixel shift; brightness restore; torch; themes, wallpaper and page photos |
| S14 | Multi-computer | PT-5 (Tailscale), PT-6, MC-1…MC-3, catalog row `pcswitch` | S1 | `App/Hosts/`, `Kit/Hosts/` (failover, manual addresses) | two fixture hosts: picker, failover after 30 s, a pinned request that succeeds over a Tailscale (100.64/10) address, with the Mac running the Simulator on the same tailnet as the agent, and the host's `activeAddress` showing which address answered, return to pick every 15 s, forget; per-host widget state isolation test |
| S15 | USB cable | PT-7, PT-9, MC-4 | S1 | `Kit/USB/`, `Kit/Transport/` | handshake unit tests; a Mac-side fixture dialer connects to the Simulator's `127.0.0.1:8765`, answers the nonce and relays to the local agent (started with `--port 18765`); USB preferred over Wi-Fi, fallback on unplug |
| S16 | Phone extras | PT-2 (MAC addresses), PH-1…PH-4, PH-11, MC-5, DS-22, catalog rows marked S16 (PH-5 came with S9's GitHub widget) | S2 | `App/Phone/`, `App/Widgets/Phone/`, `Kit/Phone/`, `Kit/Hosts/HostCredentials.swift` (`macs`) | done: dictation to `/api/dictate` with a scripted recognizer; battery report every 30 s, accepted by a stock 0.10.19 agent's charge guard (`/api/charge` shows it); haptics no-op on iPad; Wake-on-LAN packet, plan and burst tests, packets received from the Simulator (`docs/proof/s16/README.md`) |
| S17 | macOS phone bridge | MB-1, MB-2, MB-4 | S1 | `Kit/Bridge/`, `App/Bridge/`, share extension target in `project.yml` | done: `/api/bridge/stream` fixture replay sets the pasteboard in foreground, `Last-Event-ID` on return; `PasteButton` send; Share extension sends text to a computer picked by name; 403/501 and refused-key states (`docs/proof/README.md`) |
| S18 | Localization | DS-21 | S2 | string catalogs under the repository's `App/Resources/` | pseudo-locale and RTL (Arabic) screenshots; all 24 upstream languages present |

### Phase 2: All Computers (P2)

| ID | Slice | Delivers (matrix rows) | Depends on | Main files touched | Proof |
|---|---|---|---|---|---|
| P2 | Several computers at once | P2-1…P2-6 | S0–S18 | `Kit/Overview/`, `App/Overview/`, `RootView`, `HostListView`, `ComputerPicker`, `NativeDeskPanelApp`, `project.yml` (multiple scenes) | done: a stock 0.10.19 agent and a fake agent paired together on both simulators; one action per computer reaching only its own; one computer offline while the other keeps updating and taking actions, then recovering ([proof/p2/README.md](proof/p2/README.md)); `OverviewTests` |

**Failover with All Computers (decision).** The overview never fails over: each card stays bound to its computer, an
offline computer keeps its card with the time of its last update, and nothing is shown or sent in its place. The
phase 1 failover (MC-3) is unchanged for a window that shows one computer (opened from the list, the overview or a
second window): its own `HostPicker` applies the 30 s / 15 s rules there, as before (D-1 and D-2 stay open). While All
Computers is shown, a computer whose USB cable comes up does not take over the window (its card shows the cable
route), and the automatic address search runs for every shown computer.

### Order and parallelism

```text
S0 ─▶ S1 ─┬─▶ S2 ─┬─▶ S3, S4, S5, S6, S7, S8, S9, S11, S16, S18   (parallel)
          │       ├─▶ S12 ─▶ S13
          │       └─▶ S6 ─▶ S10
          ├─▶ S14
          ├─▶ S15
          └─▶ S17
```

- S1 and S2 are sequential and touch the shared core; nothing else should start until S2 has merged the widget
  registry contract.
- After S2, the widget slices touch disjoint folders and their own fixtures. To keep them conflict-free, S2 ships
  the registry as one file per category (`App/Widgets/Registry/<Category>.swift`) so each slice adds entries only in
  its own file. `project.yml` is shared too; only S17 needs to change it.
- S14, S15 and S17 depend only on S1 and can run beside S2.
- S13 waits for S12 because the night screen also follows the `night` rule and `notify` wakes it.
- S10 reuses S6's deck command client.

### Investigation items to settle before or during the slices

| Item | Owner slice | Question |
|---|---|---|
| INV-1 Volume-key page flip | S13 (settled: iOS exception EX-16) | **No.** `AVCaptureEventInteraction` delivers button events only during an active camera capture session, `outputVolume` only sees a volume change that already happened, and [Guideline 2.5.9](https://developer.apple.com/app-store/review/guidelines/#software-requirements) rejects apps that alter the volume buttons. Upstream: `kt/VolumeKeys.kt:12-16`, `www/main.js:3965`. Dropped; the connection screen says swipe instead |
| INV-2 Kiosk | S13 (settled) | **Decision:** with `display.pin` on, the panel asks for Single App Mode (`requestGuidedAccessSession`, granted only on supervised devices with an allowing MDM profile) and otherwise shows whether Guided Access is on and how to start it. Programmatic pinning on unsupervised devices is iOS exception EX-15 (upstream `kt/MainActivity.kt:1316-1324`) |
| INV-3 Wake-on-LAN | S16 (settled for the build; entitlement and device check pending) | **Built without the entitlement.** Each wake tries 255.255.255.255, the subnet broadcast and the computer's own address on a socket bound to the phone's link on the computer's network. Without `com.apple.developer.networking.multicast` iOS refuses broadcasts with `EHOSTUNREACH` ([DTS hints](https://developer.apple.com/forums/thread/772642)); the direct packet needs no entitlement but wakes a sleeping computer only while its hardware address is still known (ARP cache, NIC ARP offload). Pending, not an iOS exception: the owner requests the entitlement from Apple (then add it to the app's entitlements); a physical-device check of both sends. See [feature-matrix.md › INV-3](feature-matrix.md#investigation-items) |
| INV-4 Proximity wake | S13 (settled) | Built on iPhone: proximity monitoring only while the night screen or the dim shows; the "object removed" change wakes it. iPad has no sensor: iOS exception EX-14 (upstream `kt/MainActivity.kt:912,987-991`, `www/main.js:3782-3787`). Reliability on a real iPhone is a device follow-up |
| INV-5 Torch permission | S13 (settled) | Built with `lockForConfiguration` and `setTorchModeOn(level:)` only (no capture session or input, the calls camera authorization covers); the white screen when the flash cannot be lit. That no prompt appears is a device follow-up |
| INV-6 `phonebox://` scheme | S14 (settled) | **Decision:** the app registers only its own `nativedeskpanel` scheme (`project.yml`) and never `phonebox`, because two apps registering one scheme leaves iOS's choice undefined and the stock PhoneBox app may be installed beside this one. `phonebox://pair?…` and `https://ersinkoc.github.io/phonebox/pair/#…` links are still parsed when scanned or pasted, and `nativedeskpanel://pair?…` opens the app. Consequence: the agent's "Open in PhoneBox" button does not open this app; users scan or paste. Checked by `App/Tests/URLSchemeTests.swift` (only `nativedeskpanel` in the built Info.plist; both link forms parse) |
| INV-7 Control Center clipboard send | S17 (settled: not built) | Can an iOS 18 `ControlWidget` intent read the pasteboard without opening the app? **No supported way found.** A control's intent runs in the widget extension and cannot present UI: Apple DTS describes controls as quick actions without opening the app, and intents run from controls cannot show dialogs ([forums 759853](https://developer.apple.com/forums/thread/759853), [789371](https://developer.apple.com/forums/thread/789371)); reading another app's pasteboard text without a paste control raises the paste prompt ([UIPasteboard](https://developer.apple.com/documentation/uikit/uipasteboard)), and no exemption for controls is documented. The only working form is a control whose `OpenIntent` opens the app on a chosen computer's `PasteButton`, which saves no step over the app itself and needs a per-control computer choice; not built. Revisit only with a physical device test of `UIPasteboard` from a control's `perform()` |

Physical-device follow-ups (not merge blockers): USB relay with a real usbmuxd on macOS, Linux and Windows hosts;
Local Network prompt; Wake-on-LAN (broadcast refused without the entitlement, the direct packet, a real sleeping
computer); dictation with the microphone and speech recognition prompts, on-device recognition; the battery level and
charging state from a real battery; haptics and torch (no camera prompt, flash lit); Guided Access and Single App Mode
on a supervised device; proximity wake on an iPhone; real screen brightness for the night screen and its restore;
Auto-Lock sleeping the screen after the standby release.

Pending follow-ups left by S9 (not taken into S16, which owns neither file): pausing camera widgets behind the night
screen needs a night signal in the widget environment (an S2/S13 change to `WidgetView`/`HostPanelView`) and then the
camera views in `App/Widgets/Integrations/`; own-game shortcut tiles in the Steam game library belong to S9's
`Kit/Integrations/` and views. Both stay with a future integrations follow-up.
