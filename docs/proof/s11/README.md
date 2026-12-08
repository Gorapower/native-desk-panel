# Proof record — S11 web data and Custom HTML (2026-12-08)

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen from Homebrew. Linux worker without Xcode.

| Check | Data | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS) | Recorded service answers (`synthetic/web/recorded/`: Open-Meteo forecast and air quality, Hacker News top stories and items, Frankfurter, CoinGecko), stock agent answers (`stock-0.10.19/web/`), synthetic agent answers (`synthetic/web/`) | 606 run, 602 passed, 4 skipped (the stock-agent tests without a link), after rebasing on S9 and S16 |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17 / iOS 27.2 | Same | 606 run, 602 passed, 4 skipped |
| `xcodebuild test -scheme NativeDeskPanel` (incl. `WidgetRegistryTests`), iPhone 17 / iOS 27.2 | none | 11 passed |
| Stock agent | **PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated config with two feeds (one broken), watchlist `sh000001`, `hk00700`, `usAAPL`, a Feeds, a chart-mode Stocks and a Guba widget | `/api/feeds` (`items`, `updated`, `errors` as `"Broken: HTTP 404"`, `canOpen`), `/api/stocks` (`englishName: null`), `/api/stocks/minutes` (242 points, `prevClose`), `/api/guba` (200; 404 for a code no widget shows), `POST /api/feeds/open` with an unknown id → 400 `{error}`; recorded to `stock-0.10.19/web/` |
| iPhone 18 Pro / iOS 27.2 and iPad mini (A17 Pro) / iOS 27.0, T3 Device tools | Fake agent on Linux over the LAN with `synthetic/config/web.json` (see AGENTS.md › Proof); weather and the other phone-fetched data live from the services | All 13 widgets in portrait and landscape on both (`iphone-*`, `ipad-*`). Custom HTML shows the host's live CPU and RAM (changes every second: 24 % → 65 % → 76 % between shots) and the phone's Open-Meteo forecast through `phonebox.on`; **Mute** → one `POST /api/run/mute` (fake agent's action log); **Shutdown** (`run('shutdown')`, not in `config.shortcuts`) → nothing sent; dragging the slider → `/api/run/level?value=6…10`, paced; **Weather page** → `goto('weather')` shows page 1; a page by address (`https://example.com`) loads with no bridge. A headline tap → one `POST /api/feeds/open?id=…` (200) and its accent goes |

Tests that prove the bridge's rules (`WebTests.swift › CustomHTMLTests`):

- data reaches the page: the prelude run in JavaScriptCore opens its own channel and hands the wrapper one end with
  its nonce, delivers `state` to `phonebox.on` (also to a late subscriber), ignores data posted to the window, and
  sends `run`, `goto` and paced values only on the channel (a request made before the relay takes it waits); the
  host's raw `/api/state` is what the page gets;
- the allow-list: a shortcut in the host's `config.shortcuts` is sent once; one that is not (tap or value) is refused
  and nothing is sent; a run with no answer is not sent again; a 429 value is not retried;
- another host: two hosts, the shortcut exists only on host B; the bridge of a widget on host A refuses it and B gets
  nothing; a message cannot name a host;
- the wrapper keeps the user's HTML inside `sandbox="allow-scripts"` (no same-origin, popups or top navigation),
  escaped; navigation: the wrapper loads once, the bridged frame cannot leave its `srcdoc`, no `file:`, app or other
  schemes, no new windows; a page by address sits in its own bridge-free frame;
- values: one queue per host shared by its widgets, an older value from another widget dropped, a value whose
  shortcut left the allow-list before it went out not sent.

Review: 5 rounds with gpt-6.2-sol, approved (see the PR).

Found on the way: a web view that keeps the first responder after a tap makes UIKit loop forever when the pager removes
its page (any page change: a dot, the overview, `goto`, a rule, the idle return); the panel froze (sampled: main thread
in `WKContentView resignFirstResponder` → `_setFirstResponder` recursion). The Custom HTML view now gives the first
responder back when a touch ends (not while its keyboard is up), and before its own `goto`; reproduced and fixed on the
iPhone Simulator (goto and dot taps after touching the page).

Not claimed: the `/api/proxy` fallback of the web panel (the stock agent allows it over USB only; the phone fetches the
services directly), `http://` pictures and pages (no ATS exceptions: only `https` loads), the clock's weather line (S4's
file) and the night screen's weather line (S13), which can now read `WeatherReport.feed`.
