# Proof record — S8 AI coding and approvals (2026-12-08)

Build host: Mac mini over SSH, Xcode 27.2. Linux worker without Xcode. Simulators driven only through the T3
Device tools: iPhone 18 Pro / iOS 27.2 and iPad mini (A17 Pro) / iOS 27.0. Every prompt was simulated: no real coding
agent was connected to or answered.

| Check | Agent | Result |
| --- | --- | --- |
| `swift test` (DeskPanelKit, macOS): card decoding (permission, question with options, typed answers, reply card, Got it); queue order (oldest first, "1 of N"); Allow / Deny / Always paths; the Always countdown from when the card appears and the agent's own `alwaysNotBefore`; options and typed answers (trimmed, 500 characters, percent-encoded); reply card Done (`skip`) and reply; the high-risk second tap (Allow, Always and `approve…` choices; Deny never waits; a double tap under 0.4 s is not a confirm; the arm lasts 5 s and never carries to the next card); a 0.5 s tap grace on a newly shown card; withdrawal (`approval-done` → the list reload drops the card and the next one shows); one answer per card (locked while it is on its way, never shown again after it was taken, even if a stale list brings it back); a lost answer (`noAnswer`) is never retried and the card leaves; a refused or unsent answer unlocks; expiry on the agent's clock (a phone clock a minute fast), locked at once and gone 3 s later; answers go to their own host only, once, with the right key and no `Origin` (two `HostConnection`s); sessions (order, counts, detail fields, conversation), finish / waiting / failed transitions (Codex by completion time, WorkBuddy), quotas (providers, `claude@…` accounts, shared provider list, pace and "Full in", ring choice, paging and rotation, overview), llama-swap | Stock 0.10.19 fixtures `Fixtures/stock-0.10.19/ai/` (recorded, see its README) and `Fixtures/synthetic/ai/` (written from the C# records) | 363 run, 361 passed, 2 skipped (the stock tests without a link); after rebasing onto S13 and S10: 434 run, 432 passed, 2 skipped |
| `xcodebuild test -scheme DeskPanelKit`, iPhone 17 / iOS 27.2 | Same | 361 passed, 2 skipped; after the rebase 432 passed, 2 skipped |
| `xcodebuild test -scheme NativeDeskPanel`, iPhone 17 / iOS 27.2 | none | 11 passed, including the registry contract (S8 registers only its own types) |
| Stock agent, curl | **Stock PhoneBox agent 0.10.19**, linux-x64 release zip (checksum verified), isolated `HOME`/`XDG_*`, ports 18885/18886; a curl loop with `X-PhoneBox-App` so a phone counts as present; synthetic Claude Code `PermissionRequest` hook bodies posted to its local hook endpoint | `GET /api/approvals` listed a high-risk Bash card and a question with options and typed answers (recorded). Over Wi-Fi: `always` on the Bash card → 404, `allow` → 200, `allow` again → 404, `answer&value=use%20redis%20%26%20lua` → 200 and the hook got `"answers":{…:"use redis & lua"}`. `?ev=0` showed `approval` then `approval-done` for each; a card whose hook client went away (as when answered in the terminal) was withdrawn with `approval-done` |
| App on iPhone 18 Pro and iPad mini | Fake agent on Linux over the LAN, `--config synthetic/config/ai.json --resource work=synthetic/ai/work-sessions.json --resource quotas=synthetic/ai/quotas.json --resource llamaswap=synthetic/ai/llamaswap.json`; prompts raised with `curl localhost:<control>/approval?…` | Answers the fake agent recorded (`/approvals/answers`): high-risk Allow sent only on the second tap; Always sent only after its countdown and accepted; typed `use redis & lua` arrived intact; SQLite / PostgreSQL choices; Deny. Withdrawal (`/approval/withdraw`) removed the reply card at once; `/work/set` busy → idle showed "panel-app finished" |

Found while testing on the iPhone: a third tap meant for the high-risk card landed on the OpenCode card that replaced
it and allowed it. Since then a newly shown card ignores taps for 0.5 s (`ApprovalQueue.tapGrace`, unit-tested).
The quotas widget overflowed its cells on the iPhone; its cards now scroll inside the widget.

After review: a card is the offer `id` + `createdAt`, so an arm, a send lock or an answered mark never carries over
to a request offered again under the same id; a 5xx answer counts as "may have arrived" (never sent again); the
card after an answer alerts like any new card; the session detail sheet makes way for a card; a panel is rebuilt when
its computer is paired again; and a banner names another paired computer whose prompts wait (every running host
tells its agent a phone is present). Checked on the iPhone with two fake agents, **Studio PC** and **Desk Two**: a
prompt raised on Desk Two while Studio PC was shown put up "Desk Two is asking for permission (1)"; a tap opened Desk
Two with its card; Deny reached Desk Two only (Studio PC's answer log stayed empty); a prompt arriving while the
session detail sheet was open closed the sheet and showed the card.

Round 2: an answer's card is reserved in the host's own store before the POST goes, so a lost answer stays answered
across a relaunch; the latest list must still hold the very offer when the answer is sent; a refused card stays
locked until a fresh list; the notice also shows on the Computers list and counts on the host's moving clock.
Round 3: an `approval-done` event drops its card from the held list at once (an answer can no longer be sent from the
list the event made stale), the notice uses the list's own clock when the panel never measured one, and a connection
that was forgotten or replaced writes nothing more to its host's local store. Round 4: a list request sent before an
`approval-done` is dropped when it answers (it could bring the card back), and the notice moves the list's `now` on by
monotonic time.

| Another computer asking | Its card after the tap | A card closes the detail sheet | On the Computers list |
| --- | --- | --- | --- |
| ![](iphone-portrait-other-computer-asking.png) | ![](iphone-portrait-other-computer-card.png) | ![](iphone-portrait-sheet-yields-to-card.png) | ![](iphone-portrait-computers-list-asking.png) |

The question and reply card shots are from the build before the card's context line was split into "project on
computer" and the folder; the high-risk, Always and iPad shots are from the final build.

## iPhone 18 Pro

| Sessions, quota rings, llama-swap | High-risk card | After the first tap |
| --- | --- | --- |
| ![](iphone-portrait-sessions-quota-ring-llama.png) | ![](iphone-portrait-card-high-risk.png) | ![](iphone-portrait-card-tap-again.png) |

| Question with options and a typed answer | Reply card (Done) | Finish toast |
| --- | --- | --- |
| ![](iphone-portrait-card-question.png) | ![](iphone-portrait-card-reply.png) | ![](iphone-portrait-finish-toast.png) |

| Quotas and the session list | CodexBar with the overview |
| --- | --- |
| ![](iphone-portrait-quotas-sessions-list.png) | ![](iphone-portrait-codexbar-overview.png) |

| Landscape: sessions | Always countdown | High-risk card | CodexBar |
| --- | --- | --- | --- |
| ![](iphone-landscape-sessions-quota-ring-llama.png) | ![](iphone-landscape-card-always-countdown.png) | ![](iphone-landscape-card-high-risk.png) | ![](iphone-landscape-codexbar-overview.png) |

## iPad mini (A17 Pro)

| Sessions (sidebar) | Always countdown | Quotas and the session list | Session detail |
| --- | --- | --- | --- |
| ![](ipad-portrait-sessions-quota-ring-llama.png) | ![](ipad-portrait-card-always-countdown.png) | ![](ipad-portrait-quotas-sessions-list.png) | ![](ipad-portrait-session-detail.png) |

| Landscape: sessions | Always countdown | Question | CodexBar |
| --- | --- | --- | --- |
| ![](ipad-landscape-sessions-quota-ring-llama.png) | ![](ipad-landscape-card-always-countdown.png) | ![](ipad-landscape-card-question.png) | ![](ipad-landscape-codexbar-overview.png) |

After rebasing onto S13: a new card calls `display.alert()` (the night screen lifts for a minute; the approval sound
keeps quiet on the night screen) and `display.promptShown` holds while a card is up (no dim, automatic page switches
wait). Checked on the iPhone with the S13 layout (`synthetic/display/display-behavior.json`): `rule/on?id=bedtime`
put up the night screen, a raised prompt lifted it and showed its card, and Deny reached the computer.

| Night screen (`bedtime` rule) | A prompt lifts it |
| --- | --- |
| ![](iphone-portrait-night-screen-before.png) | ![](iphone-portrait-night-lifted-by-card.png) |

Not covered here: a physical device (vibration, the approval sound), and the `github` widget, which reads the
agent-fed GitHub feed and stays a placeholder for the integrations work (S9).
