# Verification record

What has been verified, against which agents, on which simulators and by which method. Each row's status is in
[feature-matrix.md](feature-matrix.md); what is not verified yet is in [pending-validation.md](pending-validation.md);
how to repeat any of it is in [AGENTS.md › Proof](../AGENTS.md#proof).

## Methods

| Method | What it proves | Where |
| --- | --- | --- |
| Unit tests (`kit-test` on macOS; `sim-test` on the iPhone simulator is optional) | Decoding, rules and host-scoped behaviour, from fixtures recorded from a stock agent (`Fixtures/stock-0.10.19/`) or written from the agent's C# records (`Fixtures/synthetic/`), and scripted transports for streams, failover, two hosts at once | `Packages/DeskPanelKit/Tests` |
| App-hosted tests (`app-test`) | Keychain store, URL scheme, widget registry contract, system widgets rendered from every state payload | `App/Tests` |
| Fake agent | The whole app on the simulators against the stock 0.10.19 protocol shapes, with every widget slice's layouts, simulated services and an action log of every POST | `Tools/fake-agent/` |
| Simulated USB dialer | The cable relay's handshake and routing on a simulator (plays usbmuxd's side) | `Tools/usb-dialer/` |
| Stock agent, isolated | The real protocol: Linux x64 release zips, checksum verified, isolated `HOME`/`XDG_*`, auto-update off, only harmless marker shortcuts, run by the four stock tests and by pairing the simulators | AGENTS.md › Proof › 4 |
| Simulator proof | Screenshots of every widget type on both simulators in both orientations, end-to-end passes; driven only through the T3 Device tools | proof simulators below |

Proof simulators: a phone and a tablet leased from the Mac's shared pool ([AGENTS.md › Mac host
rules](../AGENTS.md#mac-host-rules)): General - iPhone 18 Pro (spare: General - iPhone 17) and iPad Air 13-inch (M4),
all iOS 27.3 (December 21 to 28, 2026: the stock iPhone 18 Pro and the same iPad; before that iPhone 17 / iOS 27.2 and
iPad mini (A17 Pro) / iOS 27.0; Xcode 27.2, XcodeGen from Homebrew, Mac mini over SSH). A few early widget passes also
used an iPhone 17e or iPhone 18 Pro on iOS 27.2. The screenshots taken during the build are in git history
(`docs/proof/`, removed after phase 2); the README keeps a few.

Last full run (computer notifications, 2026-12-14): `kit-test` 600 run, 4 skipped (the stock-agent tests without a
pairing link), 0 failures; `app-test` 10 passed; `build` green; `Tools/l10n/l10n.py check` 1429 texts in 24 languages,
0 problems (`sim-test`, optional, last run 2026-12-11: 597 passed, 4 skipped).

## Agent versions

| Version | How | What ran |
| --- | --- | --- |
| **0.10.19** (Linux x64) | Exercised for each area with agent routes (below), at the phase 1 gate and for All Computers. Failover and manual addresses (S14) were checked with unit tests and fake agents only | The four stock tests passed: `StockAgentIntegrationTests` (pair, pinned TLS, wrong pin refused before sending, `/api/state`, wrong key refused, `/api/stream` with a live `notify`, config matching `cfgVersion`, the stream over the USB relay with a simulated dialer, then back on Wi-Fi), `StockDeckIntegrationTests` (tap, long press, toggle, cycle and value, each writing a marker file; refusals), `StockPhoneIntegrationTests` (battery report into the charge guard, claim and `/api/wake/macs` MACs, dictation refused), `StockIntegrationsTests` (every agent-fed read, refusals, a webhook push reaching the session). Fixtures recorded from it per area (below) |
| **0.10.13** (Linux x64) | Exercised at the phase 1 gate (2026-12-08) with `NDP_STOCK_AGENT_VERSION=0.10.13` | The same four tests passed; `/api/websites` and the equalizer (added in 0.10.14) are absent, as expected |
| 0.10.14 – 0.10.18 | Source reading only | Every change after 0.10.13 is additive ([agent-compatibility.md](agent-compatibility.md)); not run |
| 0.11.1 computer notifications | Source reading only (`A/Unix/ComputerNotifications.cs`, `www/main.js` handleNotify) | `notify` with `source: "computer"` and its burst summary (`synthetic/events/computer-notifications.sse`): shown and listed for the session, never stored (`EventsTests`); not run live |
| Windows and macOS builds | Not run | Windows- and macOS-only behaviour is fixture-proven from the agent's C# records (V-1, V-2) |
| Gorapower/phonebox fork, main `6f45960c` | Fixtures written from the fork's `T3Sessions.cs` and `widgets/basic.js` | AI sessions rows with tool `t3` and the sessions widget's `layout: "summary"` (`synthetic/ai/work-t3.json`, `synthetic/config/ai-summary.json`); not run live. The owner's iPad runs against this fork (reports 0.11.0) |

## Recorded from the stock 0.10.19 agent, by area

Fixtures under `Packages/DeskPanelKit/Tests/DeskPanelKitTests/Fixtures/stock-0.10.19/`.

- **Pairing and state** (`state/`, `sse/`): the claim, `/api/state`, a live stream with events, a config change, an
  agent restart and the `?ev=0` replay.
- **Layout** (`config/`): `/api/config` with all 31 templates, an upright page, tablet rows, per-phone pages; the rules
  pause answers.
- **Events** (`events/`): two phones' streams and `?ev=0` answers with `notify` (levels, sound, vibrate, page,
  countdown), `goto` (countdown; a targeted `devices[]` left out of the other phone's stream and poll; `step`
  next/prev), `refresh`, `reload`, a push rule's held `goto` and its `back`, and `state.rules` while active and paused.
- **System** (`system/`): `/api/state` with `ping` and `update`, `/api/procs`, `/api/procs/detail`, `/api/apps`,
  `/api/batteries`, `/api/console` (200 unsupported, 404 not on this phone), a Command widget's output and
  `POST /api/procs/kill` on a throwaway process (200, then 409); the paired app showed its system page and the 0.10.20
  update notice. Windows and macOS payloads are written from `A/SystemMonitor.cs`, `A/Gpus.cs`, `A/PrivacyMonitor.cs`.
- **Control Deck** (`deck/`): `/api/controls/state` and `/levels`, `/api/run` 400/429/500, refused push-to-talk and
  power; the live deck run above.
- **Display** (`display/`): config with standby, theme, pixel shift and dim; `wallpaperRev`, `/api/wallpaper`,
  `/api/photos`.
- **Edits** (`edits/`): a note saved over the loaded version (200 `{version}`), the same write over the old version
  (409), a checklist add, a stale remove (409 `the list changed`), no version (400), an unknown widget (404).
- **Media** (`media/`): `/api/media`, `/api/spectrum` (levels off), `/api/lyrics` (lookup off), `/api/art` 404 and a
  refused `POST /api/media/select`, from an agent with no player. Players, per-app volume, lyrics and spectrum frames
  are checked against the fake agent and fixtures written from `A/Models.cs` and `A/LyricsService.cs`.
- **AI prompts** (`ai/`): `/api/approvals` with a high-risk Bash card and a question with options and typed answers
  raised by synthetic Claude Code hook requests (no real coding agent), each answer's status, `approval` /
  `approval-done` events and a withdrawal. Sessions, quotas and llama-swap with data are written from
  `A/SessionMonitor.cs`, `A/QuotaMonitor.cs`, `A/CodexBar.cs`.
- **Discord, OBS, Spotify, Plex** (`integrations/`): their reads with nothing connected, refusals (400, `ok:false`,
  `discord-favorite` 409 and 400) and the Wi-Fi gate's 403 for settings-only paths.
- **Agent-fed integrations** (`agent-fed/`): Docker, Home Assistant, MQTT, Slack, clipboard, GitHub stars, websites,
  printers, camera, photos, calendar and Steam with nothing set up, their refusals and a webhook push.
- **Phone extras** (`phone/`): a battery report taken by the charge guard (`GET /api/charge` shows it), the MACs, a
  dictation refused with 403 `typing is off`. No Wake-on-LAN packet was sent to a real machine.
- **Web data** (`web/`): `/api/feeds` with a working and a broken feed, `/api/stocks` and `/minutes`, `/api/guba`
  (200, and 404 for a code no widget shows), a refused `POST /api/feeds/open`. The phone-fetched services
  (Open-Meteo, Hacker News, Frankfurter, CoinGecko) are tested from recorded responses (`synthetic/web/recorded/`).
- **Trackpad** (`trackpad/`): with control off the agent refuses both the WebSocket upgrade and `POST /api/trackpad`
  with an empty 403. Frames, the POST fallback and the socket's life are checked against the fake agent.
- **Bridge** (`bridge/`): the Linux release answers both bridge routes with 501 and a wrong key with 403; the macOS
  bridge itself is checked against the fake agent.

## End-to-end passes on both simulators

- **Phase 1 gate (2026-12-08).** From an empty Keychain, fake agent with `synthetic/config/gate.json --deck linux`:
  pairing with the check code, the stock System page with live widgets, one harmless control each
  (`POST /api/run/lamp`, `POST /api/run/scenes`, seen once in the agent's action log), an approval and a question
  answered once each, Stale, Offline with the Wake button, recovery. Then the gate fixes: the Computers widget, the
  clock and AOD weather lines (live Open-Meteo), own-game tiles (on the iPhone one confirmed tap sent one
  `POST /api/run/…`), and, on the iPhone only, camera polling (0 requests in 10 s) and the trackpad socket stopped
  under the night screen (FU-6: the clock's weather read there was not observed).
- **All Computers (2026-12-11).** An isolated stock 0.10.19 agent (three marker shortcuts) and a fake agent
  (`--os macos`) paired together on both simulators, both orientations: each favorite reached only its own computer
  (the stock agent's log and marker files, the fake agent's action log); the stock agent stopped with `SIGSTOP` (cards
  offline, actions refused and never delivered) and resumed; the fake agent dropped with `SIGUSR2` and recovered; a
  third computer on the iPhone; **Open in New Window** opened a second scene on the iPad simulator.
- **Every widget type** of each area on both simulators in both orientations, from the area's fake-agent layout
  (AGENTS.md › Proof › 2), including pseudo-language and Arabic right-to-left passes for localization.
