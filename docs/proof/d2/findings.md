# D2: AI sessions Summary numbers lag and look wrong

The owner's iPad, paired with the fork agent (Gorapower/phonebox main 6f45960c), showed Running 0 while two T3 Code
threads in one project ran, and Needs input 2 while one thread needed input. Later the numbers moved to 4, then 3. This
note covers only the iOS side (main at c4dc6cf). The agent side is measured by another task.

## How the app gets the work feed

From `Packages/DeskPanelKit/Sources/DeskPanelKit/Hosts/` (`HostConnection.swift`, `HostSession.swift`,
`RetryPolicy.swift`):

- **Stream first.** Each host's `HostConnection` keeps `GET /api/stream` open while the app is in front. Every
  `event: work` frame replaces `session.work` whole (`HostSession.applyStream` → `setWork`). The fork agent builds the
  work feed every 2 s on each stream and sends it only when its JSON changed (`agent/PhoneBox.Agent/Program.cs`, the
  `/api/stream` handler). It sends the first feed as soon as a stream opens.
- **Polling while the stream is down.** The stream counts as live while a `state` frame (sent every second) arrived
  within 3 s (`streamLiveWindow`). Otherwise `GET /api/work` is loaded every 3 s (`refreshIntervals[.work]`), with
  `/api/state` every second. A poll answer that started before a newer stream frame is dropped (`workEpoch`).
- **A drop or a silent stream.** The stream request has a 6 s idle timeout (`streamIdleTimeout`). A broken or silent
  stream ends with an error and is reopened at once if it delivered, else after 2, 4, 8… up to 30 s. The loop
  (`runStream`) ends only when the connection stops (the app goes to the background or the host is removed). Polling
  covers the gap. The stream task's resource timeout is 7 days.
- **One gap, fixed here.** While the stream counted as live, the app never loaded `/api/work`: it relied on the
  stream's `work` frames alone. The agent sends a frame only when the feed changed, so a single frame lost on the way
  (a line over the parser's 1 MiB limit, `SSEParser.maxLineBytes`, or data that does not decode) kept the old rows on
  screen for as long as that stream lived. Now `/api/work` is also loaded every 30 s beside a live stream
  (`RetryPolicy.streamingWorkInterval`); a poll answer that started before a newer stream frame is still dropped.
  Whether this happened on the owner's iPad is not known: a work feed of that size would need many sessions with long
  titles.
- **No page or widget gating.** Neither the stream nor the poll depends on the page shown. The Summary view reads
  `context.session.work` (an `@Observable` property) in its body and recomputes `SessionsSummary` on every change.
  Nothing caches counts.

## How Summary counts

`SessionsSummary` (`Kit/AI/CodingSessions.swift`) counts every row the agent sends in `work.sessions`, of every tool:
`busy` → Running, `waiting` → Needs input, `completed` / `failed` / `stopped` → Finished. Any other status (`shell`,
`idle`, `unknown`, a new value) is in no count, as in the fork's own panel (`widgets/basic.js`, `o.layout ===
'summary'`). Rows are kept by `id` only (`WorkFeed` drops only a row without an `id`). There is no filter by tool or
project, no de-duplication by name and no cap. The list under the counts shows as many whole rows as fit; the counts
are not limited by it.

## Tests

- `SessionsFeedLiveTests.testTwoThreadsOfOneProjectEachCount`: three T3 rows and one Claude Code row, all in project
  `release-tools` (`synthetic/ai/work-t3-one-project.json`), give Running 2, Needs input 1, Finished 0.
- `SessionsFeedLiveTests.testTheSummaryFollowsStreamFramesThenPollsThenTheNextStream`: a scripted agent sends `work`
  frames on a live stream, then the stream breaks and `/api/work` is polled, then a new stream takes over. The counts
  follow each frame and each polled answer (2/1/0, 2/0/1, then 0/1/2 polled, then 3/0/0 on the new stream).
- `SessionsFeedLiveTests.testALostWorkFrameIsCaughtUpWhileTheStreamStaysLive`: state frames keep the stream live, one
  `work` frame is too long and dropped, and `/api/work` holds the new rows. The counts catch up from `/api/work` while
  the stream stays live. Without the fix the test fails: the counts keep the old rows.
- Live, on the iPhone 17 simulator against the fake agent serving the same rows: a status change set on the agent
  (`/work/set`) showed on screen at the first look (0 s). After 3 minutes untouched in the foreground, the next change
  showed within 2 s on the same stream (the agent logged one stream opened in all). With the stream switched off
  (`/stream/off`), a change reached the screen by polling within 2 s.

## Conclusion

The iOS side counts the rows the agent sends correctly and shows them within about 2 s on a live stream and within
about 3 s while polling. Apart from the lost-frame gap above (now `/api/work` is asked every 30 s beside the stream, and its answer is shown unless a newer stream frame came meanwhile), the wrong and moving numbers
come from the rows themselves. Pointers for the agent side, from reading
`agent/PhoneBox.Agent/T3Sessions.cs` (not measured here):

- When a project's `thread list` fails (CLI error, timeout), that project publishes no rows until the next good poll,
  with backoff. Its running threads then leave the feed (Running drops to 0) and come back later. When a per-thread
  probe (`thread show`) fails instead, the rows already listed are published with their classification so far: some
  running threads may still be unprobed or carry an old `waiting`.
- A thread probed as `waiting` stays `waiting` while its `(id, updatedAt)` is unchanged and it waits for its next probe
  turn (two probes per project per poll, about every 15 s). A thread that was answered can therefore still count as
  Needs input for a while.
