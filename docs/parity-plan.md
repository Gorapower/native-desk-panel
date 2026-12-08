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

| Type | Scope | Notes |
|---|---|---|
| `DeviceIdentity` | app install | One `X-PhoneBox-Device` id (≤32 alnum) and model string, sent to every computer |
| `HostID` | computer | The certificate's SHA-256 fingerprint (lowercase hex). Stable across address changes and the same key Android uses. A dual-boot PC paired from each OS is two hosts |
| `PairedHost` | computer | `id, name, hosts[], port, fingerprint, macs[], addedAt, lastSeen`; the token lives in the Keychain under the host id (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) |
| `HostConnection` | computer | Pinned client, transport choice (USB relay or Wi-Fi addresses), SSE stream and poll fallback. Owns no UI |
| `HostSession` | computer | Observable live data for one host: `state`, `config`, `push`, `work`, `approvals`, `quotas`, events, deck state, caches. Created per host, never a singleton |
| `WidgetKey` | widget | `HostID / pageID / widgetID` (Smart Stack children add `:cardID`). Keys phone-local widget state (timers, counters, inbox, selected player) so two hosts never share it |
| `PanelScene` | window | Which host and page one window shows. Phase 1 has one scene; phase 2 adds a second scene or split view with its own host |

Things that are per phone (display settings, per-phone pages, home page) come from that host's `/api/config` for
this device id, so they are per host too. Appearance and themes come from each host's config.

## Slices

`S0` is the foundation already assigned to T2 (`t3/ios-app-foundation-pairing-metrics`). Its exact scope is T2's;
this plan assumes it delivers the app target, QR and paste pairing with the pinned claim, Keychain storage and a
first metrics screen, and that it adopts the data model above. If it does not, `S1` absorbs the gap.

| ID | Slice | Delivers (matrix rows) | Depends on | Main files touched | Proof |
|---|---|---|---|---|---|
| S0 | Foundation, pairing, first metrics (T2) | PT-1…PT-5, ST-1 | — | app target, `Pairing/`, `Storage/`, `Networking/` | claim against fixture and local agent; pin mismatch rejected |
| S1 | Live data core | ST-2…ST-5, EV-1, MC-6, MC-7 | S0 | `AgentKit/Stream*`, `AgentKit/Poller*`, `Model/HostSession*`, fixtures `state/`, `sse/` | SSE replay → state; drop stream → 1 s polling and back; `evSeq` reset replays `?ev=0` even when a new stream is already live, and a failed or stale first replay stays armed until one applies; `cfgVersion` change reloads config |
| S2 | Layout engine and navigation | DB-1…DB-6, DB-8, DB-9 (registry) | S1 | `Layout/`, `Pages/`, fixtures `config/` | grid placement tests (12×6, tablet rows, portrait auto-pack, custom upright, `landscapeHidden`); screenshots of every template on iPhone and iPad, both orientations, with placeholder cards |
| S3 | Widget host and system widgets | ST-6, ST-7, catalog rows marked S3 | S2 | `Widgets/Registry/`, `Widgets/System/` | each widget renders from `state` fixtures (Windows, Linux, macOS payloads) |
| S4 | Time and personal widgets | DB-13 (note, checklist), DS-13, catalog rows marked S4 | S2 | `Widgets/Time/`, `Widgets/Personal/` | timers survive relaunch; note and checklist writes send `version` and handle 409 |
| S5 | Media and audio | catalog rows marked S5 | S2 | `Widgets/Media/` | controls hit the right routes; art loads; seek and lyrics follow position; `players`/`playerIndex` switch |
| S6 | Shortcuts and Control Deck | CD-1…CD-12, CD-17, CD-18, catalog rows marked S6 | S2 | `Widgets/Deck/`, `AgentKit/Leases*` | run with hold and value; toggle/cycle state; PTT lease renew/end on release and backgrounding; power arm → confirm window; deck fixtures for Windows and Linux |
| S7 | Trackpad | CD-13, catalog rows marked S7 | S1, S2 | `Widgets/Trackpad/`, `AgentKit/WebSocket*` | widget mounts from a configured-page fixture on both Simulators; WebSocket frames recorded by a fixture server; POST fallback with a JSON body; 403 shows "turn on control" |
| S8 | AI coding and approvals | IN-AI-1…IN-AI-5, catalog rows marked S8 | S2 | `Widgets/AI/`, `Overlays/Approval*` | approval card from fixture: allow, deny, always countdown, question options, custom text, reply card, high-risk double tap; queue order; withdrawal via `approval-done` |
| S9 | Agent-fed integrations | IN-GH, IN-DOCKER, IN-HA, IN-MQTT, IN-PUSH, IN-MISC-1…IN-MISC-6, catalog rows marked S9 | S2 | `Widgets/Integrations/` | one fixture per integration; actions send the right query; 403 renders as "not allowed on the computer" |
| S10 | Discord, OBS, Spotify, Plex | IN-DISCORD, IN-OBS, CD-14…CD-16, DB-13 (Discord favorites), catalog rows marked S10 | S6 | `Widgets/Discord/`, `Widgets/OBS/`, `Widgets/Streaming/` | fixtures; Discord voice controls; OBS scenes and recording; Spotify library paging |
| S11 | Phone-fetched web widgets and Custom HTML | DB-12, catalog rows marked S11 | S2 | `Widgets/Web/`, `Widgets/CustomHTML/` | weather and feeds from recorded responses; Custom HTML in a sandboxed `WKWebView` with the `phonebox` data/run/goto bridge and shortcut allow-list |
| S12 | Smart Stack, events and rules on the phone | DB-7, DB-10, DB-11, EV-2…EV-6, AR-1, AR-3, catalog rows marked S12 | S2 | `Widgets/Stack/`, `Events/`, `Rules/` | stack rotation and swipe; `goto` queue with countdown, Stay/Go, dwell, touch grace; `back`; targeted `goto` by device id; notify toast, chime, buzz, inbox; rules pause |
| S13 | Display behavior | DS-1, DS-2, DS-4, DS-6…DS-8, DS-10…DS-12, DS-14…DS-18, DS-20, AR-2 | S2, S12 | `Display/`, `Appearance/` | keep-awake toggles with standby (agent silent 12 s → idle timer back on); night schedule and AOD; idle dim; pixel shift; brightness restore; torch; themes, wallpaper and page photos |
| S14 | Multi-computer | PT-6, MC-1…MC-3, catalog row `pcswitch` | S1 | `Hosts/`, `Pairing/` (list UI) | two fixture hosts: picker, failover after 30 s, return to pick every 15 s, forget; per-host widget state isolation test |
| S15 | USB cable | PT-7, PT-9, MC-4 | S1 | `USB/` | handshake unit tests; a Mac-side fixture dialer connects to the Simulator's `127.0.0.1:8765`, answers the nonce and relays to the local agent (started with `--port 18765`); USB preferred over Wi-Fi, fallback on unplug |
| S16 | Phone extras | PH-1…PH-5, PH-11, MC-5, DS-22, catalog rows marked S16 | S2 | `Phone/` | dictation to `/api/dictate` with a mocked recognizer; battery report every 30 s, accepted by the agent's charge guard; haptics no-op on iPad; Wake-on-LAN packet builder tests |
| S17 | macOS phone bridge | MB-1, MB-2, MB-4 | S1 | `Bridge/`, share extension target | `/api/bridge/stream` replay sets the pasteboard in foreground; `PasteButton` send; Share extension sends text; 403/501 states |
| S18 | Localization | DS-21 | S2 | `Localization/` | pseudo-locale and RTL (Arabic) screenshots; all 24 upstream languages present |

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
  the registry as one file per category (`Widgets/Registry/<Category>.swift`) so each slice adds entries only in its
  own file.
- S14, S15 and S17 depend only on S1 and can run beside S2.
- S13 waits for S12 because the night screen also follows the `night` rule and `notify` wakes it.
- S10 reuses S6's deck command client.

### Investigation items to settle before or during the slices

| Item | Owner slice | Question |
|---|---|---|
| INV-1 Volume-key page flip | S13 | Can `AVCaptureEventInteraction` be used without a capture session, and would App Review accept it? Otherwise drop |
| INV-2 Kiosk | S13 | Is "detect Guided Access and show how to start it" enough parity for screen pinning on unsupervised devices? |
| INV-3 Wake-on-LAN | S16 | Request the multicast entitlement; until granted, check whether a subnet-directed broadcast fails on device |
| INV-4 Proximity wake | S13 | Is an "object removed" transition usable as wake, given iOS blanks the screen while covered? iPhone only |
| INV-5 Torch permission | S13 | Does torch use trigger the camera permission prompt? |
| INV-6 `phonebox://` scheme | S0/S14 | Register the same scheme as upstream for the pairing page's button (collides with the upstream iOS shell) or only accept scanned and pasted links? |
| INV-7 Control Center clipboard send | S17 | Can an iOS 18 `ControlWidget` intent read the pasteboard without opening the app? |

Physical-device follow-ups (not merge blockers): USB relay with a real usbmuxd on macOS, Linux and Windows hosts;
Local Network prompt; Wake-on-LAN; haptics and torch; Guided Access.
