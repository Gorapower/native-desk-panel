# Decisions

Lasting design decisions and their reasons. The rules that follow from them are binding in [AGENTS.md](../AGENTS.md);
iOS exceptions and settled investigation items, with their evidence, are in
[feature-matrix.md](feature-matrix.md#ios-exceptions); open decisions are in
[pending-validation.md](pending-validation.md) (D-1, D-2, FU-3, S-1).

## Ground rules

- **Client only, stock agent.** Behaviour must work against unmodified agent releases
  ([agent-compatibility.md](agent-compatibility.md)). Fork-only features (T3 Code rows, the Summary layout) are read
  from what the agent sends and change nothing for a stock agent.
- **Read-only against the agent's layout.** Pages, widgets, shortcuts and rules are edited on the desktop settings
  page; the phone renders `/api/config`. The only phone-side writes are Note, Checklist and Discord favorites, each
  over the loaded config version (a 409 reloads).
- **Never retry a POST** that may have reached the agent. `ShortcutValueRunner` can retry a value answered 429 (which
  did not run) once, as the stock panel does, but its only user, the Custom HTML bridge, turns that off: there a 429 is
  reported, not retried.
- **Gate on what the agent reports** (config entries, `state` fields, 403/404/501), never on a version string or the
  host OS. The agent exposes no version to the phone.
- **Original UI.** Behaviour is reproduced, not upstream's look: no copied CSS, icons, artwork or layouts. Protocol
  logic from upstream (MIT) may be ported with its notice kept (THIRD-PARTY-NOTICES.md).
- **A row never becomes an iOS exception because it is hard or late.** Each exception names the upstream code and the
  Apple limit that rules it out.

## Data model

Everything a computer owns is scoped to its `HostID`; no global "current host" exists.

| Type | Scope | Where | Notes |
| --- | --- | --- | --- |
| `ClientIdentity` | app install | `Kit/Protocol/ClientIdentity.swift` | App version, `X-PhoneBox-Device` id (kept in `UserDefaults`) and model, sent to every computer |
| `HostID` | computer | `Kit/Hosts/HostCredentials.swift` | The certificate's SHA-256 fingerprint (lowercase hex): stable across address changes and the same key Android uses. A dual-boot PC paired from each OS is two hosts |
| `HostCredentials` | computer | `Kit/Hosts/HostCredentials.swift`, `CredentialStore.swift` | `name, hosts[], port, token, fingerprint, pairedAt, macs`, one Keychain item per host (`AfterFirstUnlockThisDeviceOnly`); `macs` from the claim, refreshed from `GET /api/wake/macs` at most once a minute |
| `HostConnection` | computer | `Kit/Hosts/` | One host's pinned transport, address choice (Wi-Fi, manual addresses, USB relay), poll and retry schedule, health, session (`state`, `config`, `push`, `work`, `approvals`, `quotas`), metrics history and the per-host services (`events`, `prompts`, `phone`, bridge) |
| `HostRegistry` | app | `Kit/Hosts/HostRegistry.swift` | All connections keyed by `HostID`; add, remove, start, stop, overview order |
| `HostLocalStore` | computer | `Kit/Hosts/` | Phone-local state for one host (timers, inbox, overview settings, AOD), cleared when the host is forgotten |
| `WidgetKey` | widget | `Kit/Layout/` | `HostID / pageID / widgetID` (Smart Stack children add `:cardID`); keys phone-local widget state so two hosts never share it |
| `PanelScene` | window | `Kit/Layout/` | Which host and page one window shows; navigation state only |
| `OverviewHostSettings` | computer | `Kit/Overview/OverviewSettings.swift` | Favorites (up to six), metric tiles, hidden and card place in All Computers, in that host's `HostLocalStore` |
| `TargetedActionRunner` | computer | `Kit/Overview/TargetedAction.swift` | Runs an overview action once on the one host it was made for; refuses another host's action; sends nothing to a host that is offline, connecting or refusing this phone |

Per-phone settings (pages, home page, display) come from each host's `/api/config` for this device id, so they are
per host too.

## Multiple computers

- **Failover (MC-3)** follows the upstream iOS client's rules (30 s silence, first other that answers, back to the pick
  every 15 s), decided from each host's own health without extra probes (open: D-1). It applies only to a window that
  shows one computer. A request is never resent to another computer.
- **All Computers never fails over.** Each card stays bound to its computer; an offline computer keeps its card, greyed,
  with its last numbers and "Offline · last update hh:mm:ss (n s ago)". Nothing is shown or sent in its place.
- **Cable.** In a single-computer window the cable computer is shown only when nothing was chosen (open: D-2). While
  All Computers is shown a cable never takes over the window; the card shows the route. The automatic address search
  runs for every shown computer.
- **What "offline" means for an action.** Nothing is sent while the computer is Offline, Not authorized or still
  Connecting; a Stale computer still answers requests, so it gets the action once and its outcome is shown. A send
  that gets no answer is reported for that computer and not retried.
- **No favorites by default**, and every overview action is confirmed with the computer's name in the question and on
  the button, so a new computer's card cannot run anything by accident.
- **Language.** A window follows a computer's `display.language` only when every computer it shows (and, with two iPad
  windows, every window) selects the same one; otherwise the system's.
- **Second window (iPad).** `WindowGroup(id: "computer")` opens one computer in its own window with its own
  `HostPicker`, `PanelScene` and failover.

## Control Deck

- **Value keys (CD-4).** The agent never sends a key's value range to a phone, so no stock widget offers a slider for
  it (on the web panel only Custom HTML pages send values). `ShortcutValueRunner` (pacing, newest value wins, 400
  reported; an optional retry after 429, off for the bridge) serves the Custom HTML bridge.
- **Macros (CD-6)** need nothing beyond running the key; their `page:` steps arrive as `goto` events.
- **Widgets that leave the screen** are detected by their place in the window, because the pager keeps a neighbouring
  page alive off screen: push-to-talk ends, a power hold is dropped, listening stops and the deck feed stops reading.

## Look

The rules and the shared parts are in [AGENTS.md › Look](../AGENTS.md#look); the reasons:

- **Native by default, the computer's own theme on request.** With nothing set in the config the panel uses the
  system's fonts, materials and the app's own accent, so it reads as an iOS app and follows light, dark and the
  accessibility settings. The agent sends its default accent (`#2dd4bf`) even when nobody chose it, so that value on the
  default theme counts as "not set"; every other theme, accent or appearance value wins as before.
- **Liquid Glass only above the pages.** Apple reserves it for controls and navigation. Cards stay opaque because
  numbers must be readable from across a desk and a panel is on for hours; glass over glass blurs both layers. Text
  surfaces (toast, prompt) are tinted with the card color so the page does not show through the words.
- **Deployment target stays iOS 17.** Glass sits behind `#available(iOS 26, *)` in one file
  (`App/Sources/Look/FloatingChrome.swift`) with a system material as the fallback. No iOS 17–25 simulator runtime is
  installed, so the fallback is compiled but not run.
- **Type follows the cell, not the device.** Pages keep the stock 12 × 6 grid, so a cell is about 45 pt high on an
  iPhone and twice that on an iPad. Dynamic Type goes up two steps where cells are large and is capped where they cannot
  hold more, instead of scaling text by hand in each widget.

## Platform choices

- **URL scheme (INV-6).** The app registers only `nativedeskpanel`, never `phonebox`: two apps registering one scheme
  leaves iOS's choice undefined and the stock PhoneBox app may be installed beside this one. `phonebox://pair?…` and
  `https://ersinkoc.github.io/phonebox/pair/#…` links are parsed when scanned or pasted, so the agent's "Open in
  PhoneBox" button does not open this app (`App/Tests/URLSchemeTests.swift`).
- **Kiosk (INV-2).** With `display.pin` on, the panel asks for Single App Mode (granted only on supervised devices with
  an allowing MDM profile) and otherwise shows whether Guided Access is on and how to start it.
- **Wake-on-LAN (INV-3).** Built without the multicast entitlement: each wake tries 255.255.255.255, the subnet
  broadcast and the computer's own address from a socket bound to the phone's link on the computer's network (O-1).
- **Control Center send (INV-7).** Not built: a control's intent cannot present UI and reading another app's pasteboard
  raises the paste prompt; a control that opens the app saves no step. Revisit only with a device test.
- **Feeds without internet (EX-3).** The phone fetches weather, air, Hacker News, rates, crypto and pictures itself;
  the stock agent allows `/api/proxy` only on the Android USB tunnel.
- **Standby against a stock agent.** The agent sends the saved `standby` mode only to its adb USB phone and `"off"` to
  every other client, so with a stock agent the panel always holds the screen; the release path (`data`, `power`) is
  built and tested for an agent that sends it ([agent-compatibility.md](agent-compatibility.md)).
