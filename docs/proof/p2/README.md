# Proof record: phase 2, All Computers (2026-12-11)

Two computers live at the same time, each with its own data, connection and actions. Build host: Mac mini over SSH
(Xcode 27.2, XcodeGen from Homebrew, staging on `/Volumes/Work`); Linux worker without Xcode. Simulators driven only
through the T3 Device tools. Both simulators had their Keychain reset and the app reinstalled first.

## The two computers

| Card name | What it is | Where | Data |
| --- | --- | --- | --- |
| **Stock Linux** | Stock PhoneBox agent **v0.10.19**, `PhoneBoxAgent-0.10.19-linux-x64.zip` from the release, checked against `SHA256SUMS-0.10.19.txt`, isolated `HOME`/`XDG_*`, `--port 18765`, LAN port 18766, auto-update off, rules empty, shortcuts replaced by three harmless ones (`marker`, `lamp`, `scene-a`) that only `touch` files in a scratch folder | Linux worker, `192.168.50.156:18766` | the machine's real readings (Linux, no GPU load) |
| **Mac Studio** | `Tools/fake-agent/fake_agent.py --name "Mac Studio" --os macos --port 28776 --control-port 28777 --config synthetic/config/gate.json --deck macos --resource work=synthetic/ai/work-sessions.json --reusable-code` | Linux worker, `192.168.50.156:28776` | simulated macOS readings, six AI sessions (one waiting for input, two running, one failed) |

The stock agent's pairing link was paired under the name "Stock Linux" (the link's `pc=` field edited before
pasting), so the machine's host name does not appear on the overview. The stock agent's own pages (which show it)
were not screenshotted.

Each start made a fresh check code; both simulators showed the agent's code before **Pair** (`1FC7 18BB` for the
stock agent, `52BF EA1A` for the fake one).

## 1. Both computers together, updating independently

| | iPhone 17 / iOS 27.2 | iPad mini (A17 Pro) / iOS 27.0 |
| --- | --- | --- |
| Computers list with **All Computers** (2 of 2 online · 1 waiting) | ![](iphone-00-list.png) | ![](ipad-01-landscape-sidebar.png) |
| Overview, portrait: iPhone one card at a time under the compact rows; iPad side by side (sidebar hidden) | ![](iphone-01-overview-portrait.png) | ![](ipad-05-portrait-recovered.png) |
| Overview, landscape: iPhone rows beside the card; iPad side by side | ![](iphone-08-landscape-mac-offline.png) | ![](ipad-06-landscape-full.png) |
| Mac Studio's card: a session waiting for input, two running, one failed (from `/api/work`) | ![](iphone-04-done-on-mac.png) | ![](ipad-01-landscape-sidebar.png) |

Each card's "updated" time and CPU line move on their own (Stock Linux at ~90–100 % CPU from the build box, Mac
Studio's simulated sine). Portrait iPad with the sidebar open stacks the cards (one column fits):
![](ipad-04-portrait-sidebar-stock-offline.png)

## 2. One safe action per computer, each arriving only at its own

Favorites are chosen per computer (sheet: ![](iphone-02-favorites-sheet.png)); a tap asks "Run “Lamp” on Mac
Studio?" and names the computer again on the button (![](iphone-03-confirm-mac.png)).

| Run | Screen | Mac Studio's received POSTs (`curl :28777/actions`) | Stock agent (log, scratch folder) |
| --- | --- | --- | --- |
| iPhone: Lamp on **Mac Studio** (11:20:27) | ![](iphone-04-done-on-mac.png) "Done on Mac Studio" | `POST /api/run/lamp 200` | nothing: no `shortcut:` line, folder empty |
| iPhone: Write marker on **Stock Linux** (11:20:37) | ![](iphone-05-done-on-stock.png) "Done on Stock Linux" | unchanged (only its periodic battery report) | `11:20:37 info: Program[0] shortcut: Write marker`, `ran-marker` created 11:20:37 |
| iPad: Scene A on **Stock Linux**, then Lamp on **Mac Studio** (11:26:21–27) | ![](ipad-02-both-actions-done.png) | `POST /api/run/lamp 200` only | `11:26:21 shortcut: Scene A`, `scene-a` created |

## 3. One computer offline: the other keeps going, the offline one gets nothing, then recovers

| Step | iPhone (Mac Studio dropped: `kill -USR2`) | iPad (stock agent stopped: `kill -STOP`) |
| --- | --- | --- |
| Offline shown with the last update time, card outlined | 11:20:51 drop → "Offline · last update 11:20:51 AM (35 s ago)" ![](iphone-06-mac-offline-action-refused.png) | 11:26:36 stop → offline at 11:26:57, "Offline · last update 11:26:36 AM (33 s ago)" ![](ipad-03-stock-offline.png) |
| Action aimed at the offline computer | "Mac Studio is not answering. Nothing was sent." Mac Studio's log empty; stock agent's log and folder unchanged | "Stock Linux is not answering. Nothing was sent." After `kill -CONT` the scratch folder was still empty: the refused action never reached it, late or otherwise; Mac Studio's log shows only its own Lamp |
| The other computer keeps updating and takes its own actions | Stock Linux "Live · updated 11:21:40", Write marker → `11:21:39 shortcut: Write marker` ![](iphone-07-stock-runs-while-mac-offline.png) | Mac Studio "Live · updated 11:27:08", Lamp → `POST /api/run/lamp 200` |
| Recovery | `kill -USR2` again at 11:21:57 → Live at 11:22:00; Lamp → `POST /api/run/lamp 200` ![](iphone-09-mac-recovered-action.png) | `kill -CONT` at 11:27:33 → Online at 11:27:35; Scene A → `11:27:42 shortcut: Scene A` ![](ipad-05-portrait-recovered.png) |

## 4. Per-computer detail

**Open Mac Studio** (or the card menu's **Open Pages**) shows that computer's own pages, controls and title menu; the
title menu now starts with **All Computers** to go back.

| Detail | Title menu |
| --- | --- |
| ![](ipad-07-detail-mac.png) | ![](ipad-08-title-menu-all-computers.png) |

Card menu (Open Pages, Open in New Window, Customize…, Move Earlier/Later, Hide): ![](ipad-09-card-menu.png)

## 5. A second window with another computer (iPad)

**Open in New Window** on Mac Studio's card opened a second window showing Mac Studio's pages, with its own sidebar
selection, while the first window (All Computers) stayed open. The simulator's log:

```
11:38:49.802 SpringBoard  SBMainWorkspaceTransitionRequest; eventLabel: SceneCreationRequest
11:38:49.883 NativeDeskPanel  new UIWindowScene persistentIdentifier: F6906AC2-C5A3-4741-97FE-7F858522DB84
             (the first window's scene, C1DA974B-0CC6-4454-8986-6E253282645C, stays connected)
```

![](ipad-10-second-window-mac.png)

The first attempt (11:29) was refused by SpringBoard ("declined to create a scene"), which answered by re-activating
the existing window. Its log showed it still treated the app as single-window: every earlier build on this simulator
had `UIApplicationSupportsMultipleScenes` off, and SpringBoard had been running since before the change. After the
simulator was restarted (Device tools: close with shutdown, open) the same tap opened the window, with no code
change. Showing both windows side by side needs the iPadOS window controls, which the test runner cannot reach; that
check is left to the physical iPad (P2-V2 in the handoff).

## 6. Three computers

A third fake agent ("Studio PC", `--os windows`, port 28786) paired on the iPhone: three rows, nothing truncated, one
card below. ![](iphone-10-three-computers.png) On iPad the grid adds a column per computer up to what fits (three in
landscape at 1133 pt), then wraps.

## Tests

| Check (branch `t3/p2-all-computers`, 2026-12-11, staged on `/Volumes/Work`) | Result |
| --- | --- |
| `Tools/mac-remote.sh kit-test` (macOS) | 687 run, 4 skipped (stock-agent tests without a link), 0 failures (phase 1: 663) |
| `Tools/mac-remote.sh sim-test`, iPhone 17 / iOS 27.2 | 680 passed, 4 skipped; after review round 1: 681 passed, 4 skipped, 1 failed (`PhoneTests.testKeysGoOutInOrderWithModifiersReleased`, a phase 1 dictation timing test this change does not touch), which then passed 3 runs of 3 on its own |
| `Tools/mac-remote.sh app-test` | 11 passed (before and after review round 1) |
| `Tools/mac-remote.sh build` | green |
| `OverviewTests` (`SimultaneousHostsTests`, `TargetedActionTests`, `OverviewSummaryTests`) 10 runs in a row | 15 tests, 0 failures each run |
| `python3 Tools/l10n/l10n.py check` | 1428 texts, 0 problems (53 new texts in all 24 languages) |
