# Phase 2 handoff: All Computers

Phase 2 is the owner's headline feature: several paired computers on screen at once, with live information and
actions on each, typically an iPad under the monitor showing a Mac and a Linux machine together. It is built and
proven on the simulators against a stock agent and a fake agent; what is left is the owner's real Mac plus Linux
pair on the physical iPad (below) and the phase 1 items, which stay open.

## Source

| | |
| --- | --- |
| Repository | `Gorapower/native-desk-panel` |
| Base | `main` at `506ea5f` ("Close the phase 1 gate's gaps…", #24) |
| Change | Branch `t3/p2-all-computers` (PR "All Computers: two computers live side by side with actions bound to each"), squash-merged into `main`; the merge commit carries that title. Tests and proof ran on the branch head before the merge |
| Upstream reference | `ersinkoc/phonebox` at `93f0f1f` (agent identical to v0.10.19), read only; no agent change |

## What was built

| Area | Where | What |
| --- | --- | --- |
| Overview model | `Kit/Overview/HostOverview.swift` | `HostOverview`: one computer's phase, the time its data last changed, route, metrics (CPU, memory, GPU, hottest temperature, network, fullest disk, uptime), unanswered permission prompts and sessions waiting, running and failed; `HostConnection.overview(at:)` reads only that host |
| Targeted actions | `Kit/Overview/TargetedAction.swift` | `TargetedAction(hostID, shortcutID)` and `TargetedActionRunner`, made for one host: runs `POST /api/run/{id}` once; refuses an action naming another host; sends nothing while the host is offline, connecting or refusing this phone; reports "Done on X", "X is not answering. Nothing was sent.", "No answer from X. It may still have run there." or the agent's refusal, always naming the computer; a second tap while one is out sends nothing |
| Settings per computer | `Kit/Overview/OverviewSettings.swift` | `OverviewHostSettings` (favorites up to six, metric tiles, hidden, place) in that host's `HostLocalStore` (`overview.settings`); `OverviewArrangement` and `HostRegistry.overviewOrder` / `moveInOverview` put the cards together, each host keeping only its own place |
| Overview UI | `App/Sources/Overview/` | `AllComputersView` (iPad regular size: cards side by side, as many columns as fit, at most one per computer; iPhone: compact rows plus one full card, below in portrait, beside in landscape), `HostOverviewCard` (status, route, OS, freshness line, metric tiles with CPU sparkline, attention, favorites with a confirmation naming the computer, Open, a menu with Open in New Window, Customize, Move, Hide), `OverviewSettingsSheet` |
| Navigation | `RootView`, `HostListView`, `ComputerPicker` | A sidebar row **All Computers** (two or more paired, with "n of m online · k waiting"); the detail shows All Computers when it is chosen or nothing is picked; the title menu and the page overview's Computers button go back to it |
| Second window (iPad) | `NativeDeskPanelApp`, `project.yml` | `UIApplicationSceneManifest.UIApplicationSupportsMultipleScenes`; `WindowGroup(id: "computer", for: String.self)` opens one computer in its own window with its own picker; the registry loads once for all windows (`loadIfNeeded`); `Localization.setOverrideLanguage(_:window:)` follows a computer's language only while every window (and every card of All Computers) asks for the same one |

Nothing needs a newer or patched agent: the overview reads what each host's connection already reads, and its only
command is the shortcut run every stock release since 0.6.3 takes.

## Decisions

- **Failover with All Computers.** The overview never fails over: a card stays bound to its computer and an offline
  computer keeps its card with its last numbers, greyed, an outline in the phase colour and "Offline · last update
  hh:mm:ss (n s ago)". The phase 1 failover (MC-3) is unchanged for a window that shows one computer, wherever it was
  opened from. D-1 and D-2 stay open for that window.
- **Cable while All Computers is shown.** A computer whose USB cable comes up does not take over the window; its card
  shows the route ("USB cable"). With one computer shown the phase 1 rule (D-2) is unchanged.
- **What "offline" means for an action.** Nothing is sent while the computer's phase is Offline, Not authorized or
  still Connecting (no answer since the app started); a Stale computer still answers requests, so it gets the action
  once and its outcome is shown. A send that gets no answer is reported for that computer and not retried.
- **No favorites by default.** A computer's shortcuts are never offered as overview actions until the user picks
  them (up to six), so a new computer's card cannot run anything by accident.
- **Every action is confirmed** with the computer's name in the question and on the button.
- **Language.** The overview follows a computer's `display.language` only when every shown computer selects the same
  one; otherwise the system's. With two iPad windows the same rule spans the windows.
- **Settings stay on the phone, per computer** (`HostLocalStore`), and go when the computer is forgotten.

## Build and test

From the repository root on Linux, against `gora-macmini` over SSH (`AGENTS.md` › Proof), staging on `/Volumes/Work`:

```sh
Tools/mac-remote.sh sync && Tools/mac-remote.sh kit-test && Tools/mac-remote.sh sim-test
Tools/mac-remote.sh app-test && Tools/mac-remote.sh build
python3 Tools/l10n/l10n.py check
```

| Check (branch `t3/p2-all-computers`, 2026-12-11, staged on `/Volumes/Work`) | Result |
| --- | --- |
| `Tools/mac-remote.sh kit-test` (macOS) | 687 run, 4 skipped (stock-agent tests without a link), 0 failures (phase 1: 663) |
| `Tools/mac-remote.sh sim-test`, iPhone 17 / iOS 27.2 | 680 passed, 4 skipped; after review round 1: 681 passed, 4 skipped, 1 failed (`PhoneTests.testKeysGoOutInOrderWithModifiersReleased`, a phase 1 dictation timing test this change does not touch), which then passed 3 runs of 3 on its own |
| `Tools/mac-remote.sh app-test` | 11 passed (before and after review round 1) |
| `Tools/mac-remote.sh build` | green |
| `OverviewTests` (`SimultaneousHostsTests`, `TargetedActionTests`, `OverviewSummaryTests`) 10 runs in a row | 15 tests, 0 failures each run |
| `python3 Tools/l10n/l10n.py check` | 1428 texts, 0 problems (53 new texts in all 24 languages) |

New tests (`Packages/DeskPanelKit/Tests/DeskPanelKitTests/OverviewTests.swift`): `OverviewSummaryTests` (metrics,
sessions, stale/offline, a connection's overview is its own and ages while the other stays current),
`OverviewSettingsTests` (no default favorites, six at most, metric order, forgiving decode, per-host storage gone with
a forgotten host, card order and moves, common language), `TargetedActionTests` (runs once on its own host and says
where, never another host's action, nothing to an offline/connecting/refusing host, stale still runs, no answer
reported and not retried, refusal named, a second tap while out sends nothing, feedback fades) and
`SimultaneousHostsTests` (two live streams with their own key and addresses, the 30 s work refresh beside each stream,
a cable on one host only, one stream broken while the other stays live; one host offline while the other updates and
takes its actions, no POST ever reaching the other host, a lost answer sent once to one address, recovery; the
overview never fails over while a single-computer window still does).

## Agent versions tested

| Version | How | What ran |
| --- | --- | --- |
| **0.10.19** | Linux x64 release zip, checksum verified, isolated `HOME`/`XDG_*`, auto-update off, rules empty, three harmless marker shortcuts | Paired on both simulators beside a fake agent; favorites ran on it (`shortcut: Write marker`, `shortcut: Scene A` in its log, marker files written) and nowhere else; stopped with `SIGSTOP` (offline, actions refused and never delivered) and resumed with `SIGCONT` |
| Fake agent (0.10.19 shapes) | `Tools/fake-agent`, `--os macos`, AI sessions fixture | The second computer on both simulators; its action log shows only its own actions; dropped with `SIGUSR2` and recovered |
| 0.10.13 – 0.10.18 | Not run in phase 2 | The overview adds no request: the phase 1 results for those versions stand |

No stock Windows or macOS agent was run (phase 1 V-1, V-2).

## Device evidence

[proof/p2/README.md](proof/p2/README.md): iPhone 17 / iOS 27.2 and iPad mini (A17 Pro) / iOS 27.0, both orientations,
both computers together; one action per computer with the agents' logs; one computer offline on each simulator
(the fake one on the iPhone, the stock one on the iPad) while the other kept updating and taking its actions; recovery;
the per-computer detail and the way back. On the iPad, **Open in New Window** opened a second window on Mac Studio while the first stayed on All Computers (a new scene in the log); it needed a simulator restart because SpringBoard still treated the app as single-window from earlier builds.

## Pending

**Real-host validation of phase 2**

| # | Item | Needs |
| --- | --- | --- |
| P2-V1 | **The owner's real Mac plus Linux pair on the physical iPad**: both cards live for a working day, a stale and an offline period on each, the favorite of each computer reaching only that computer (pick harmless shortcuts first), the cable route on one while the other is on Wi-Fi | the owner's iPad (already running a personal-team build), the owner's computers; the Mac's agent is the Gorapower fork (0.11.0), so the stock-agent claim for that pair rests on the Linux machine running a stock release |
| P2-V2 | **A second window on a physical iPad** (iPadOS windowing, Stage Manager), each window showing another computer, keep-awake and brightness owned by the window in front | the owner's iPad |
| P2-V3 | VoiceOver pass over the overview (cards read as computer, status, metrics; the confirmation names the computer) | a device or the Simulator with VoiceOver |
| P2-V4 | The 362 low-confidence translations of phase 1 (O-2) gained 53 more texts in 23 languages here, written by the same process; a native speaker's review | translators |

**Known follow-ups (not fixed here)**

- **`AgentImageCache` never retries a failed picture**: `AgentImageCache` (`App/Sources/Widgets/Streaming/ServiceCommon.swift`) never retries a picture that failed to load
  once (an avatar, cover or logo stays as initials until the app restarts). Fix: keep the failure time and retry after
  a minute, with a test through a fake host.
- The automatic address search (opt-in) takes turns only between the two hosts it searched last
  (`HostRegistry.searchAutomaticallyIfNeeded` skips just the last one): with three or more computers unreachable at
  once while All Computers is shown, the third is not searched until one of the others answers. Fix: rotate through
  the list after the last searched host.
- An iPad that ran a single-window build may keep treating the app as single-window until SpringBoard restarts (seen
  on the simulator: "declined to create a scene" until the simulator was restarted); check after an update on the
  physical iPad (P2-V2).
- With two iPad windows both showing pages, the hardware (keep-awake, brightness, torch, orientation) is driven by the
  panel that appeared last (`ScreenHardware.claim`), and the status bar setting is app-wide.

**Phase 1 items, still open (unchanged, not worked on here)** — see [phase-1-handoff.md](phase-1-handoff.md#open):
V-1 stock Windows agent, V-2 stock macOS agent, V-3 live services, V-4 trackpad on a real pointer, V-5 Tailscale
transport, V-6 physical devices, O-1 multicast entitlement, O-2 translation review, D-1 failover health (cached
health vs probes), D-2 cable wins only when nothing is chosen, D-3 approval send reservation durability, D-4 smaller
notes from slice proof.
