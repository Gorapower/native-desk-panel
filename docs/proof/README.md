Phase 1 gate (2026-12-08): see [gate/README.md](gate/README.md) and [../phase-1-handoff.md](../phase-1-handoff.md) (full test run on `main` and after the gate fixes, stock agents 0.10.19 and 0.10.13, an end-to-end pass on both simulators, the Computers widget, the clock weather line, camera and trackpad paused under the night screen).

F-1 to F-3 (2026-12-11): see [f1/README.md](f1/README.md): the AOD weather line, own-game tiles in Game library and the trackpad's haptics following `display.vibrate` and the night screen.

S7 trackpad: see [s7/README.md](s7/README.md) (stock agent 0.10.19 refused the WebSocket upgrade and the POST with 403 while the trackpad's control was off; frames from a drag and a tap on both simulators recorded by the fake agent over the WebSocket, the POST fallback and the 403 state; a real pointer is pending real-host validation).

S18 localization: see [s18/README.md](s18/README.md) (24 languages from one string catalog, key and placeholder test, pseudo-language and Arabic RTL screenshots on both simulators, a computer's own `display.language`).
S11 web data and Custom HTML: see [s11/README.md](s11/README.md) (recorded service answers, stock agent 0.10.19 feeds, stocks and forum answers, bridge allow-list and host tests, all 13 widgets on both simulators).

S16 phone extras: see [s16/README.md](s16/README.md) (stock agent 0.10.19 took the battery report into its charge guard, `/api/wake/macs`, a refused dictation; fake-agent dictation and keys from both simulators; wake packets received from the Simulator; microphone, haptics and device Wake-on-LAN pending).
S9 agent-fed integrations: see [s9/README.md](s9/README.md) (stock agent 0.10.19 off states, refusals and a webhook push, fake-agent action logs, all 21 widgets; live services pending).
S10 Discord, OBS, Spotify and Plex: see [s10/README.md](s10/README.md) (stock agent 0.10.19 off-state and refusal answers, fake-agent action logs, two-computer check, all 18 widgets; live services pending).

# Proof record — S3 widget host and system widgets (2026-12-08)

# Proof record — S13 Display behavior (2026-12-08)

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode. Rebased on S3 and S6.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): display settings from the stock config and the display fixture (bounds, odd values, night rules, paths); night schedule (wrap past midnight, phone clock); power standby (`data`: 12 s silence then the grace, a hiccup shorter than the grace, before the first answer; `power`; a new setting starts over held); night mode (schedule, tap wakes 30 s, a finger on the panel, `night` rule, unreachable delay, `notify` with and without `wake`, AOD exit and the 60 s alert); torch (flash or white screen, minutes, ends with the night screen) and brightness targets; pixel-shift steps and idle dim; themes, accent rule, appearance presets and inheritance (glass drops an inherited border and shadow, `default` resets), bounds, fills, e-ink and `noShadows`; page pictures and photo frame timing and retries | Stock 0.10.19 config recorded for this slice (`Fixtures/stock-0.10.19/display/`) + `synthetic/display/*.json` | 355 run, 353 passed, 2 skipped (the stock tests without a link) |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17e / iOS 27.2 | Same | 353 passed, 2 skipped |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17e / iOS 27.2 | none | 11 passed |
| `curl` against the stock agent | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated config with `display.standby = "data"`, terminal theme, pixel shift, `idleDimMin` 3, night torch `flash`; ports 28975/28976 | Over Wi-Fi `/api/config` says `standby: "off"` (the agent sends the saved mode only to its adb USB phone); `wallpaperRev` arrives as a string (`"-2172275600048297825"`) after an upload and `GET /api/wallpaper?v=` answers the PNG (404 without one); `GET /api/photos` = `{"ids":[],"error":null,"scanning":false}`; pages carry `appearance`, `photoBg`, `pictureRev` |
| Simulator runs below, through the T3 Device tools | Fake agent on Linux over the LAN (`--config synthetic/display/display-behavior.json`, or a copy with the schedule off; generated wallpaper, page picture and photos) | Midnight theme with the `home` page's own picture (crop 30 %, zoom 150 %), the glass `system` page over the blurred wallpaper with a flat 40 %-fill widget in its own text color, the `music` page's photo frame picture; terminal and neumorphism themes; status bar hidden; pixel shift moves the panel; night screen by the 22:00–06:30 schedule (the Simulator clock was 02:2x), by AOD from the overview (kept per host across a relaunch) and by the `bedtime` rule; a tap shows AOD's way out; `notify?wake=1` lifts the night screen and shows the toast, AOD returns 30 s later; flashlight falls back to the white screen (no flash on the Simulator); idle dim after 1 min, first touch only brightens; standby: `kill -USR2` → after 12 s + 10 s grace **Screen: Computer not answering: follows Auto-Lock**, back to **Kept on** when the agent answers |

Found on the way: right after pairing, the panel's `.task` (events and display clock) could be cancelled at once and
never restarted, so a freshly paired computer had no idle return, event queue or display behavior until the panel was
reopened. The panel now runs its clock as a task tied to `onAppear`/`onDisappear` (reproduced by forgetting and pairing
again; the scheduled night screen then came up on its own).

Review (3 rounds, gpt-6.2-sol) added: the theme handed explicitly to each hosted page, the wallpaper kept under a
page's own picture or photos while they load or fail, backdrop retries on the clock, no slide on programmatic page
changes with e-ink, Single App Mode released when `pin` turns off or the panel leaves (also when the request was still
out), overflow-safe decoding. Left open: pinning turned back on while a disable request is still out can stay
unpinned until the next activation (needs `pin` flipped twice within one Guided Access round-trip).

Not exercised on the Simulator (physical-device follow-ups, not claimed): real screen brightness and its restore, the
camera flash (and that it shows no camera prompt), proximity wake, Auto-Lock actually sleeping the screen after the
standby release, Guided Access and Single App Mode on a supervised device, `power` standby from a real charger.

| iPhone 17e portrait: Midnight, page picture | Night (schedule) after pairing | White-screen flashlight | Dimmed |
| --- | --- | --- | --- |
| ![](s13-iphone-portrait-themed-page-picture.png) | ![](s13-iphone-portrait-night-after-pairing.png) | ![](s13-iphone-portrait-torch-screen.png) | ![](s13-iphone-portrait-dimmed.png) |

| `notify` with `wake` over AOD | Standby released | Neumorphism |
| --- | --- | --- |
| ![](s13-iphone-portrait-notify-woke-aod.png) | ![](s13-iphone-portrait-standby-released.png) | ![](s13-iphone-portrait-neumorphism-theme.png) |

| iPhone 17e landscape: glass page over wallpaper | Photo frame page | Terminal theme |
| --- | --- | --- |
| ![](s13-iphone-landscape-glass-wallpaper.png) | ![](s13-iphone-landscape-photo-frame-page.png) | ![](s13-iphone-landscape-terminal-theme.png) |

| iPhone 17e landscape: AOD night screen | Dimmed |
| --- | --- |
| ![](s13-iphone-landscape-aod-night.png) | ![](s13-iphone-landscape-dimmed.png) |

| iPad mini landscape: Midnight, page picture, S3 stat widgets in the theme | AOD night screen | Dimmed |
| --- | --- | --- |
| ![](s13-ipad-landscape-themed-page.png) | ![](s13-ipad-landscape-aod-night.png) | ![](s13-ipad-landscape-dimmed.png) |

| iPad mini portrait: themed page | AOD night screen | Dimmed (navigation bar hidden too) |
| --- | --- | --- |
| ![](s13-ipad-portrait-themed-page.png) | ![](s13-ipad-portrait-aod-night.png) | ![](s13-ipad-portrait-dimmed.png) |

# Earlier: proof record — S3 widget host and system widgets (2026-12-08)

Simulators: iPhone 18 Pro / iOS 27.2 (`6A5E442A-…`, the iPhone this slice's task named in place of AGENTS.md's
iPhone 17) and iPad mini (A17 Pro) / iOS 27.0. Every S3 widget is on both in both orientations; the App console's
Windows state (keys and dial) is on the iPad, its stock Linux state ("needs a Windows computer") on both.

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode. Nothing was ended or
opened on a real desktop: the one real `POST /api/procs/kill` went to an isolated stock agent and ended a throwaway
copy of `sleep` (`ndp-throwaway-sleep`) started for it.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): Windows, Linux (stock), macOS, Windows-without-sensors and old/empty `state` payloads decode; each metric's value, unit, detail line, scale, gauge level and "not reported" text; per-sample history keeps every chart series (ping included); GPU memory for cards and integrated GPUs; On air from privacy, OBS and pushed values; process list ranking, detail, kill answers and the kill policy mirrored from the layout; apps search and pinned order; batteries; command output and polling; App console states, paths and dial clicks; end/open/console POSTs sent once to this host, a lost answer not retried, refusals explained; reads may try a second address | Fixtures `stock-0.10.19/system/` (recorded) and `synthetic/system/` (from the C# records) | 233 run, 232 passed, 1 skipped (stock test without a link); after rebasing on S6 and S12: 316 run, 314 passed, 2 skipped (stock tests without a link); `xcodebuild test -scheme DeskPanelKit` on iPhone 18 Pro after the rebase: 314 passed, 2 skipped |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 18 Pro / iOS 27.2 | none | 11 passed, including every S3 type registered and every S3 widget (18 configurations) rendered through `WidgetView` from each of the 5 state payloads |
| Stock agent, curl | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated `HOME`/`XDG_*`, ports 18775/18776, a config with a page of every S3 widget | `/api/state` (`ping`, `update.latest = 0.10.20`, `privacy: null`), `/api/procs?top=200`, `/api/procs/detail`, `/api/apps` (supported, canOpen), `/api/batteries` (none), `/api/console` (`supported:false`; 404 for a widget not on this phone), `/api/widget/system/cmd`; `POST /api/procs/kill?pid=` on the throwaway → 200 `{killed:1}`, again → 409 `process not found` |
| Stock agent, Simulator | Same agent, paired from the iPhone 18 Pro | The S3 page rendered the agent's live Linux readings (CPU temperature, AMD GPU from sysfs, swap, top processes, command output; On air "Off air" with no privacy reading), and the Connection screen showed **PhoneBox agent 0.10.20 is available** (ST-7). The machine name is covered in the screenshot |
| Fake agent, Simulator | `fake_agent.py --os windows --state-template synthetic/system/state-windows.json --config stock-0.10.19/config/system.json` on Linux over the LAN | Every page in portrait and landscape on both devices. Tapping a process opened its instances; **End** asked "End on Studio PC" and sent exactly one `POST /api/procs/kill?pid=2505262` (fake log), then showed "Ended PID 2505262". In All apps the first tap on Terminal sent nothing ("Tap again to open"), the second sent one `POST /api/apps/open?id=…`. With the Windows answers (`synthetic/system/console-windows.json`, config `synthetic/config/system-windows.json`) the App console showed the "Photo editor" keys and dial on the iPad: **Undo** sent one `POST /api/console/photo/k2?widget=procs%2Fconsole`, a quarter turn of the dial three `dial-right?times=1`, and All apps said the list is for macOS and Linux |

**Not claimed:** a stock Windows or macOS agent (their payloads are written from the agent's records), so the App
console's keys and dial are checked against the fake agent only (the stock Linux agent answers `supported:false`);
process and app icons (the fake agent serves none; the widgets show the initial).

## iPhone 18 Pro — iOS 27.2 (`6A5E442A-1F89-4E1D-AB75-0302A4259041`)

| System page, portrait | Processes, apps, console, portrait | Stock agent 0.10.19 (Linux) |
| --- | --- | --- |
| ![](s3-iphone-portrait-system.png) | ![](s3-iphone-portrait-processes.png) | ![](s3-iphone-portrait-stock-agent.png) |

![System page, landscape](s3-iphone-landscape-system.png)
![Stock System page (charts, memory, network), landscape](s3-iphone-landscape-stock-system.png)
![Processes, apps, console, landscape](s3-iphone-landscape-processes.png)
![Agent update notice from the stock agent](s3-iphone-update-notice-stock-agent.png)

## iPad mini (A17 Pro) — iOS 27.0 (`D6CA172C-20F8-42A3-8AE7-CC3150391194`)

| System page, portrait | Processes, apps, console, portrait |
| --- | --- |
| ![](s3-ipad-portrait-system.png) | ![](s3-ipad-portrait-processes.png) |

![System page, landscape with sidebar](s3-ipad-landscape-system.png)
![Processes, apps and the Windows App console, landscape with sidebar](s3-ipad-landscape-processes-windows-console.png)

S8 AI coding and approvals: see [s8/README.md](s8/README.md) (stock agent 0.10.19 approval answers, every card flow on both simulators).

S4 Time and personal widgets: see [s4/README.md](s4/README.md) (stock agent 0.10.19 Note and Checklist write answers, timers across relaunch, off-screen alarms, the 409 reload, all 20 widgets on both simulators).

S6 Shortcuts and Control Deck: see [s6/README.md](s6/README.md) (stock agent 0.10.19 deck check, two-computer action logs, all 51 widgets).

# Earlier: proof record — S12 Smart Stack, events and rules (2026-12-08)

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): event commands from the recorded stock events, targeted `goto` (this phone, another phone, none), routing per host and per-host inbox (30, kept in the host's local store, dropped when forgotten), subscriptions; `PageSwitcher`: countdown and its own/zero/night countdown, Stay and Go now, touch grace, minimum dwell, macro `now` step, permission prompt, priority then age, a rule replacing its request, holds and `back`, a rule that comes back before its `back`, user moved on, lower rule waits behind a held page and a higher one takes over, missed `back` from `state.rules`, `holdMaxMin`, rules pause drops rule requests, idle return through the queue, page pause, rotation (chosen pages, skip rather than wait, pacing); Smart Stack cards (array, text, JSON strings, defaults, 12 max, no nested stacks), interval rules, rotation, swipe, dots, pause; page buttons; rules list order and pause; feedback settings, chime window, vibration patterns, tones | Recorded stock 0.10.19 events (`Fixtures/stock-0.10.19/events/`) + `synthetic/config/smart-stack-events.json` | 249 run, 248 passed, 1 skipped (stock test without a link) |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17 / iOS 27.2 | Same | 248 passed, 1 skipped (one earlier run under heavy Mac load failed the existing timing test `HostStateTests.testStartPollsUntilStopped`; it passed on the re-run) |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17 / iOS 27.2 | none | 9 passed (widget registry contract with the S12 group) |
| Capture with `curl` | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated config with two push-triggered rules (a held `goto` and a `notify`); ports 28865/28866 | Two streams with device ids `phoneA1` and `phoneB2`: `POST /api/notify`, `/api/goto/{page}` (with `countdown`, with `device=`), `/api/goto/next`, `/prev`, `/api/refresh` (and `reload=true`), push values that start and end the rules (`goto` with `rule`/`hold`/`priority`/`countdown`, then `back`), `/api/rules/pause`; the targeted `goto` reached only `phoneA1`, in its stream and its `?ev=0` answer |
| Simulator runs below, through the T3 Device tools | Fake agent on Linux over the LAN (`--config synthetic/config/smart-stack-events.json`, control triggers `/notify`, `/goto`, `/goto/next`, `/rule/on`, `/rule/off`) | Stack turns every 6 s, vertical swipe up and down, pause button; rule activation shows in the rules widget; Pause/Resume sends `POST /api/rules/pause` and shows "Paused until"; page buttons move the panel; `goto` counts down after the 20 s touch grace and switches; a held rule's `back` returns to the page it came from; `goto/next` and `/prev` step at once; a `goto` for another device id is ignored; page hold from the overview makes a request wait ("page paused") until resumed; error and ok toasts |

Not exercised on the Simulator: the chime and vibration (the Simulator has no vibration motor; the chime plays through
`AVAudioPlayer` and is not captured in a screenshot) and a custom notification sound from `GET /api/sound/notify`.

| iPhone 17e portrait: Smart Stack (paused), rules, page buttons | Countdown | Toast | Page held, request waiting |
| --- | --- | --- | --- |
| ![](s12-iphone-portrait-stack.png) | ![](s12-iphone-portrait-countdown.png) | ![](s12-iphone-portrait-toast.png) | ![](s12-iphone-portrait-page-held.png) |

| iPhone 17e landscape: stack | Held rule counting down | Toast | The rule's `back` |
| --- | --- | --- | --- |
| ![](s12-iphone-landscape-stack.png) | ![](s12-iphone-landscape-countdown.png) | ![](s12-iphone-landscape-toast.png) | ![](s12-iphone-landscape-back.png) |

| iPad mini landscape: stack | Countdown | Toast |
| --- | --- | --- |
| ![](s12-ipad-landscape-stack.png) | ![](s12-ipad-landscape-countdown.png) | ![](s12-ipad-landscape-toast.png) |

| iPad mini portrait: stack | Countdown | Toast |
| --- | --- | --- |
| ![](s12-ipad-portrait-stack.png) | ![](s12-ipad-portrait-countdown.png) | ![](s12-ipad-portrait-toast.png) |

# Earlier: proof record — S17 macOS phone bridge (2026-12-08)

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode. No macOS agent was
run (it would write the shared Mac's real clipboard): the bridge's Mac side is the fake agent (`--os macos`) and
fixtures written from `A/BridgeApi.cs` / `A/BridgeStream.cs`.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): SSE `id:` parsing; `config.bridge` decoding; the bridge stream fixture (`synthetic/bridge/stream.sse`) replayed through `HostConnection` onto a recording clipboard; reconnect with `Last-Event-ID`; nothing written while stopped and the missed copy replayed on return; phone switch off asks nothing; config off/unsupported asks nothing and a config change reopens; 401/403/404/501 states; revoked key (403 everywhere) shows Pair Again; per-host event ids; send maps 200/401/403/413/501/500, a timed-out POST is never resent (not even to the second address), refused texts are not sent; shared device id and per-host switch | Scripted transports; recorded stock 501 bodies | 203 run, 202 passed, 1 skipped (stock test without a link), after rebasing on S14 and S2 |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17 / iOS 27.2 | Same | 202 passed, 1 skipped |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17 / iOS 27.2 | none | 9 passed, including the move of host items into the App Group access group the Share extension reads |
| `curl` against the stock agent | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated config | `GET /api/bridge/stream` and `POST /api/bridge/clipboard` with the paired key: `501 {"error":"not supported on this system"}` (`Fixtures/stock-0.10.19/bridge/`); no or wrong key: 403; `config.bridge` = `{clipboard:false, notifications:false, copyCodes:false, supported:false}` |
| Simulator, below | Fake agent `--os macos` ("Studio Mac") on Linux over the LAN, pinned TLS | Copy on the "Mac" → on the device's clipboard ("Last copy: 29 characters"); **Paste** sent it back (`/bridge/last` returned the same text); switch off on the Mac → "Off on Computer" and Paste disabled; Linux host "Desk Lab" → "Not Available"; Safari → Share → **Native Desk Panel** listed every paired computer by name with its check (unreachable / no bridge / ready), **Send to Studio Mac** delivered `https://example.com/` and closed |

Found on the way: the stock agent answers a key it no longer accepts with 403 (not 401) on the Wi-Fi listener, so a
403 while the host's own polls are refused is shown as "Pair Again", not "Off on Computer"; and a computer without a
bridge now says "Not Available" even while this device's switch for it is off.

Review (3 rounds, gpt-6.2-sol) added: a host whose key is refused shows "Pair Again" from launch and leaves it when
the host goes offline; a send's 403 is classified by its body (`{"error":"off"}` = switch off, empty = key refused);
the Share extension tries typed and found addresses too and cannot send twice; forgetting a host clears its switch.

After rebasing onto S2 the host's main screen is the page panel: the bridge card is on the **Connection** sheet,
and the overview shows a **Phone Bridge** button for a computer that reports a bridge (DB-5). The first screenshots
below were taken before that rebase; the last row of each device was taken after it.

**Not claimed:** a stock macOS agent; background delivery (EX-7); the Control Center control (INV-7, settled in
`docs/parity-plan.md` as not built).

## iPhone 18 Pro — iOS 27.2 (`6A5E442A-1F89-4E1D-AB75-0302A4259041`)

| Paired, switch off | Copy from the Mac received | Paste sent it back | Clipboard switch off on the Mac |
| --- | --- | --- | --- |
| ![](s17-iphone-1-off.png) | ![](s17-iphone-2-received.png) | ![](s17-iphone-3-sent.png) | ![](s17-iphone-4-mac-off.png) |

| After S2: overview with Phone Bridge | Connection sheet: copy received, Paste sent |
| --- | --- |
| ![](s17-iphone-5-overview-bridge-button.png) | ![](s17-iphone-6-sheet-sent.png) |

## iPad mini (A17 Pro) — iOS 27.0 (`D6CA172C-20F8-42A3-8AE7-CC3150391194`), landscape with sidebar

| Copy from the Mac received | Paste sent it back |
| --- | --- |
| ![](s17-ipad-1-received.png) | ![](s17-ipad-2-sent.png) |

| Off on the Mac (403 / config) | Linux host: not available (501 / config) |
| --- | --- |
| ![](s17-ipad-3-mac-off.png) | ![](s17-ipad-4-not-supported.png) |

| Share extension from Safari: computers by name, Send to Studio Mac |
| --- |
| ![](s17-ipad-5-share-pick.png) |

| After S2: overview with Phone Bridge | Connection sheet: copy received, Paste sent |
| --- | --- |
| ![](s17-ipad-6-overview-bridge-button.png) | ![](s17-ipad-7-sheet-sent.png) |

# Earlier: proof record — S2 layout engine and navigation (2026-12-08)

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): grid size (12 × 6, tablet rows 12 × 10 / 12 × 8 / iPad mini 12 × 9, upright columns), landscape placement and clipping, rows a phone does not have, `landscapeHidden`, portrait auto-pack (reading order, first free place, wide widgets keep their area, rows grow past 12), a page's own upright layout (rounding, clamping, unusable places, unknown types), enabled and per-phone pages, home page, page references, display options, `PanelScene` paging with wrap, kept page across layouts, idle return, widget catalog and keys, rules pause sent once | Recorded stock 0.10.19 fixtures (`Fixtures/stock-0.10.19/config/`) + synthetic edge cases (`Fixtures/synthetic/config/`) | 185 run with S14 and S15 merged (44 of them new here), 184 passed, 1 skipped (stock test without a link) |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17 / iOS 27.2 | Same | 184 passed, 1 skipped |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17 / iOS 27.2 | none | 8 passed, among them the widget registry contract (4: one group per slice, a slice registers only its own types, no duplicates, no iOS-exception type) |
| Capture with `curl` | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated config with 31 template pages, a custom upright page with a `landscapeHidden` widget, a page using tablet rows, a disabled page, `idleSec` on two pages and one phone with its own pages and home page; ports 18865/18866 | Source of `Fixtures/stock-0.10.19/config/`: `GET /api/config` for an unknown device (all pages) and for the configured phone (3 pages, home `clock`), the same with tablet rows on, `POST /api/rules/pause?minutes=60` and `=0`, and `/api/state` while paused (`rulesPaused`) |
| Simulator screenshots below | Fake agent on Linux over the LAN, pinned TLS, serving the recorded stock config (`--config`, `/config/use`) | Every template on iPhone and iPad in both orientations by sideways swipes, each sweep wrapping back to page 1; overview; tablet rows; docked page bar; idle return |

## Every template, placeholder cards

Each sheet is one sweep: 31 templates, the custom upright page (32), the tablet-rows page (33) and the wrap back to
page 1. Upright pages pack automatically into 6 columns (12 on an iPad with tablet rows) except page 32, which uses
its own layout (the Note there is `landscapeHidden`, so it shows only upright). Page 31 (`desktop`) holds the Apps
(this device) widget (`phoneapps`), an iOS exception, shown as unavailable.

| iPhone 17 landscape | iPhone 17 portrait |
| --- | --- |
| ![](s2-iphone-templates-landscape.png) | ![](s2-iphone-templates-portrait.png) |

| iPad mini landscape | iPad mini portrait |
| --- | --- |
| ![](s2-ipad-templates-landscape.png) | ![](s2-ipad-templates-portrait.png) |

## Single screens

| iPhone: Home packed upright | iPhone: page with its own upright layout | iPhone: Dashboard, 12 × 6 |
| --- | --- | --- |
| ![](s2-iphone-home-portrait.png) | ![](s2-iphone-upright-portrait.png) | ![](s2-iphone-dashboard-landscape.png) |

| iPhone: tablet-rows page on a phone (rows 7–10 left off, cut to 6 rows) | iPad: Dashboard, full width | iPad: with the sidebar |
| --- | --- | --- |
| ![](s2-iphone-tall-landscape-phone-rows.png) | ![](s2-ipad-dashboard-landscape.png) | ![](s2-ipad-landscape-sidebar.png) |

Tablet rows on (iPad mini): Home and the tablet-rows page in landscape (more rows in the space the panel gets under
the navigation bar), then upright, packed into 12 columns, where the 2-row strip at row 9 appears.

![](s2-ipad-tablet-rows.png)

| iPad: overview (tablet rows) | iPhone: page bar docked left; upright page, then 19 s later the idle return to this phone's home page (`clock`); landscape |
| --- | --- |
| ![](s2-ipad-overview-tablet-rows.png) | ![](s2-iphone-page-bar-left-idle-return.png) |

| iPhone: overview with its buttons | iPhone: waiting for the first layout (navigation bar kept in landscape) |
| --- | --- |
| ![](s2-iphone-overview-landscape.png) | ![](s2-iphone-waiting-landscape.png) |

After rebasing onto S14 and S15, the computer picker (S14's title menu) opens over the panel. The navigation bar
now shows the computer's name (its title menu is the picker); the screenshots above, taken before the rebase, show
the page's name there instead. The page's name still flashes on each page change and is in the page bar.

![](s2-iphone-title-menu-on-panel.png)

Not exercised on the Simulator: the rules pause button against a live agent (unit-tested against the recorded stock
answers) and the `auto` page bar mode.

# Earlier: proof record — S14 multi-computer parity (2026-12-08)

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode. No agent protocol
change in this slice (no new endpoint or field), so the stock-agent check was not re-run; the address search probes
only a TLS handshake.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): upstream `Failover` tests (ported), `HostPicker` (30 s failover, first other that answers, return to the pick every 15 s, back-off when nobody answers, resume, forget, two windows independent, a 403 is a reply, a first attempt still pending is not silence), the picker against live `HostConnection`s (no request sent by the picker, A's requests only to A), per-host widget state isolation (same page/widget key on two hosts, re-pair keeps, forget drops, orphans pruned on load, UserDefaults backend), typed addresses tried first and kept on re-pair, network search storing the certificate-verified address, automatic search switch and back-off, Android's address rules | Scripted transports and probers | 119 run, 118 passed, 1 skipped (stock test without a link); after rebasing on S15: 141 run, 140 passed, 1 skipped |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17e / iOS 27.2 | Same | 118 passed, 1 skipped |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17e / iOS 27.2 | none | 4 passed (Keychain; INV-6: only `nativedeskpanel` registered, both link forms parse) |
| Simulator runs below, through the T3 Device tools | Two fake agents on Linux over the LAN: Desk PC (:28786) and Studio PC / Studio Mac (:28796, same certificate) | Picker, failover 32–33 s after `kill -USR2` (drop all requests), return to the pick 7–12 s after recovery, the real `NetworkPinProber` search found Desk PC at 192.168.50.156 by its certificate, forget from the list |

After rebasing on S15 (USB cable endpoints in `HostConnection`), the iPhone run was repeated: failover 34 s after the
drop, back to the pick 17 s after recovery.

## iPhone 17e — iOS 27.2 (`7F5A7F63-B20F-4AD6-85DA-8B6E7DEA30BC`)

| Picker (title menu) | Two computers | Desk PC dropped: Studio PC shown |
| --- | --- | --- |
| ![](s14-iphone-1-picker-menu.png) | ![](s14-iphone-2-two-computers.png) | ![](s14-iphone-3-failover-banner.png) |

| Back to the pick | Connection settings: typed addresses, search found the computer | Forget | After forget |
| --- | --- | --- | --- |
| ![](s14-iphone-4-returned-to-pick.png) | ![](s14-iphone-5-connection-settings-search.png) | ![](s14-iphone-6-forget-confirm.png) | ![](s14-iphone-7-after-forget.png) |

## iPad mini (A17 Pro) — iOS 27.0 (`D6CA172C-20F8-42A3-8AE7-CC3150391194`), landscape with sidebar

The shared iPad also held two pairings from other slices' proofs (Studio PC, Desk Lab); they were left in place. Desk
Lab comes first in pairing order and answered, so the failover showed it.

| Desk PC dropped: failover, notes in the sidebar | Back to the pick; picker with every computer | Both test computers forgotten |
| --- | --- | --- |
| ![](s14-ipad-1-failover-sidebar.png) | ![](s14-ipad-2-returned-picker.png) | ![](s14-ipad-3-after-forget.png) |

# Earlier: proof record — S15 USB cable relay (2026-12-07/08)

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode. No physical device:
the agent's usbmuxd side is played by a dialer on the Mac, which the Simulator reaches on the Mac's own loopback.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): handshake lines and HMAC (vector computed the way `IosUsbBridge.Auth` does), host matching by key, the relay end to end on loopback (a pipe joins the host whose key answered and carries a request, wrong answer and silent dialer closed, idle pipes that end take the cable down, stop closes pipes and listener), `HostConnection` route choice (cable first, Wi-Fi fallback in the same request, stream moves onto the cable and back, Retry keeps the pipes, per-host links in the registry) | Scripted transports and loopback test dialers on free ports (never 8765) | 109 run, 108 passed, 1 skipped (stock test without a link) |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 18 Pro / iOS 27.2 | Same (the relay tests run inside the Simulator) | 108 passed, 1 skipped (final head) |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 18 Pro / iOS 27.2 | none (Keychain) | 2 passed |
| `StockAgentIntegrationTests` with `NDP_STOCK_PAIR_LINK` (macOS → Linux over LAN), now with a cable leg: an in-test dialer joins relay pipes to the agent's Wi-Fi listener like `IosUsbBridge` | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated config, ports 18765/18766 | Passed: `STOCK-AGENT-USB route=cable stream=open relays=1 bytes=9844 samples=3`, then with the dialer stopped `STOCK-AGENT-USB-FALLBACK route=wifi stream=open phase=online` |
| Simulator screenshots below | Fake agent on Linux (`--token FIXTURE-TOKEN-usb-relay-proof`) + `Tools/usb-dialer/usb_dialer.py` on the Mac (12 pipes, attached ssh session) | Wi-Fi → plugged: "USB cable: Connected" with the live stream over the relay → unplugged: back to "Wi-Fi: …" at once, still online and streaming |

USB preferred over Wi-Fi, measured on the Mac with `lsof` on the Simulator app's process while the dialer ran:
12 pipes on `127.0.0.1:8765`, and after the one keep-alive Wi-Fi socket left over from before the cable closed, **no
socket to the agent's Wi-Fi address** at 23:53:43 and 23:54:13 while the dialer's relayed byte count kept growing
(`summary: … 3 open, 8690 bytes up, 70408 bytes down`). Stopping the dialer flipped the app to
"Wi-Fi: 192.168.50.156 · USB cable: Not connected" with the stream still live within a second.

"Cable wins" (MC-4): with the iPhone on the computer list and nothing selected, starting the dialer opened that
computer's page on its own (`navigation-bar "Studio PC"`, "USB cable: Connected").

Found on the way: a dialer left running after its ssh session ends gets `EHOSTUNREACH` ("No route to host") for LAN
connections (macOS Local Network privacy), so its pipes failed after `GO` and the app correctly fell back to Wi-Fi
per request. The dialer now runs in an attached ssh session (`AGENTS.md` › Proof › 2b).

**Pending (physical device):** a real cable with usbmuxd on macOS, Linux and Windows hosts. Not claimed here.

## iPhone 18 Pro — iOS 27.2 (`6A5E442A-1F89-4E1D-AB75-0302A4259041`)

The S15 task named this simulator for the iPhone proof (instead of the iPhone 17 listed in `AGENTS.md`).

| Wi-Fi only | Dialer started: over the USB cable | Dialer stopped: back on Wi-Fi |
| --- | --- | --- |
| ![](s15-iphone-1-wifi.png) | ![](s15-iphone-2-usb-cable.png) | ![](s15-iphone-3-unplugged-wifi.png) |

## iPad mini (A17 Pro) — iOS 27.0 (`D6CA172C-20F8-42A3-8AE7-CC3150391194`), landscape with sidebar

Two paired hosts: the dialer answers with Workshop PC's key, so only Workshop PC's link takes the pipes.

| Wi-Fi only | Over the USB cable | Back on Wi-Fi |
| --- | --- | --- |
| ![](s15-ipad-1-wifi.png) | ![](s15-ipad-2-usb-cable.png) | ![](s15-ipad-3-unplugged-wifi.png) |

| Offline host: no answer over Wi-Fi, no cable |
| --- |
| ![](s15-ipad-4-offline-two-hosts.png) |

# Earlier: proof record — S1 live data core (2026-12-07)

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): SSE parser, event sequencer (`evSeq` reset, failed and stale replays, overflow), `HostSession` replaying recorded stock streams, live `HostConnection` stream/poll loops, `cfgVersion` reload, two hosts side by side, device ids | Recorded stock 0.10.19 fixtures (`Fixtures/stock-0.10.19/sse`, `…/state`) + scripted SSE transport | 87 run, 86 passed, 1 skipped (stock test without a link) |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17 / iOS 27.2 | Same | 80 passed, 1 skipped |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17 / iOS 27.2 | none (Keychain) | 2 passed |
| `StockAgentIntegrationTests` with `NDP_STOCK_PAIR_LINK` and `NDP_STOCK_EVENT_TITLE` (macOS → Linux over LAN) | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated config, ports 18765/18766 | Passed: pairing, polling, then `/api/stream` open over the pinned session, config version equal to `cfgVersion`, push version equal to `pushVersion`, approvals and quotas loaded, a notification sent on the agent delivered live (`STOCK-AGENT-STREAM status=open … events=["notify"]`) |
| Capture with `curl` | Stock 0.10.19 | Source of `Fixtures/stock-0.10.19/sse` and `…/state`: a live stream with notify, push, targeted and untargeted `goto` (the one for another device is not sent), a `cfgVersion` change, an agent restart where the new stream reports `evSeq` 1 without the queued event, `?ev=5` returning nothing and `?ev=0` returning it |
| Simulator screenshots below | Fake agent (`Tools/fake-agent/fake_agent.py`) on Linux over the LAN, pinned TLS, SSE | Live stream, stream dropped → polling every second while staying online, stream back, restart replayed while a new stream was live |

The stock run found a real bug before it shipped: `URLSession.bytes(for:)` asks the task-level trust delegate, so the
stream failed with -1202 until `PinnedTrustDelegate` answered the task-level challenge with the same pin check.

## iPhone 17 — iOS 27.2 (`1C9B9226-2D39-4C8B-9703-1E8E1A3D5119`)

| Live stream, event delivered | Stream dropped: polling, still online | Agent restarted: `?ev=0` replay while streaming |
| --- | --- | --- |
| ![](s1-iphone-1-live-stream.png) | ![](s1-iphone-2-stream-dropped-polling.png) | ![](s1-iphone-3-restart-replayed.png) |

## iPad mini (A17 Pro) — iOS 27.0 (`D6CA172C-20F8-42A3-8AE7-CC3150391194`), landscape with sidebar

| Live stream | Stream dropped: polling | Stream back |
| --- | --- | --- |
| ![](s1-ipad-1-live-stream.png) | ![](s1-ipad-2-stream-dropped-polling.png) | ![](s1-ipad-3-stream-back.png) |

# Earlier: proof record — T2 app foundation (2026-12-07)

Build host: Mac mini over SSH, Xcode 27.2 (27B52), Swift 6.4.2, XcodeGen from Homebrew. Linux worker without Xcode.

## Which checks used fixtures and which used a stock agent

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS) — pairing links, claim validation, `/api/state` decoding, request headers, pairing client, retry/backoff, health phases, metrics history, `HostConnection`, `HostRegistry` | Recorded fixtures (`Fixtures/stock-0.10.19`, recorded from stock 0.10.19) + synthetic variants (`Fixtures/synthetic`) + scripted fake transports | 45 passed, 1 skipped (stock test without a link) |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17 / iOS 27.2 | Same fixtures | 45 passed, 1 skipped |
| `xcodebuild test -scheme NativeDeskPanel` (app-hosted Keychain store), iPhone 17 / iOS 27.2 | none (Keychain only) | 2 passed |
| `StockAgentIntegrationTests` with `NDP_STOCK_PAIR_LINK` (macOS → Linux over LAN) | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (SHA-256 `e95d8a3f…709ed9`, matches `SHA256SUMS-0.10.19.txt`), isolated config dir, ports 18765/18766, auto-update off | Passed: claim over pinned TLS, wrong pin refused before sending, two fresh samples from `/api/state`, wrong key answered 403 → `unauthorized` |
| Manual protocol capture with `curl` | Stock 0.10.19 | `/api/pair/start` link, `/api/pair/claim` 200, `/api/state` 200, wrong key 403, reused code 403, `Origin` header 403 — source of the fixtures |
| iPhone and iPad Simulator screenshots below | Fake agent (`Tools/fake-agent/fake_agent.py`) on Linux, reached by the simulators over the LAN with real pinned TLS | Pairing and live metrics on both; stale and offline on iPhone; offline on iPad |

Agent version 0.10.13 (the research reference) was not run.

After the review fixes (pairing waits for Local Network permission, cancelled claims are not saved, redirects refused) the stock-agent test and an iPhone re-pairing against the fake agent were run again and passed. The Local Network wait itself only matters on a physical device and was not exercised (no devices in this task).

## iPhone 17 — iOS 27.2 (`1C9B9226-2D39-4C8B-9703-1E8E1A3D5119`)

| Pairing link | Confirm check code | Live metrics |
| --- | --- | --- |
| ![](iphone-1-pairing-link.png) | ![](iphone-2-pairing-confirm.png) | ![](iphone-3-metrics-live.png) |

| Memory and network | Stale (sampler frozen) | Offline (requests dropped, backoff) |
| --- | --- | --- |
| ![](iphone-4-metrics-memory-network.png) | ![](iphone-5-stale.png) | ![](iphone-6-offline.png) |

`iphone-x-code-rejected.png` shows the error when the agent refuses a pairing code. It was produced by an early
build that advanced while the link was still being typed (truncated code); that build was fixed (only a paste
advances on its own) before the other screenshots. `iphone-4` predates the "0 KB/s" axis-label fix (it reads
"Zero KB/s"); the iPad screenshots show the fixed label.

## iPad mini (A17 Pro) — iOS 27.0 (`D6CA172C-20F8-42A3-8AE7-CC3150391194`)

| Welcome | Pairing link | Confirm check code |
| --- | --- | --- |
| ![](ipad-0-welcome.png) | ![](ipad-1-pairing-link.png) | ![](ipad-2-pairing-confirm.png) |

| Live metrics (landscape, 3 columns) | With sidebar | Offline (agent stopped) |
| --- | --- | --- |
| ![](ipad-3-metrics-live.png) | ![](ipad-4-sidebar-metrics.png) | ![](ipad-5-offline.png) |
