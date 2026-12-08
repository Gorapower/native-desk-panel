import XCTest
@testable import DeskPanelKit

private func st(_ ts: Int64, evSeq: Int64, _ events: [PanelEvent] = []) -> AgentState {
    AgentState(ts: ts, evSeq: evSeq, events: events)
}

private func ev(_ seq: Int64, _ kind: String = "notify") -> PanelEvent {
    PanelEvent(seq: seq, kind: kind)
}

final class EventSequencerTests: XCTestCase {
    func testStreamAndPollDeliverEachEventOnce() {
        var s = EventSequencer()
        s.streamOpened()
        XCTAssertEqual(s.applyStreamed(st(1_000, evSeq: 0)).delivered, [])
        XCTAssertEqual(s.applyStreamed(ev(1)).map(\.seq), [1])
        let ticket = s.pollTicket()
        XCTAssertEqual(ticket, EventSequencer.PollTicket(ev: 0, isReplay: false, generation: 0))
        let outcome = s.applyPolled(st(1_001, evSeq: 2, [ev(1), ev(2)]), ticket: ticket)
        XCTAssertEqual(outcome.delivered.map(\.seq), [2], "seq 1 came through the stream already")
        XCTAssertEqual(s.pollTicket().ev, 2)
    }

    func testStreamEventsBeforeTheFirstStateWaitForIt() {
        var s = EventSequencer()
        s.streamOpened()
        XCTAssertEqual(s.applyStreamed(ev(6)), [], "held until the connection's first state")
        XCTAssertEqual(s.applyStreamed(ev(7)), [])
        let outcome = s.applyStreamed(st(1_000, evSeq: 7))
        XCTAssertEqual(outcome.delivered.map(\.seq), [6, 7])
        XCTAssertEqual(s.applyStreamed(ev(8)).map(\.seq), [8], "live after the first state")
    }

    func testRestartArmsAReplayWhoseBacklogComesBeforeHeldLiveEvents() {
        var s = EventSequencer()
        s.streamOpened()
        _ = s.applyStreamed(st(1_000, evSeq: 5))
        // The agent restarts; the new stream's first state counts from 1 again.
        s.streamOpened()
        let restart = s.applyStreamed(st(5_000, evSeq: 1))
        XCTAssertTrue(restart.restarted)
        XCTAssertTrue(s.isReplayArmed)
        XCTAssertEqual(s.generation, 1)
        // A live event of the new run arrives before the replay: held, so the backlog goes first.
        XCTAssertEqual(s.applyStreamed(ev(2)), [])
        let ticket = s.pollTicket()
        XCTAssertEqual(ticket, EventSequencer.PollTicket(ev: 0, isReplay: true, generation: 1))
        let replay = s.applyPolled(st(5_100, evSeq: 2, [ev(1), ev(2)]), ticket: ticket)
        XCTAssertEqual(replay.delivered.map(\.seq), [1, 2], "in seq order, each once")
        XCTAssertFalse(s.isReplayArmed)
        XCTAssertEqual(s.pollTicket().ev, 2)
    }

    func testAFailedReplayStaysArmed() {
        var s = EventSequencer()
        _ = s.applyPolled(st(1_000, evSeq: 9), ticket: s.pollTicket())
        _ = s.applyPolled(st(2_000, evSeq: 0), ticket: s.pollTicket())
        XCTAssertTrue(s.isReplayArmed)
        let first = s.pollTicket()
        // The request fails: nothing is applied.
        XCTAssertTrue(s.isReplayArmed)
        XCTAssertEqual(s.pollTicket(), first, "the next poll asks for the same replay")
        let outcome = s.applyPolled(st(2_100, evSeq: 1, [ev(1)]), ticket: s.pollTicket())
        XCTAssertEqual(outcome.delivered.map(\.seq), [1])
        XCTAssertFalse(s.isReplayArmed)
    }

    func testAnAnswerToAnOlderReplayDoesNotDisarmANewerOne() {
        var s = EventSequencer()
        _ = s.applyStreamed(st(1_000, evSeq: 5))
        _ = s.applyStreamed(st(2_000, evSeq: 3)) // restart 1
        let older = s.pollTicket()
        XCTAssertEqual(older.generation, 1)
        _ = s.applyStreamed(st(3_000, evSeq: 1)) // restart 2 while that replay is out
        XCTAssertEqual(s.generation, 2)
        let late = s.applyPolled(st(3_100, evSeq: 1, [ev(1)]), ticket: older)
        XCTAssertTrue(late.isFresh)
        XCTAssertEqual(late.delivered, [], "held: the current replay has not applied yet")
        XCTAssertTrue(s.isReplayArmed)
        let current = s.applyPolled(st(3_200, evSeq: 1, [ev(1)]), ticket: s.pollTicket())
        XCTAssertEqual(current.delivered.map(\.seq), [1])
        XCTAssertFalse(s.isReplayArmed)
    }

    func testAReplayAnswerOvertakenByStreamedStatesStillDeliversItsBacklog() {
        var s = EventSequencer()
        _ = s.applyStreamed(st(1_000, evSeq: 4))
        _ = s.applyStreamed(st(2_000, evSeq: 0))
        let ticket = s.pollTicket()
        _ = s.applyStreamed(st(3_000, evSeq: 0)) // a newer state arrives while the replay is out
        let outcome = s.applyPolled(st(2_500, evSeq: 1, [ev(1)]), ticket: ticket)
        XCTAssertFalse(outcome.isFresh, "the older state is not shown")
        XCTAssertTrue(outcome.isAccepted)
        XCTAssertEqual(outcome.delivered.map(\.seq), [1])
        XCTAssertFalse(s.isReplayArmed)
    }

    func testOverflowKeepsTheReplayArmedUntilAnAnswerCoversIt() {
        var s = EventSequencer()
        s.streamOpened()
        _ = s.applyStreamed(st(1_000, evSeq: 50))
        _ = s.applyStreamed(st(2_000, evSeq: 1)) // restart
        for seq in Int64(2)...106 { XCTAssertEqual(s.applyStreamed(ev(seq)), []) }
        XCTAssertEqual(s.heldEvents.count, EventSequencer.holdCapacity)
        XCTAssertEqual(s.droppedThrough, 6, "2…6 fell out of the hold buffer")
        // This answer was made before the dropped events existed: it cannot cover them.
        let short = s.applyPolled(st(2_100, evSeq: 1, [ev(1)]), ticket: s.pollTicket())
        XCTAssertEqual(short.delivered, [])
        XCTAssertTrue(s.isReplayArmed)
        XCTAssertEqual(s.droppedThrough, 6, "the replay's own event is held without pushing out another")
        // The agent keeps its last 50 events; an answer reaching past every dropped seq ends the replay.
        let full = s.applyPolled(st(2_200, evSeq: 106, (57...106).map { ev($0) }), ticket: s.pollTicket())
        XCTAssertEqual(full.delivered.map(\.seq), [1] + Array(7...106), "in order, each once")
        XCTAssertFalse(s.isReplayArmed)
        XCTAssertEqual(s.droppedThrough, 0)
    }

    func testACoveringReplayDoesNotPushOutHeldEvents() {
        var s = EventSequencer()
        _ = s.applyStreamed(st(1_000, evSeq: 50))
        _ = s.applyStreamed(st(2_000, evSeq: 1)) // restart
        for seq in Int64(2)...106 { _ = s.applyStreamed(ev(seq)) }
        XCTAssertEqual(s.droppedThrough, 6)
        // The agent drops pushed-value events first, so it may still hold the older notifications 2…6.
        let replay = s.applyPolled(st(2_100, evSeq: 106, (2...6).map { ev($0) } + (60...106).map { ev($0) }),
                                   ticket: s.pollTicket())
        XCTAssertEqual(replay.delivered.map(\.seq), Array(2...106), "nothing held is lost to the replay's own events")
        XCTAssertFalse(s.isReplayArmed)
    }

    func testASameRunReconnectCatchesUpTheGap() {
        var s = EventSequencer()
        s.streamOpened()
        _ = s.applyStreamed(st(1_000, evSeq: 5))
        // The stream drops; events 6 and 7 happen; a new stream connects and only sends what comes after.
        s.streamOpened()
        let first = s.applyStreamed(st(2_000, evSeq: 7))
        XCTAssertFalse(first.restarted)
        XCTAssertTrue(s.needsPoll, "polled although the new stream is live")
        let ticket = s.pollTicket()
        XCTAssertEqual(ticket, EventSequencer.PollTicket(ev: 5, isReplay: false, generation: 0, isCatchUp: true))
        XCTAssertEqual(s.applyStreamed(ev(8)), [], "held so the gap is delivered first")
        // The catch-up answer may be overtaken by streamed states; its events still count.
        _ = s.applyStreamed(st(3_000, evSeq: 8))
        let answer = s.applyPolled(st(2_500, evSeq: 8, [ev(6), ev(7), ev(8)]), ticket: ticket)
        XCTAssertEqual(answer.delivered.map(\.seq), [6, 7, 8], "in seq order, each once")
        XCTAssertFalse(s.needsPoll)
        XCTAssertEqual(s.pollTicket(), EventSequencer.PollTicket(ev: 8, isReplay: false, generation: 0))
        // A reconnect with nothing missed needs no catch-up.
        s.streamOpened()
        _ = s.applyStreamed(st(4_000, evSeq: 8))
        XCTAssertFalse(s.needsPoll)
    }

    func testASecondReconnectWidensThePendingCatchUp() {
        var s = EventSequencer()
        s.streamOpened()
        _ = s.applyStreamed(st(1_000, evSeq: 5))
        s.streamOpened()
        _ = s.applyStreamed(st(2_000, evSeq: 7))
        let inFlight = s.pollTicket()
        // Reconnects again before that poll answers; event 8 fell in the second gap.
        s.streamOpened()
        _ = s.applyStreamed(st(3_000, evSeq: 8))
        let early = s.applyPolled(st(2_500, evSeq: 7, [ev(6), ev(7)]), ticket: inFlight)
        XCTAssertEqual(early.delivered, [], "an answer through 7 does not cover 8")
        XCTAssertTrue(s.needsPoll)
        let late = s.applyPolled(st(3_100, evSeq: 8, [ev(6), ev(7), ev(8)]), ticket: s.pollTicket())
        XCTAssertEqual(late.delivered.map(\.seq), [6, 7, 8])
        XCTAssertFalse(s.needsPoll)
    }

    func testAShortReplayDoesNotPushOutMoreHeldEvents() {
        var s = EventSequencer()
        _ = s.applyStreamed(st(1_000, evSeq: 50))
        _ = s.applyStreamed(st(2_000, evSeq: 1)) // restart
        for seq in Int64(6)...106 { _ = s.applyStreamed(ev(seq)) }
        XCTAssertEqual(s.droppedThrough, 6)
        _ = s.applyPolled(st(2_100, evSeq: 1, [ev(1)]), ticket: s.pollTicket()) // made before 6…106: does not cover
        XCTAssertTrue(s.isReplayArmed)
        XCTAssertEqual(s.heldEvents.count, 100)
        _ = s.applyStreamed(ev(107))
        XCTAssertEqual(s.droppedThrough, 7, "only one live event pushed out, the replay's seq 1 is kept apart")
        let full = s.applyPolled(st(2_200, evSeq: 107, (58...107).map { ev($0) }), ticket: s.pollTicket())
        XCTAssertEqual(full.delivered.map(\.seq), [1] + Array(8...107))
    }

    func testALateFirstFrameFromBeforeARestartDoesNotStretchTheReplay() {
        var s = EventSequencer()
        _ = s.applyPolled(st(1_000, evSeq: 100), ticket: s.pollTicket())
        s.streamOpened() // connected to the old run at 100
        _ = s.applyPolled(st(2_000, evSeq: 1), ticket: s.pollTicket()) // a poll sees the restart first
        XCTAssertTrue(s.isReplayArmed)
        _ = s.applyStreamed(st(1_500, evSeq: 101)) // the old connection's late first frame
        XCTAssertEqual(s.applyStreamed(ev(2)), [])
        let replay = s.applyPolled(st(2_100, evSeq: 2, [ev(1), ev(2)]), ticket: s.pollTicket())
        XCTAssertEqual(replay.delivered.map(\.seq), [1, 2], "the replay completes at the new run's own evSeq")
    }

    func testAFallbackPollAnswerDuringAFetchDoesNotPushOutHeldEvents() {
        var s = EventSequencer()
        s.streamOpened()
        _ = s.applyStreamed(st(1_000, evSeq: 5))
        let fallback = s.pollTicket() // ?ev=5, sent while the stream was going quiet
        XCTAssertEqual(fallback.ev, 5)
        _ = s.applyStreamed(st(1_500, evSeq: 6))
        s.streamOpened()
        _ = s.applyStreamed(st(2_000, evSeq: 7)) // reconnected: catch-up from 6
        XCTAssertEqual(s.catchUpFrom, 6)
        for seq in Int64(8)...107 { _ = s.applyStreamed(ev(seq)) }
        XCTAssertEqual(s.droppedThrough, 0)
        _ = s.applyPolled(st(2_100, evSeq: 7, [ev(6), ev(7)]), ticket: fallback)
        XCTAssertEqual(s.droppedThrough, 0, "no held event pushed out")
        let catchUp = s.applyPolled(st(2_200, evSeq: 107, (58...107).map { ev($0) }), ticket: s.pollTicket())
        XCTAssertEqual(catchUp.delivered.map(\.seq), Array(6...107))
    }

    func testLateStatesAreNotAppliedButAClockStepIs() {
        var s = EventSequencer()
        XCTAssertTrue(s.applyStreamed(st(100_000, evSeq: 3)).isFresh)
        let late = s.applyPolled(st(99_000, evSeq: 3, [ev(3)]), ticket: s.pollTicket())
        XCTAssertFalse(late.isFresh)
        XCTAssertEqual(late.delivered, [], "a late answer's events are not taken either (the stream delivers them)")
        XCTAssertTrue(s.applyStreamed(st(80_000, evSeq: 3)).isFresh, "more than 10 s back is the computer's clock")
    }
}
