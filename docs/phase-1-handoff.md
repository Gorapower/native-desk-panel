# Phase 1 handoff

**Verdict: gate not met.** The client is complete for every planned slice (S0–S18) and passes its tests, stock-agent
checks and simulator proof, but the gate asks for the supported behaviors to be verified on the platforms and agent
versions claimed, and that is not true yet: three small functional gaps remain, no stock Windows or macOS agent was
run, and the live-service, real-cable and physical-device checks are pending. [Blockers](#what-blocks-the-gate) lists
exactly what stands between this state and a met gate. Phase 2 (two computers at once) should not start until the
owner either clears those items or re-scopes them.

Review date: 2026-12-08, rebased and brought up to date on 2026-12-11. Matrix statuses: [feature-matrix.md](feature-matrix.md) (every row re-rated in this review).
Proof of this review: [proof/gate/README.md](proof/gate/README.md).

## Source

| | |
| --- | --- |
| Repository | `Gorapower/native-desk-panel` |
| Reviewed | `main` at `2afbac8` ("Trackpad (S7) (#20)"), PRs 1–20, slices S0–S18; then rebased on `e272c1c` (PRs 21 and 22, below) |
| Gate branch | `t3/phase-1-parity-gate` (this document, the matrix statuses and the gate fixes below) |
| Upstream reference | `ersinkoc/phonebox` at `93f0f1f` (agent identical to v0.10.19), read only |

## Build and test

From the repository root on Linux (no Xcode), against the Mac `gora-macmini` over SSH (`AGENTS.md` › Proof):

```sh
Tools/mac-remote.sh sync       # rsync to /Volumes/Work/Worktrees/remote-builds/native-desk-panel/<branch>
Tools/mac-remote.sh kit-test   # swift test, macOS
Tools/mac-remote.sh sim-test   # xcodebuild test -scheme DeskPanelKit, iPhone 17 / iOS 27.2
Tools/mac-remote.sh app-test   # xcodegen + xcodebuild test -scheme NativeDeskPanel (app-hosted)
Tools/mac-remote.sh build      # Simulator build
Tools/mac-remote.sh install    # both proof simulators
```

| Run | kit-test | sim-test | app-test | build |
| --- | --- | --- | --- | --- |
| `main` `2afbac8` | 649 run, 4 skipped, 0 failures | 644 passed, 4 skipped | 11 passed | green |
| Gate branch before the rebase | 652 run, 4 skipped, 0 failures | 647 passed, 4 skipped | 11 passed | green |
| Gate branch head, rebased on `e272c1c` (2026-12-11, staged on `/Volumes/Work`) | 659 run, 4 skipped, 0 failures | 654 passed, 4 skipped | 11 passed | green |

The 4 skipped tests are the stock-agent tests, which need a pairing link (below). `Tools/l10n/l10n.py check`: 1375
texts, 0 problems (the gate fixes add no text).

## Agent versions

| Version | How | What ran |
| --- | --- | --- |
| **0.10.19** | **Exercised.** Linux x64 release zip, checksum verified, isolated `HOME`/`XDG_*`, auto-update off, harmless marker shortcuts only | All four stock tests passed: `StockAgentIntegrationTests` (pair, pinned TLS, wrong pin, poll, stream, live `notify`, USB relay leg with a simulated dialer and Wi-Fi fallback), `StockDeckIntegrationTests` (tap, long press, toggle, cycle, value, refusals; marker files written), `StockPhoneIntegrationTests` (battery report into the charge guard, MACs, dictation refused), `StockIntegrationsTests` (every agent-fed read, refusals, a webhook push reaching the session). Every slice also ran its own stock checks against 0.10.19 |
| **0.10.13** (oldest claimed) | **Exercised** in this review, same setup, `NDP_STOCK_AGENT_VERSION=0.10.13` | The same four tests passed. The equalizer and `/api/websites` (added in 0.10.14) are absent, as expected; neither widget exists in that agent's catalog |
| 0.10.14 – 0.10.18 | **Source reading only** (`agent-compatibility.md`: every change after 0.10.13 is additive) | not run |
| Windows and macOS builds of any version | **Not run.** Windows- and macOS-only behaviors are fixture-proven from the agent's C# records | — |

The simulator pass used the fake agent (`Tools/fake-agent/`), which serves shapes recorded from 0.10.19.

## Device evidence

[proof/gate/README.md](proof/gate/README.md), iPhone 17 / iOS 27.2 and iPad mini (A17 Pro) / iOS 27.0, both starting
from an empty Keychain: pairing with the check code, the stock System page with live widgets, a harmless control
(one `POST /api/run/lamp`, one `POST /api/run/scenes`), approval cards (Allow, a question answer; each sent once and
accepted), Stale, Offline with the Wake button, recovery; then each gate fix on the simulators. Earlier slice proof
(both simulators, both orientations, every widget type) is indexed in [proof/README.md](proof/README.md) and the
`proof/s*/` folders.

## Fixed in this review

| # | What | Proof |
| --- | --- | --- |
| G-1 | **Computers widget (`pcswitch`, MC-2) had no registry entry** and drew a placeholder card. Now lists the paired computers and switches this window's computer (navigation only; nothing is sent), or offers to pair another; a single menu button at the stock minimum of 2 × 1 (seen on the iPhone only; a custom title in that menu built and not screenshotted); options logic in `Kit/Hosts/ComputerSwitch.swift`, tests `ComputerSwitchTests` | both simulators |
| G-2 | **Clock widget had no weather line** although the stock default is `weather: true` (S4 left it to S11, S11 did not add it). Now shows the phone's own Open-Meteo reading for the computer's place, read only while shown; the pause under the night screen is the camera's `panelCovered` switch, checked in code, not observed | both simulators |
| G-3 | **Camera kept polling under the night screen** (S9 follow-up) | iPhone: 0 requests in 10 s under the night screen, polling again after |
| G-4 | **Trackpad socket stayed open under the night screen** (S7 follow-up) | iPhone: socket closed by the phone, reopened after |
| G-5 | Stock tests assumed 0.10.19: now version-aware (`NDP_STOCK_AGENT_VERSION`) so the oldest claimed release can be run | 0.10.13 run above |
| G-6 | Matrix: every status re-rated from evidence; `github` widget's slice corrected to S9; README's "placeholder cards" text and 0.10.13 "not run" line updated | — |

## Merged after the review started

| PR | What | Evidence | Status in the matrix |
| --- | --- | --- | --- |
| 21 | AI sessions: T3 Code rows (tool `t3`, from the Gorapower/phonebox fork) and the sessions widget's Summary layout; a build signed without the App Group keeps hosts in the app's own Keychain group | `CodingSessionTests`, simulator screenshots in [proof/ai-summary/](proof/ai-summary/README.md) (fake agent, rows written from the fork) | IN-AI-1 and `sessions`: **Fixture-proven**; T3 Code rows depend on the fork, not a stock agent |
| 22 | AI sessions: `/api/work` also read every 30 s beside a live stream, so one lost `work` frame no longer leaves old rows on screen | unit tests (`AITests`), [proof/d2/findings.md](proof/d2/findings.md) | IN-AI-1: **Fixture-proven** |

The gate branch's tests were re-run on top of `e272c1c` (numbers above).

## iOS exceptions

Unchanged and sound: each names the upstream code that provides the Android behavior and the Apple documentation
that rules it out ([feature-matrix.md › iOS exceptions](feature-matrix.md#ios-exceptions)). Reviewed: EX-1 phone
notifications on the Mac (no notification-listener API), EX-2 the phone's own music (`MPNowPlayingInfoCenter` is the
app's own), EX-3 feed fallback through the agent (the stock agent allows `/api/proxy` only on the Android USB tunnel;
the phone fetches directly instead), EX-4 phone apps launcher, EX-5 next alarm (AlarmKit reads only the app's own),
EX-6 home screen role, EX-7 background work (suspension), EX-8 wake and unlock the phone, EX-9 app updates from the
agent (App Review 2.5.2), EX-10 ambient light (SensorKit needs a research entitlement), EX-11 battery temperature and
charger details, EX-12 everything the agent does over adb, EX-13 haptics on iPad, EX-14 proximity on iPad, EX-15
pinning an unsupervised device, EX-16 volume keys. The two widget types that are exceptions (`alarm`, `phoneapps`)
are not registered and show as unavailable. Investigation items INV-1 to INV-6, INV-8 and INV-9 are settled in the
matrix; INV-7 (Control Center send) was not built and is out of phase 1.

## Gaps and follow-ups

Open gaps (claimed, missing on the gate branch):

| # | Gap | Size |
| --- | --- | --- |
| F-1 | **AOD weather line** (DS-6): the night screen turned on from the overview should show the weather under the clock when the computer has a place set. The feed exists (`WeatherReport.feed(host:place:)`); the night screen is drawn by the display controller, outside a widget, so it needs its own watch | S, about half a day |
| F-2 | **Own-game tiles in Game library** (`steam-library` option `games`): shortcut tiles that run through the deck (S9 follow-up) | S–M, about a day |
| F-3 | **Trackpad haptics ignore `display.vibrate` and the night quiet**: the widget plays `UIImpactFeedbackGenerator` directly instead of through `PhoneHaptics` (S7 follow-up) | XS, a couple of hours |

Validation still pending (implemented, not verified; the matrix marks each row):

| # | Item | Needs | Size |
| --- | --- | --- | --- |
| V-1 | Stock **Windows** agent: App console, per-app audio, ducking, power plans, desktops, window layouts, services, MIDI/Voicemeeter, clipboard history, screen camera, Discord screen share | an isolated Windows VM | M, 2–3 days |
| V-2 | Stock **macOS** agent: phone bridge (MB-1/2/4), trackpad gestures | a spare Mac or user account (not the shared desktop's clipboard) | M, 1–2 days |
| V-3 | **Live services** for S9 and S10: Docker/Podman, Home Assistant (and dashboard), MQTT broker, Slack, GitHub (`gh`), websites, Klipper/OctoPrint/Bambu, IP cameras, photo folder and Immich, ICS calendars, Steam, Discord, OBS (obs-websocket), Spotify (Development Mode app), Plex | the owner's accounts and services | L, 3–5 days |
| V-4 | **Trackpad on a real pointer** (S7) | a disposable VM with the agent's trackpad control on; never the owner's desktop | S |
| V-5 | **Tailscale transport** (S14, PT-5) | a phone and agent on a tailnet | S |
| V-6 | **Physical devices**: QR scan, a real USB cable with usbmuxd on macOS/Linux/Windows (S15), keep-awake and Auto-Lock release, brightness, torch without a camera prompt, proximity wake, Guided Access/Single App Mode (supervised), microphone and dictation, haptics, real battery and the battery reminder, Wake-on-LAN of a sleeping machine, the Local Network permission wait | an iPhone and an iPad, signing | M, about 2 days |

**Owner-observed, not verified in this review.** The app now runs on the owner's physical iPad Pro, built with a
personal signing team: that build has no App Group, so the hosts' Keychain items stay in the app's own group and the
Share extension cannot see the paired computers (MB-2's share sheet path does not work on that install). The owner
paired it with a fork of the agent (Gorapower/phonebox) that reports version 0.11.0, not a stock release; the AI
sessions findings in [proof/d2/findings.md](proof/d2/findings.md) come from that pairing. This review did not use the
iPad, so none of V-6 is checked on it; it is the natural place to start V-6, against a stock agent.

Owner actions and open decisions:

| # | Item |
| --- | --- |
| O-1 | **Request Apple's multicast entitlement** (`com.apple.developer.networking.multicast`) for Wake-on-LAN broadcasts from a device (S16, INV-3). The direct packet to the computer's own address works without it |
| O-2 | **362 low-confidence translations** in [proof/s18/translation-doubts.md](proof/s18/translation-doubts.md) need a native speaker's review; the catalog is complete (`l10n.py check`: 0 problems) |
| D-1 | **Failover health, PR 5 reviewer dispute (open).** `HostPicker` decides failover from the health each host's own connection already keeps (its stream and poll), never sending a probe of its own; the reviewer asked for fresh probes, as the upstream iOS client does (`AgentClient` probes the other computers on the `Failover` schedule). Trade-off: no request ever goes to a computer only because of the picker, and no request is resent elsewhere, but "answers" can be as old as that host's poll interval. Unit-tested (`MultiComputerTests`) and shown on the simulators (S14). The owner should accept the cached-health design or ask for probes |
| D-2 | **Cable wins only when nothing is chosen.** Upstream switches to the computer on the cable and disables the picker while it is plugged in; here a window keeps an explicit choice and the cable computer is shown only when none was made (S15, `RootView`), and neither the title menu nor the Computers widget is disabled. This follows the host-scoped, per-window model; confirm or change before phase 2 |
| D-3 | **Approval send reservation durability (PR 13 limit).** An answer is reserved in the host's `HostLocalStore` before it is sent, so a relaunch does not send it again. The store is `UserDefaults`, whose writes are not flushed synchronously: if the app is killed in the moment between the tap and the system's flush, the reservation can be lost and the card, if the agent still lists it, is shown again after relaunch (a second tap would send a second answer). Not reproducible on the Simulator without killing the process at that instant; a file write with `fsync` before the send would close it (XS) |
| D-4 | Smaller notes from slice proof: pinning turned back on while a disable request is still out can stay unpinned until the next activation (S13); the Home Assistant dashboard's web view takes horizontal swipes over it (S9); the `auto` page bar mode and the rules pause button against a live agent were not exercised on the simulators (S2) |

## What blocks the gate

1. The open gaps F-1, F-2 and F-3 (about two days together).
2. The supported Windows and macOS hosts were never run with a stock agent (V-1, V-2); rows that only those hosts
   provide are fixture-proven, not verified.
3. Real-host validation of the S9 and S10 integrations, the trackpad pointer and Tailscale (V-3, V-4, V-5).
4. The physical-device items, including the real USB cable (V-6), and the multicast entitlement for Wake-on-LAN
   broadcasts (O-1).

Recommendation: fix F-1 to F-3 first (they are small and need nothing from the owner). For 2–4, either run them
(they need the owner's machines, accounts and devices) or record an explicit owner decision that phase 1 accepts
those rows as fixture-proven or pending and phase 2 may start; the decisions D-1 and D-2 should be settled before
phase 2 builds on the per-window picker.
