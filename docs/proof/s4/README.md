# S4 proof: time and personal widgets

Checked on 2026-12-08 with the fake agent (`--config synthetic/config/time-personal.json`, 20 S4 widgets on the pages
`clocks`, `timers`, `personal`) and an isolated stock agent v0.10.19 (Linux x64 release zip).

## Tests

- `Tools/mac-remote.sh kit-test`: `Executed 500 tests, with 2 tests skipped and 0 failures` (36 new S4 tests in
  `TimeWidgetsTests.swift` and `PersonalWidgetsTests.swift`); `sim-test` passed (500); `app-test` passed (11, with
  `WidgetRegistryTests`).
- Timers survive a relaunch: `TimerPersistenceTests.testTimersSurviveARelaunchAndRingOnce` writes a Quick timer and a
  Pomodoro through one `HostLocalStore` (UserDefaults), reads them with a new one, and the alarm goes once.
- Per-host isolation: `testTwoComputersNeverShareATimer` (same page and widget ids on two hosts, separate stores;
  forgetting one keeps the other's).
- Note and Checklist writes: `WidgetEditsTests` (paths with `version`, one POST, a 409 or a lost answer never retried,
  a 409 reads the computer's widget without applying it) against answers recorded from the stock agent.

## Stock agent v0.10.19 (`Fixtures/stock-0.10.19/edits/`)

Paired over its Wi-Fi listener and sent the phone's writes as the app builds them:

| Write | Answer |
|---|---|
| `POST /api/widget/s4/memo/note?text=Call%20the%20plumber&version=<loaded>` | 200 `{"version":"…"}` (`note-saved.json`) |
| the same over the old version | 409 (`note-conflict.json`) |
| `…/list/checklist?op=add&text=x` (no version) | 400 `version is missing` |
| `…/list/checklist?op=add&version=<loaded>&text=Read%2020%20pages` | 200 `{version, items}` (`checklist-saved.json`) |
| `…/list/checklist?op=remove&version=<current>&index=1&expect=Something%20else` | 409 `the list changed` |
| `…/list/checklist?op=add&version=<older>&text=Late` | 409 (`checklist-stale-version.json`) |
| `…/nothere/note?…` | 404 `widget not found` |

`config-after-edits.json` is the agent's `/api/config` afterwards (only the S4 page kept), holding the new note text and
items.

## Simulators (T3 Device tools)

iPhone 18 Pro (iOS 27.2) and iPad mini A17 Pro (iOS 27.0), portrait and landscape:

- `iphone-portrait-offscreen-pomodoro-alarm.png`: a Pomodoro step on the Timers page ended while Clocks was shown; its
  toast rings on the page on screen (`TimeAlertsController`). Clock (24 h and seconds from `display`), analog clock in
  Tallinn, word clock, world clocks, calendar, time progress, countdown and prayer times.
- `iphone-landscape-timers-after-relaunch.png`: after two app relaunches the timers kept running; a Pomodoro step that
  ended meanwhile rang on return ("Back to focus"), and its focus minutes reached Focus history.
- `iphone-portrait-timers.png`, `iphone-landscape-timers.png`: Quick timer, Pomodoro (4-step and a 2-round sequence that
  stopped after its last round), stopwatch, water intake, focus history.
- `iphone-portrait-personal.png`, `iphone-landscape-personal.png`: counter, pet, notes, checklist (a ticked row), breathe,
  quote, title.
- `iphone-portrait-note-409-reloaded.png`: a note saved (200), then the computer's settings changed (`/config/bump`) while
  the editor was open; Save got a 409, nothing was written over, and the editor shows the computer's text. The fake
  agent logged one POST for it.
- `iphone-portrait-checklist-add.png`: an item added from the editor (200 with the new list).
- `ipad-*`: the three pages in both orientations.
