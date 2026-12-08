# Proof record — S7 Trackpad (2026-12-08)

Build host: Mac mini over SSH (headless). Linux worker without Xcode. Simulators driven only through the T3 Device
tools. **No pointer or keyboard of a real computer was driven**: every input went to the fake agent's recorder
(`Tools/fake-agent/trackpad.py`), and the stock agent was only asked with its trackpad's control **off**, so it
refused every request. A real-host pointer check is **pending real-host validation**.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS) | none | 649 run, 4 skipped (stock tests without a link), 0 failures. `TrackpadTests`: the stock panel's JSON for every message (`move`, `scroll` with `delta`, `click`, `rightClick`, `mousedown`/`mouseup`, `swipe3up`…, `spread`, `pinch`); options and their defaults and limits (from `synthetic/config/trackpad.json`); the gesture engine (tap, jitter threshold and landing grace, gain curve and sensitivity, hold drag, double-tap drag, two-finger tap → right click, two-finger scroll with axis lock and natural scroll, coasting and its stop, scroll bar, 3- and 4-finger swipes, spread and pinch, haptics by option and by OS); the link (in-order socket sends, POST fallback with a JSON body when the socket cannot open, 403 on the upgrade or on a POST → control off, moves merged behind a slow POST, stop closes the socket at once and still releases a held button by POST behind an in-flight request, reconnect after a close); the host's requests (`wss://<host>:<port>/api/trackpad` and `POST /api/trackpad` with the host's key, no `Origin`, one host's link never touches another host); the recorded stock refusal |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17e / iOS 27.2 | none | 648 run, 644 passed, 4 skipped |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17e / iOS 27.2 | none | 11 passed (registry contract: S7 registers only `trackpad`) |
| `l10n.py check` | — | 1375 texts in all 24 languages; the four hints and "Enable mouse control…" reuse the PhoneBox panel's translations |
| Stock agent, `curl` | **PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated `HOME`/XDG dirs, a trackpad widget with `control: false` | `POST /api/trackpad` → 403 (empty body), WebSocket upgrade → 403, plain `GET` → 403, with an `Origin` → 403. Recorded in `stock-0.10.19/trackpad/control-off.json` |
| App on iPhone 17e (iOS 27.2) and iPad mini (A17 Pro, iOS 27.0) | Fake agent **Studio PC** on Linux over the LAN, `--config synthetic/config/trackpad.json` | below |

## What the fake agent recorded

| Done on the Simulator | Recorded (`/trackpad/frames`) |
| --- | --- |
| iPhone: one-finger pan of (150, 200) pt in 600 ms, then a tap | 31 `move` frames over the WebSocket summing to (537, 716) (gain on), then `{"type":"click"}` — [`frames-iphone-drag-tap.json`](frames-iphone-drag-tap.json) |
| iPad: one-finger pan of (180, 150) pt, then a tap | 33 `move` frames over the WebSocket summing to (643, 536), then `click` — [`frames-ipad-drag-tap.json`](frames-ipad-drag-tap.json) |
| iPhone: two-finger pan up 150 pt | `scroll` frames (positive: not natural scrolling), then the coast decaying from 166 to 2 |
| iPhone: two-finger tap | `{"type":"rightClick"}` |
| iPhone: pan down 120 pt on the scroll bar | 29 `scroll` frames summing to −1180 (×10, reversed) |
| iPhone: touch and hold 700 ms | `mousedown`, `mouseup` |
| iPhone: a fast sideways fling across the pad in landscape | 8 `move` frames; the page stayed on page 1 (the pad keeps its touches from the pager) |
| `/trackpad/socket/off` (socket closed, upgrades answer 503), then a pan and a tap | every frame arrived as `post` with its JSON body; the pad showed **Sending by request** — [`frames-iphone-post-fallback.json`](frames-iphone-post-fallback.json) |
| `/trackpad/control/off`, sockets on again | the next upgrade got 403; the pad showed **Control off** and "Turn on control…" and stopped taking touches |

Socket life (`openSockets` and how each socket ended): page 1 open → 1 socket; turned to page 2 (two pads) → page 1's
socket closed by the phone (1000) and two opened; Home (app in the background) → 0; back in front → 2; the Locked page
(control off in the config) → 0, nothing asked. Every socket was opened without an `Origin` header.

## Screens

| iPhone portrait: Live | Two pads (left bar with double-tap drag, no bar) | Control off in the config | Refused by the computer (403) |
| --- | --- | --- | --- |
| ![](iphone-portrait-live.png) | ![](iphone-portrait-tuned.png) | ![](iphone-portrait-locked.png) | ![](iphone-portrait-refused-403.png) |

The 403 screen was taken before the header got its padding (the chip is cut at the edge there); the other screens are
the final build.

| iPhone landscape | iPad portrait | iPad landscape |
| --- | --- | --- |
| ![](iphone-landscape-live.png) | ![](ipad-portrait-live.png) | ![](ipad-landscape-tuned.png) |

## Not checked

- A real computer's pointer (pending real-host validation; never point the app at an agent whose trackpad has
  control on).
- Gesture effects on macOS (the agent acts on swipes, spread and pinch only there) and vibration (the Simulator and
  iPad have none).
- The night screen leaves the pad mounted under it (its socket stays open while covered); the display's vibration
  switch does not reach widget haptics. Both need the shared panel and are follow-ups.
