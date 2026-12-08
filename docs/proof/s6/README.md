# Proof record — S6 Shortcuts and Control Deck (2026-12-08)

Build host: Mac mini over SSH, Xcode 27.2. Linux worker without Xcode. Simulators driven only through the T3
Device tools.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): decoding of `/api/controls/state`, `/levels` and command answers; command and run paths (every id percent-encoded); a control reaching only its own host and a POST without an answer never sent again (two `HostConnection`s with fake transports); reads tried on the next address; per-host deck feeds; push-to-talk leases (renew each second, one `end` on release, `end` when released before the lease arrives, a refused renewal ends the hold); power arm then confirm (released early sends nothing more, confirm inside the 1.5–6 s window); widget rules (action groups, audio rows, choosers, players, meters, power buttons); shortcut keys, toggles and cycles; value pacing with one retry after 429; listen packets; meeting timer | Stock 0.10.19 fixtures (`Fixtures/stock-0.10.19/deck/`) and Windows / Linux / macOS fixtures written from the agent's C# records (`Fixtures/synthetic/deck/`) | 286 run, 284 passed, 2 skipped (after rebasing onto S17 and S12) (the two stock tests without a link) |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17 / iOS 27.2 | Same | 286 run, 284 passed, 2 skipped (after rebasing onto S17 and S12) |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17 / iOS 27.2 | none | 9 passed (after rebasing onto S17 and S12), among them the registry contract (S6 registers only its own 51 types) |
| `StockDeckIntegrationTests` on the Mac | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated `HOME`/config, no audio backend, power off; only the test shortcuts below | Passed: `STOCK-DECK platform=linux shortcuts=7 toggles=["lamp": true] cycles=["scenes": "scene-a"]`; in the scratch folder the run created `ran-marker` (tap), `ran-held` (long press), `lamp-on` (toggle), `scene-a` (cycle) and `7` (value); `value=70` refused (400), `power-arm` refused with the agent's reason |
| App on iPad mini and iPhone 17 | Two fake agents on Linux over the LAN: **Studio PC** (Windows deck) and **Linux Box** (Linux deck), both paired, `--config synthetic/config/deck.json` | All 51 S6 widget types render in both orientations (sheets below). Each action in the table below was checked in the agents' action logs |

Test shortcuts of the stock agent (each writes into the scratch folder `marker/`; nothing else):

```json
{"id":"marker","label":"Write marker","cmd":"/usr/bin/touch","args":"<scratch>/marker/ran-marker","longPress":"marker-held"},
{"id":"marker-held","label":"Held marker","cmd":"/usr/bin/touch","args":"<scratch>/marker/ran-held"},
{"id":"lamp","label":"Lamp","toggle":true,"cmd":"/usr/bin/touch","args":"<scratch>/marker/lamp-on","offCmd":"/usr/bin/rm","offArgs":"-f <scratch>/marker/lamp-on"},
{"id":"scene-a","cmd":"/usr/bin/touch","args":"<scratch>/marker/scene-a"}, {"id":"scene-b","cmd":"/usr/bin/touch","args":"<scratch>/marker/scene-b"},
{"id":"scenes","cmd":"builtin:cycle","cycle":["scene-a","scene-b"]},
{"id":"level","cmd":"/usr/bin/touch","args":"{value}","cwd":"<scratch>/marker","value":{"min":0,"max":10,"step":1}}
```

## The action reached the selected computer only (iPad, both agents paired)

| Done in the app | Studio PC log | Linux Box log |
| --- | --- | --- |
| On Linux Box: tap Lamp, tap Scenes, long-press Write marker | none | `POST /api/run/lamp` 200, `/api/run/scenes` 200, `/api/run/marker?hold=true` 200; Lamp shows on, Scenes shows Scene A |
| On Linux Box: hold Push to talk about 2.7 s | none | `ptt?id=…&op=begin` → `renew` (+1.04 s) → `renew` (+2.08 s) → `end` (on release, +2.74 s) |
| On Studio PC: tap Restart | `power-arm?id=restart` only, no `power` | none |
| On Studio PC: hold Sleep 3 s | `power-arm?id=sleep`, then `power?id=sleep&lease=<nonce>` 1.72 s later, accepted (simulated; nothing runs) | none |
| iPhone, after the hold gesture moved to gesture-state reset (review): on Studio PC hold Push to talk 2.6 s, hold Sleep 3 s, tap Restart | `ptt begin` → `renew` → `renew` → `end`; `power-arm?id=sleep` then `power?id=sleep&lease=…` 1.72 s later; `power-arm?id=restart` only | none |
| On Linux Box: Listen, then swipe to the next page | none | listen opened, closed one second after the swipe |

## Every S6 widget

Studio PC (Windows deck), ten pages, one sweep each. The equalizer is Linux-only, so it says so here; Linux Box shows it.

| iPad mini landscape | iPad mini portrait |
| --- | --- |
| ![](ipad-landscape-1.png) ![](ipad-landscape-2.png) ![](ipad-landscape-3.png) ![](ipad-landscape-4.png) ![](ipad-landscape-5.png) | ![](ipad-portrait-1.png) ![](ipad-portrait-2.png) ![](ipad-portrait-3.png) ![](ipad-portrait-4.png) ![](ipad-portrait-5.png) |
| ![](ipad-landscape-6.png) ![](ipad-landscape-7.png) ![](ipad-landscape-8.png) ![](ipad-landscape-9.png) ![](ipad-landscape-10.png) | ![](ipad-portrait-6.png) ![](ipad-portrait-7.png) ![](ipad-portrait-8.png) ![](ipad-portrait-9.png) ![](ipad-portrait-10.png) |

| iPhone 17 landscape | iPhone 17 portrait |
| --- | --- |
| ![](iphone-landscape-1.png) ![](iphone-landscape-2.png) ![](iphone-landscape-3.png) ![](iphone-landscape-4.png) ![](iphone-landscape-5.png) | ![](iphone-portrait-1.png) ![](iphone-portrait-2.png) ![](iphone-portrait-3.png) ![](iphone-portrait-4.png) ![](iphone-portrait-5.png) |
| ![](iphone-landscape-6.png) ![](iphone-landscape-7.png) ![](iphone-landscape-8.png) ![](iphone-landscape-9.png) ![](iphone-landscape-10.png) | ![](iphone-portrait-6.png) ![](iphone-portrait-7.png) ![](iphone-portrait-8.png) ![](iphone-portrait-9.png) ![](iphone-portrait-10.png) |

Linux Box, equalizer on and listening (a quiet 440 Hz tone from the fake agent):

![](ipad-landscape-linux-eq-listen.png)

## Decisions

- **Value keys (CD-4).** The agent never sends a key's value range to a phone, so no stock widget can offer a slider
  for it (on the web panel only Custom HTML pages send values). `ShortcutValueRunner` (pacing, newest value wins, one
  retry after 429, 400 reported) is in the kit for the Custom HTML bridge (S11); the stock run checked values directly.
- **429 retry.** A value the agent answered 429 did not run, so trying it once more a second later (as the panel does)
  is not a repeat of a command that may have reached the computer. Every other POST is sent once.
- **Macros (CD-6)** need nothing beyond running the key; their `page:` steps arrive as `goto` events, which S12 handles.
- **`playlists` / `plex-playlists`** action groups belong to S10 and are not registered here.
- Widgets that leave the screen are detected by their place in the window, because the pager keeps a neighbouring
  page alive off screen: push-to-talk ends, a power hold is dropped, listening stops and the deck feed stops reading.
