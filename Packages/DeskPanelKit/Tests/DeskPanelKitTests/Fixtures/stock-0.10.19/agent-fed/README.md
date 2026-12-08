# Stock agent 0.10.19 answers for the agent-fed integrations (S9)

Recorded from an unmodified PhoneBox agent 0.10.19 (linux-x64 release, SHA-256 checked against
`SHA256SUMS-0.10.19.txt`) started with an isolated home and config (`AGENTS.md` › Proof › 4), with every integration
left as a fresh install has it: no Docker containers, Home Assistant, MQTT broker, Slack, GitHub repositories,
websites, printers, cameras, photo folder, calendars or Steam set up, and no S9 widget on any page. The status of
each answer is in its file name when it is not 200.

The commands (`*-400.json`, `*-403.json`, `slack-refresh-off.json`) were sent to the agent's local port with
`X-PhoneBox-Device: fixturedevice01`; each one was refused before anything ran (the widget that would allow it does
not exist), which is the refusal the app shows. `push-after-webhook.json` is `GET /api/push` after
`POST /api/push/build` with `{"value":"passed","sub":"main"}` (the webhook sender route).

Answers with live data (containers, entities, broker values, Slack messages, stars, printers, photos, events, Steam
friends and games) are synthetic, under `Fixtures/synthetic/<area>/`, written from the agent's C# records.
