import XCTest
@testable import DeskPanelKit

/// Replays recorded stock-agent (0.10.19) streams and answers into one session.
@MainActor
final class HostSessionTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func frames(_ fixture: String) throws -> [SSEFrame] {
        var parser = SSEParser()
        return parser.feed(try Fixture.data(fixture))
    }

    /// Feeds a transcript as one stream connection; returns the updates.
    @discardableResult
    func replay(_ fixture: String, into session: HostSession) throws -> [HostSession.Update] {
        session.streamOpened()
        return try frames(fixture).enumerated().map { index, frame in
            session.applyStream(frame, at: t0.addingTimeInterval(Double(index)))
        }
    }

    func testStockStreamReplaysIntoState() throws {
        let session = HostSession(hostID: HostID(Fixture.stockFingerprint))
        // The values the phone held before the stream: the version the first state reports.
        session.apply(.push, body: Data(#"{"version":1796712138766,"items":{}}"#.utf8), marker: session.loadMarker())
        session.apply(.config, body: try Fixture.data("state/stock-0.10.19-config.json"), marker: session.loadMarker())

        let updates = try replay("sse/stock-0.10.19-live.sse", into: session)

        XCTAssertEqual(session.state?.host, "fixture-linux-pc")
        XCTAssertEqual(session.state?.os, "linux")
        XCTAssertEqual(session.state?.evSeq, 5)
        XCTAssertEqual(session.state?.pc?.seq, 34)
        XCTAssertEqual(session.history.points.count, 9, "ten states, nine distinct samples (seq 25 was sent twice)")
        XCTAssertEqual(session.recentEvents.map(\.seq), [1, 2, 4, 5],
                       "seq 3 was a page switch for another phone; the agent did not send it to this device")
        XCTAssertEqual(session.recentEvents.map(\.kind), ["notify", "push", "goto", "goto"])
        XCTAssertEqual(session.recentEvents[0].data?["title"], .string("Build finished"))
        XCTAssertEqual(session.push?.version, 1_796_712_167_225, "the push change applied in place")
        XCTAssertEqual(session.push?.items["build"]?["data"], .string("green"))
        XCTAssertEqual(session.work?["github"]?["notifications"], .number(0), "the stream's work frame")
        XCTAssertTrue(updates.allSatisfy { $0.loads.isEmpty }, "nothing to reload: config and push are current")
    }

    func testCfgVersionChangeAsksForTheConfigOnce() throws {
        let session = HostSession(hostID: HostID(Fixture.stockFingerprint))
        let unloaded = session.applyPolled(AgentState(ts: 1, cfgVersion: "639323089383833064", evSeq: 0),
                                           ticket: session.pollTicket, at: t0)
        XCTAssertTrue(unloaded.loads.contains(.config), "a config that never loaded is asked for again")
        session.apply(.config, body: try Fixture.data("state/stock-0.10.19-config.json"), marker: session.loadMarker())
        session.apply(.push, body: Data(#"{"version":1796712199260,"items":{}}"#.utf8), marker: session.loadMarker())
        let frames = try frames("sse/stock-0.10.19-config-change.sse")
        let versions = frames.map { $0.event == "state" ? try? AgentStateDecoder.decode(Data($0.data.utf8)).cfgVersion : nil }
        XCTAssertEqual(Set(versions.compactMap { $0 }), ["639323089383833064", "639323089830605886"])
        let updates = try replay("sse/stock-0.10.19-config-change.sse", into: session)
        let firstNew = try XCTUnwrap(versions.firstIndex(of: "639323089830605886"))
        XCTAssertEqual(updates.firstIndex { $0.loads.contains(.config) }, firstNew,
                       "the first state with the new version asks for the config, the old ones do not")
        // Once the new config is loaded, the same version asks for nothing.
        session.apply(.config, body: Data(#"{"version":"639323089830605886","config":{}}"#.utf8), marker: session.loadMarker())
        let again = session.applyStream(frames.last!, at: t0.addingTimeInterval(100))
        XCTAssertFalse(again.loads.contains(.config))
    }

    func testPushVersionChangeWithoutAMatchingEventReloads() {
        let session = HostSession(hostID: HostID("a"))
        let first = session.applyPolled(AgentState(ts: 1, pushVersion: 7, evSeq: 0), ticket: session.pollTicket, at: t0)
        XCTAssertTrue(first.loads.contains(.push), "never loaded")
        session.apply(.push, body: Data(#"{"version":7,"items":{"a":{"data":1}}}"#.utf8), marker: session.loadMarker())
        XCTAssertFalse(session.applyPolled(AgentState(ts: 2, pushVersion: 7, evSeq: 0), ticket: session.pollTicket, at: t0).loads.contains(.push))
        // A change whose base is not the version held (an event was missed): load again.
        let event = #"{"seq":1,"kind":"push","data":{"baseVersion":8,"version":9,"key":"b","item":{"data":2}}}"#
        session.streamOpened()
        _ = session.applyStream(SSEFrame(event: "state", data: String(decoding: liveStateJSON(ts: 3, evSeq: 0, pushVersion: 7), as: UTF8.self)), at: t0)
        XCTAssertEqual(session.applyStream(SSEFrame(event: "event", data: event), at: t0).loads, [.push])
        XCTAssertEqual(session.push?.items.keys.sorted(), ["a"])
    }

    func testAStalePushAnswerDoesNotUndoANewerEvent() {
        let session = HostSession(hostID: HostID("a"))
        session.apply(.push, body: Data(#"{"version":1,"items":{}}"#.utf8), marker: session.loadMarker())
        let marker = session.loadMarker() // a reload starts at version 1
        session.streamOpened()
        _ = session.applyStream(SSEFrame(event: "state", data: String(decoding: liveStateJSON(ts: 1, evSeq: 0), as: UTF8.self)), at: t0)
        _ = session.applyStream(SSEFrame(event: "event", data: #"{"seq":1,"kind":"push","data":{"baseVersion":1,"version":2,"key":"k","item":{"data":"new"}}}"#), at: t0)
        XCTAssertEqual(session.push?.version, 2)
        XCTAssertFalse(session.apply(.push, body: Data(#"{"version":1,"items":{}}"#.utf8), marker: marker), "older answer dropped")
        XCTAssertEqual(session.push?.items["k"]?["data"], .string("new"))
    }

    func testEventsAskForTheirResources() {
        let session = HostSession(hostID: HostID("a"))
        session.streamOpened()
        _ = session.applyStream(SSEFrame(event: "state", data: String(decoding: liveStateJSON(ts: 1, evSeq: 0), as: UTF8.self)), at: t0)
        var delivered: [String] = []
        session.onEvent = { delivered.append($0.kind) }
        func send(_ seq: Int, _ kind: String) -> HostSession.Update {
            session.applyStream(SSEFrame(event: "event", data: #"{"seq":\#(seq),"kind":"\#(kind)"}"#), at: t0)
        }
        XCTAssertEqual(send(1, "approval").forcedLoads, [.approvals])
        XCTAssertEqual(send(2, "approval-done").forcedLoads, [.approvals])
        XCTAssertEqual(send(3, "refresh").forcedLoads, [.config, .quotas, .work, .push])
        XCTAssertEqual(send(4, "reload").forcedLoads, Set(HostResource.allCases))
        XCTAssertEqual(send(5, "notify").forcedLoads, [])
        XCTAssertEqual(send(5, "notify").forcedLoads, [], "a repeat is not delivered")
        XCTAssertEqual(delivered, ["approval", "approval-done", "refresh", "reload", "notify"])
        XCTAssertEqual(session.deliveredEventCount, 5)
    }

    func testStockRestartTranscriptReplaysTheQueuedEvent() throws {
        let session = HostSession(hostID: HostID(Fixture.stockFingerprint))
        try replay("sse/stock-0.10.19-live.sse", into: session)
        XCTAssertEqual(session.sequencer.evSeq, 5)
        // The agent restarts; a notification is queued before this device reconnects. The new stream reports
        // evSeq 1 but never sends that event (it only sends events emitted after it connected).
        let updates = try replay("sse/stock-0.10.19-after-restart.sse", into: session)
        XCTAssertTrue(updates.allSatisfy { $0.forcedLoads.isEmpty })
        XCTAssertTrue(session.sequencer.isReplayArmed)
        XCTAssertEqual(session.recentEvents.count, 4, "nothing new yet")
        let ticket = session.pollTicket
        XCTAssertEqual(ticket.ev, 0)
        _ = session.applyPolled(try AgentStateDecoder.decode(Fixture.data("state/stock-0.10.19-state-after-restart-ev0.json")),
                                ticket: ticket, at: t0.addingTimeInterval(60))
        XCTAssertFalse(session.sequencer.isReplayArmed)
        XCTAssertEqual(session.recentEvents.last?.data?["title"], .string("Agent restarted"))
        XCTAssertEqual(session.recentEvents.count, 5)
    }

    func testStockRestartSeenByAPollFirst() throws {
        let session = HostSession(hostID: HostID(Fixture.stockFingerprint))
        try replay("sse/stock-0.10.19-live.sse", into: session)
        // The stream is down; the poll asks for events after 5 and the restarted agent has none above 5.
        let ticket = session.pollTicket
        XCTAssertEqual(ticket, EventSequencer.PollTicket(ev: 5, isReplay: false, generation: 0))
        _ = session.applyPolled(try AgentStateDecoder.decode(Fixture.data("state/stock-0.10.19-state-after-restart-ev5.json")),
                                ticket: ticket, at: t0.addingTimeInterval(60))
        XCTAssertTrue(session.sequencer.isReplayArmed, "evSeq went from 5 to 1")
        _ = session.applyPolled(try AgentStateDecoder.decode(Fixture.data("state/stock-0.10.19-state-after-restart-ev0.json")),
                                ticket: session.pollTicket, at: t0.addingTimeInterval(61))
        XCTAssertEqual(session.recentEvents.last?.data?["title"], .string("Agent restarted"))
    }
}
