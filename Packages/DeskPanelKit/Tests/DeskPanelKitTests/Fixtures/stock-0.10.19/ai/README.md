Recorded from an unmodified PhoneBox agent 0.10.19 (linux-x64 release, checksum verified), isolated HOME/XDG folders,
ports 18885 (local) and 18886 (Wi-Fi), on 2026-12-08. A curl loop polled `/api/state` with `X-PhoneBox-App` so the
agent saw a phone; synthetic Claude Code `PermissionRequest` hook bodies (a Bash command and an `AskUserQuestion`)
were posted to `127.0.0.1:18885/api/hooks/claude/permission`. No real coding agent took part.

- `approvals-two-cards.json`: `GET /api/approvals` with both cards (the Bash card is `highRisk`; the question carries
  its options and takes a typed answer with "Answer questions" and "Typed answers" on).
- Answers over Wi-Fi: `decision=always` on the Bash card → 404 (not offered); `allow` → 200; `allow` again → 404;
  `decision=answer&value=use%20redis%20%26%20lua` on the question → 200. `hook-output-*.json` are what the hook got back.
- `events-answered.json`: `?ev=0` events: `approval` for each card, then `approval-done` for each answer.
- `events-withdrawn.json`: a third card whose hook client went away (as when the user answers in the terminal):
  `approval` then `approval-done`, and the list is empty again (`approvals-empty.json`).
- `llamaswap-unset.json`, `conversation-off.json`: `/api/llamaswap` with no address and `/api/work/conversation`
  with sharing off.
