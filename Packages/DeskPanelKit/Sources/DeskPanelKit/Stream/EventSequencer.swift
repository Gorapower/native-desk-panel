// Adapted from PhoneBox (https://github.com/ersinkoc/phonebox), android/app/src/main/assets/www/main.js
// (evSeq, evReplay, evGen, evSeen, evQueue, evDrop, evPre, applyState, poll, onAgentStream).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: a value type with explicit poll tickets; a replay stays armed until an applied answer covers every
// overflowed sequence number, not just the next one.

import Foundation

/// Orders and deduplicates one host's events across the stream, the polls and agent restarts. Pure and synchronous:
/// `HostSession` feeds it what arrives and dispatches what it returns.
///
/// Rules (agent-compatibility.md › Reading state):
/// - Events are delivered once per agent run, by `seq`; the stream and a poll may both carry one.
/// - Stream events that arrive before the first `state` of a connection are held until that state is applied.
/// - A fresh state whose `evSeq` is lower than the last one means the agent restarted: forget what was seen and arm
///   a `?ev=0` replay. While armed, the replay is polled even if a new stream is live (that stream only carries
///   events emitted after it connected), and live events are held so the backlog is delivered first, in `seq` order.
/// - The replay disarms only when an applied answer to the current replay covers every event that overflowed the
///   hold buffer. A failed request, an answer to an older replay (another restart armed a newer one), or an answer
///   that ends below an overflowed `seq` keeps it armed. The current replay's own events are never pushed out of
///   the hold buffer: they are the backlog.
/// - A stream that reconnects within the same run only carries events emitted after it connected. When its first
///   state reports a higher `evSeq` than before the reconnect, one catch-up poll (`?ev=<old evSeq>`) fetches the
///   events of the gap, even while the new stream is live.
/// - A state whose `ts` is older than the newest applied one (a late answer) is not applied; a step back of more
///   than 10 s is taken as the computer's clock moving and is applied.
public struct EventSequencer: Sendable {
    /// What one poll should ask for, captured when the request is made.
    public struct PollTicket: Equatable, Sendable {
        /// The `ev` query value: `0` for a replay, the last `evSeq` otherwise, nil before the first state.
        public var ev: Int64?
        public var isReplay: Bool
        public var generation: Int
        /// A catch-up after a same-run reconnect (`ev` is the cursor from before the reconnect).
        public var isCatchUp = false
    }

    /// The result of offering one state.
    public struct StateOutcome: Equatable, Sendable {
        /// The state is the newest one: show it.
        public var isFresh: Bool
        /// Fresh, or the answer to the current replay (whose events count even when streamed states overtook it).
        public var isAccepted: Bool
        /// This state revealed an agent restart.
        public var restarted: Bool
        /// Events to dispatch now, in order.
        public var delivered: [PanelEvent]
    }

    public static let seenCapacity = 400
    public static let holdCapacity = 100
    public static let clockStepTolerance: Int64 = 10_000

    /// The highest event sequence number the agent reported in this run.
    public private(set) var evSeq: Int64?
    /// A `?ev=0` replay is wanted.
    public private(set) var isReplayArmed = false
    /// Advances each time a restart arms a replay, so an answer to an older replay cannot disarm a newer one.
    public private(set) var generation = 0
    /// The highest `seq` pushed out of the full hold buffer since the replay was armed (0 = none).
    public private(set) var droppedThrough: Int64 = 0
    /// Set when a reconnected stream skipped events: the `ev` of the catch-up poll that is still wanted.
    public private(set) var catchUpFrom: Int64?
    /// `evSeq` when the current stream connection opened, until its first state.
    private var cursorAtOpen: Int64?

    private var newestTs: Int64 = 0
    private var seen = Set<Int64>()
    private var seenOrder: [Int64] = []
    private var held: [PanelEvent] = []
    /// Stream events before the first state of the current connection; nil once that state arrived.
    private var preState: [PanelEvent]?

    public init() {}

    /// Events held for a replay, in arrival order (for tests and diagnostics).
    public var heldEvents: [PanelEvent] { held }

    // MARK: - Polling

    /// Whether a poll is wanted even while a stream is live (a replay or a catch-up is pending).
    public var needsPoll: Bool { isReplayArmed || catchUpFrom != nil }

    public func pollTicket() -> PollTicket {
        if isReplayArmed { return PollTicket(ev: 0, isReplay: true, generation: generation) }
        if let catchUpFrom { return PollTicket(ev: catchUpFrom, isReplay: false, generation: generation, isCatchUp: true) }
        return PollTicket(ev: evSeq, isReplay: false, generation: generation)
    }

    /// Applies the answer to a poll made with `ticket`.
    public mutating func applyPolled(_ state: AgentState, ticket: PollTicket) -> StateOutcome {
        let isCurrentCatchUp = ticket.isCatchUp && ticket.generation == generation && catchUpFrom == ticket.ev
        var outcome = apply(state, replayGeneration: ticket.isReplay ? ticket.generation : nil,
                            takeEvents: isCurrentCatchUp)
        if isCurrentCatchUp, ticket.generation == generation { catchUpFrom = nil }
        if outcome.isAccepted, ticket.isReplay, ticket.generation == generation, isReplayArmed {
            if let answerSeq = state.evSeq, answerSeq < droppedThrough {
                // Overflowed events are newer than this answer: stay armed, the next pass gets them.
            } else {
                isReplayArmed = false
                droppedThrough = 0
                outcome.delivered += drain()
            }
        }
        return outcome
    }

    // MARK: - Stream

    /// A stream connection opened: hold its events until its first state.
    public mutating func streamOpened() {
        preState = []
        cursorAtOpen = evSeq
    }

    public mutating func applyStreamed(_ state: AgentState) -> StateOutcome {
        var outcome = apply(state, replayGeneration: nil)
        if let pending = preState {
            preState = nil
            if !isReplayArmed, let before = cursorAtOpen, let now = state.evSeq, now > before {
                catchUpFrom = min(catchUpFrom ?? before, before)
            }
            cursorAtOpen = nil
            for event in pending { offer(event, into: &outcome.delivered) }
        }
        return outcome
    }

    public mutating func applyStreamed(_ event: PanelEvent) -> [PanelEvent] {
        if preState != nil {
            preState!.append(event)
            if preState!.count > Self.holdCapacity { preState!.removeFirst() }
            return []
        }
        var out: [PanelEvent] = []
        offer(event, into: &out)
        return out
    }

    // MARK: - Core

    private mutating func apply(_ state: AgentState, replayGeneration: Int?, takeEvents: Bool = false) -> StateOutcome {
        let isFresh: Bool
        if let ts = state.ts {
            isFresh = ts >= newestTs || newestTs - ts > Self.clockStepTolerance
        } else {
            isFresh = true
        }
        var restarted = false
        if isFresh {
            if let ts = state.ts { newestTs = ts }
            if let old = evSeq, let new = state.evSeq, new < old {
                // The agent restarted and counts from 0 again: forget this run's events and replay its backlog.
                seen.removeAll()
                seenOrder.removeAll()
                held.removeAll()
                droppedThrough = 0
                isReplayArmed = true
                generation += 1
                evSeq = 0
                catchUpFrom = nil // the replay fetches everything
                restarted = true
            }
        }
        // Read after a restart may have bumped it: an answer to an older replay is not the current one.
        let isCurrentReplay = replayGeneration != nil && replayGeneration == generation
        var delivered: [PanelEvent] = []
        if isFresh || isCurrentReplay || takeEvents {
            // The current replay's events are the backlog: they are held whole, never pushed out.
            for event in state.events { offer(event, into: &delivered, capped: !isCurrentReplay) }
        }
        if isFresh { evSeq = max(evSeq ?? 0, state.evSeq ?? 0) }
        return StateOutcome(isFresh: isFresh, isAccepted: isFresh || isCurrentReplay, restarted: restarted,
                            delivered: delivered)
    }

    private mutating func offer(_ event: PanelEvent, into out: inout [PanelEvent], capped: Bool = true) {
        guard !seen.contains(event.seq) else { return }
        if isReplayArmed {
            if !held.contains(where: { $0.seq == event.seq }) { held.append(event) }
            while capped, held.count > Self.holdCapacity {
                droppedThrough = max(droppedThrough, held.removeFirst().seq)
            }
        } else {
            mark(event.seq)
            out.append(event)
        }
    }

    private mutating func drain() -> [PanelEvent] {
        var out: [PanelEvent] = []
        for event in held.sorted(by: { $0.seq < $1.seq }) where !seen.contains(event.seq) {
            mark(event.seq)
            out.append(event)
        }
        held.removeAll()
        return out
    }

    private mutating func mark(_ seq: Int64) {
        guard seen.insert(seq).inserted else { return }
        seenOrder.append(seq)
        if seenOrder.count > Self.seenCapacity {
            seen.remove(seenOrder.removeFirst())
        }
    }
}
