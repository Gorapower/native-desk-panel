# Proof record — S1 live data core (2026-12-07)

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): SSE parser, event sequencer (`evSeq` reset, failed and stale replays, overflow), `HostSession` replaying recorded stock streams, live `HostConnection` stream/poll loops, `cfgVersion` reload, two hosts side by side, device ids | Recorded stock 0.10.19 fixtures (`Fixtures/sse`, `Fixtures/state`) + scripted SSE transport | 81 run, 80 passed, 1 skipped (stock test without a link); three runs in a row |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17 / iOS 27.2 | Same | 80 passed, 1 skipped |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17 / iOS 27.2 | none (Keychain) | 2 passed |
| `StockAgentIntegrationTests` with `NDP_STOCK_PAIR_LINK` and `NDP_STOCK_EVENT_TITLE` (macOS → Linux over LAN) | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated config, ports 18765/18766 | Passed: pairing, polling, then `/api/stream` open over the pinned session, config version equal to `cfgVersion`, push version equal to `pushVersion`, approvals and quotas loaded, a notification sent on the agent delivered live (`STOCK-AGENT-STREAM status=open … events=["notify"]`) |
| Capture with `curl` | Stock 0.10.19 | Source of `Fixtures/sse` and `Fixtures/state`: a live stream with notify, push, targeted and untargeted `goto` (the one for another device is not sent), a `cfgVersion` change, an agent restart where the new stream reports `evSeq` 1 without the queued event, `?ev=5` returning nothing and `?ev=0` returning it |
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
