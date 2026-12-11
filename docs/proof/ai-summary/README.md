# AI sessions: T3 Code rows and the Summary layout

Fake agent: `--config synthetic/config/ai-summary.json --resource work=synthetic/ai/work-t3.json`. The first page holds
a Summary widget (7 × 6), the counts-only size (3 × 2) and a widget whose `layout` is `mosaic`, a value this app does
not know, which is drawn as Grid. The rows are written from the Gorapower/phonebox fork (main 6f45960c, PRs #1 and #2):
`t3` rows in every status, a row from an unknown tool with an unknown status, and stock rows.

- `iphone-landscape-summary.png`: iPhone 17, iOS 27.2 (`1C9B9226-…`). The config locks the panel to landscape.
- `ipad-landscape-summary.png`, `ipad-portrait-summary.png`: iPad mini (A17 Pro), iOS 27.0, a separate simulator
  because the proof iPad (`D6CA172C-…`) was held by another session.

Unit tests: `CodingSessionTests` (`testT3RowsDecodeAndUnknownToolsAndStatusesStay`, `testLayoutOptionFallsBackToGrid`,
`testSummaryCountsAndActionOrder`, `testSummaryShowsOnlyCountsAtTheSmallestSize`).
