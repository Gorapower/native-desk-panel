# Proof record — phase 1 gate (2026-12-08)

Source: `main` at `2afbac8` (PRs 1–20) plus the gate fixes on branch `t3/phase-1-parity-gate`. Build host: Mac mini
over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode. Simulators driven only through the T3
Device tools; both had their Keychain reset and the app reinstalled first, so pairing started from an empty list.

## Tests

| Check | Result |
| --- | --- |
| `Tools/mac-remote.sh kit-test` (macOS) on `main` | 649 run, 4 skipped (stock tests without a link), 0 failures |
| `Tools/mac-remote.sh sim-test`, iPhone 17 / iOS 27.2, on `main` | 644 passed, 4 skipped |
| `Tools/mac-remote.sh app-test`, iPhone 17 / iOS 27.2, on `main` | 11 passed |
| `Tools/mac-remote.sh build` on `main` | built |
| Same four after the gate fixes (before the rebase) | kit 652 run, 4 skipped, 0 failures; sim 647 passed, 4 skipped; app 11 passed; build green (after review round 1; the tightened 0.10.13 websites check passed again against the stock agent) |

| Same four rebased on `e272c1c` (2026-12-11) | kit 659 run, 4 skipped, 0 failures; sim 654 passed, 4 skipped; app 11 passed; build green |

## Stock agents (Linux x64 release zips, checksums verified, isolated `HOME`/`XDG_*`, auto-update off)

Each agent ran on Linux with only harmless test shortcuts (each touches a marker file in a scratch folder, as in
`docs/proof/s6/README.md`), no rules, power off; the tests ran on the Mac over the LAN, one fresh pairing link each.
Machine names are replaced by `<linux host>`.

| Test | v0.10.19 (ports 18765/18766) | v0.10.13 (ports 18785/18786, `NDP_STOCK_AGENT_VERSION=0.10.13`) |
| --- | --- | --- |
| `StockAgentIntegrationTests` (+ `NDP_STOCK_EVENT_TITLE`) | Passed: `STOCK-AGENT host=<linux host> os=linux`, `STOCK-AGENT-STREAM status=open … events=["notify"] samples=2`, `STOCK-AGENT-USB route=cable stream=open relays=2`, `STOCK-AGENT-USB-FALLBACK route=wifi stream=open phase=online` | Passed, same four lines |
| `StockDeckIntegrationTests` | Passed: `STOCK-DECK platform=linux shortcuts=7 toggles=["lamp": true] cycles=["scenes": "scene-a"]`; marker folder `7 lamp-on ran-held ran-marker scene-a` | Passed (equalizer absent, as expected before 0.10.14), same marker files |
| `StockPhoneIntegrationTests` | Passed: battery report taken, `claim-macs=1 wake-macs=1`, dictation refused (`typing is off…`) | Passed, same |
| `StockIntegrationsTests` (+ webhook push loop) | Passed: `docker.available=true mqtt=off … push=passed` | Passed after the test learned that `/api/websites` arrived in 0.10.14 (the old agent answers 403) |

First runs on 0.10.13 failed twice before the tests were made version-aware: the deck test asserted the 0.10.14
equalizer, and the S9 test read `/api/websites`. Neither widget exists in a 0.10.13 agent's catalog, so its desktop
cannot place them; no client change was needed. A second deck run against the same agent fails on purpose-built
state (the toggle and cycle keys keep their state), so the deck test was run from that state's start on both agents.

## End-to-end pass on both simulators

Fake agent `Gate PC` on Linux (`--config synthetic/config/gate.json --deck linux`): the stock System page, the deck's
Keys page and a Computers page.

| Step | iPhone 17 / iOS 27.2 | iPad mini (A17 Pro) / iOS 27.0 |
| --- | --- | --- |
| Pair from the link, check code `13E6 AE1A` matches the agent | ![](iphone-1-confirm-check-code.png) | ![](ipad-1-confirm-check-code.png) |
| Dashboard page with real widgets (CPU, RAM, chart, memory and disks, GPU, top processes, command, batteries, on air) | ![](iphone-2-dashboard-landscape.png) | ![](ipad-2-dashboard-landscape.png) |
| Harmless control: one `POST /api/run/lamp` (iPhone) and one `POST /api/run/scenes` (iPad) in the agent's action log, nothing run on a machine | ![](iphone-3-control-lamp-on.png) | ![](ipad-3-control-scenes.png) |
| Approval prompt: a Claude Code permission (Allow → `allow accepted`) and an OpenCode question (SQLite → `answer='sqlite' accepted`), each sent once | ![](iphone-4-approval.png) ![](iphone-5-approval-answered.png) | ![](ipad-4-approval-question.png) |
| Stale (`kill -USR1`, sampler frozen) | ![](iphone-6-stale.png) | ![](ipad-5-stale.png) |
| Offline (`kill -USR2`): shown after 10 s, with **Wake Gate PC** | ![](iphone-7-offline.png) | ![](ipad-6-offline.png) |
| Back online after `kill -USR2` again (8 s iPhone, 4 s iPad) | ![](iphone-8-recovered.png) | ![](ipad-7-portrait-recovered.png) |

Fake agent log of the controls and answers:

```
11:23:25 ACTION Gate PC: POST /api/run/lamp -> 200
11:23:45 APPROVAL c42093f9ed8b: allow accepted
11:26:10 ACTION Gate PC: POST /api/run/scenes -> 200
11:26:30 APPROVAL 8dee3e131908: answer='sqlite' accepted
```

The iPhone stayed in landscape when asked for portrait: the gate config sets `display.orientation: landscape`
(DS-17 held).

## Gate fixes, each seen on the simulators

**Computers widget (`pcswitch`, MC-2).** It had no registry entry and drew a placeholder card. With one computer it
offers **Pair Another Computer** (which paired `Second PC`); with two it lists both, the shown one highlighted, and a
tap shows the other computer in this window (no request to any computer).

| iPhone: one computer | iPhone: two | iPhone: after tapping Gate PC | iPad: one | iPad: two |
| --- | --- | --- | --- | --- |
| ![](iphone-10-computers-widget-one.png) | ![](iphone-11-computers-widget-two.png) | ![](iphone-12-computers-widget-switched.png) | ![](ipad-8-computers-widget-one.png) | ![](ipad-9-computers-widget-two.png) |

At the stock minimum size (2 × 1) the widget is a single menu button (review round 1); here with four paired computers
(the departed Gate PC had just failed over to Second PC, MC-3), full lists at 6 × 3 and 4 × 2 and the menu at 2 × 1,
then Clock PC chosen from that menu:

| Three sizes | The 2 × 1 menu | After choosing Clock PC |
| --- | --- | --- |
| ![](iphone-16-computers-widget-sizes.png) | ![](iphone-17-computers-compact-menu.png) | ![](iphone-18-computers-compact-switched.png) |

**Camera and trackpad stop under the night screen (S9 and S7 follow-ups).** Fake agent `Cover PC` with a camera and a
trackpad (control on) on one page and the `bedtime` night rule, iPhone 17:

| Moment | Camera `GET /api/camera` | Trackpad socket |
| --- | --- | --- |
| Page shown | polling (about 5 a second) | open |
| `rule/on?id=bedtime` (night screen up) | 0 in 10 s | `closed by the phone (1000)` |
| `rule/off?id=bedtime` | 23 in 5 s | a new socket open |

![](iphone-13-camera-trackpad-uncovered.png) ![](iphone-14-night-covers-camera-trackpad.png)

The night screen above was entered by the `bedtime` rule, not AOD, so it has no weather line (upstream shows it only
in AOD with a place set). The AOD weather line (follow-up F-1) is shown in [../f1/README.md](../f1/README.md).

**Clock weather line (stock default `weather: true`).** The phone's own Open-Meteo read for the computer's place:
"3° Overcast · Tallinn" under the date. After review round 1 the clock also stops its weather read under the night
screen (the same `panelCovered` switch as the camera; that request was not separately observed).

| iPhone portrait | iPad landscape |
| --- | --- |
| ![](iphone-15-clock-weather-line.png) | ![](ipad-10-clock-weather-line.png) |

Not re-run on the iPad: the camera and trackpad night-screen pause (same view code as the iPhone run).
