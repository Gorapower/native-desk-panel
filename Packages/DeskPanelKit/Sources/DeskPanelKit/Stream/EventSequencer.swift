// Adapted from PhoneBox (https://github.com/ersinkoc/phonebox), android/app/src/main/assets/www/main.js
// (evSeq, evReplay, evGen, evSeen, evQueue, evDrop, evPre, applyState, poll, onAgentStream).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: a value type with explicit poll tickets; the replay's own answers are kept apart from the capped buffer of
// held live events and merged when it completes; it completes only when an answer covers every overflowed sequence
// number; a same-run stream reconnect fetches the events of the gap the same way (catch-up).

import Foundation

/// Orders and deduplicates one host's events across the stream, the polls and agent restarts. Pure and synchronous:
/// `HostSession` feeds it what arrives and dispatches what it returns.
///
/// Rules (agent-compatibility.md › Reading state):
/// - Events are delivered once per agent run, by `seq`; the stream and a poll may both carry one.
/// - Stream events that arrive before the first `state` of a connection are held until that state is applied.
/// - Some events only come through a poll, which is then wanted even while a stream is live (a *backlog fetch*):
///   - after an agent restart (a fresh state whose `evSeq` is lower than before) a `?ev=0` **replay**: a new
///     stream only carries events emitted after it connected, so the ones queued before arrive only this way;
///   - after a stream reconnect within the same run whose first state reports a higher `evSeq` than before, a
///     **catch-up** `?ev=<evSeq before the reconnect>` for the events of the gap.
/// - While a fetch is pending, live events are held (at most `holdCapacity`; the oldest are pushed out) and the
///   fetch's own answers are kept apart. The fetch completes when an answer to it reaches both the `evSeq` it must
///   cover and every `seq` pushed out of the hold buffer; then the backlog and the held events are delivered
///   together in `seq` order. A failed request, an answer to an older fetch (a restart started a newer one), or an
///   answer that ends too early keeps it pending.
/// - A state whose `ts` is older than the newest applied one (a late answer) is not applied; a step back of more
///   than 10 s is taken as the computer's clock moving and is applied. An answer to the pending fetch still
///   contributes its events.
public struct EventSequencer: Sendable {
    /// What one poll should ask for, captured when the request is made.
    public struct PollTicket: Equatable, Sendable {
        /// The `ev` query value: `0` for a replay, the cursor before a reconnect for a catch-up, the last `evSeq`
        /// otherwise, nil before the first state.
        public var ev: Int64?
        public var isReplay: Bool
        public var generation: Int
        public var isCatchUp = false
    }

    /// The result of offering one state.
    public struct StateOutcome: Equatable, Sendable {
        /// The state is the newest one: show it.
        public var isFresh: Bool
        /// Fresh, or an answer to the pending fetch (whose events count even when streamed states overtook it).
        public var isAccepted: Bool
        /// This state revealed an agent restart.
        public var restarted: Bool
        /// Events to dispatch now, in order.
        public var delivered: [PanelEvent]
    }

    private struct Fetch: Equatable, Sendable {
        var isReplay: Bool
        /// The `ev` it asks with.
        var from: Int64
        /// An answer must reach at least this `evSeq`.
        var through: Int64
    }

    public static let seenCapacity = 400
    public static let holdCapacity = 100
    public static let clockStepTolerance: Int64 = 10_000

    /// The highest event sequence number the agent reported in this run.
    public private(set) var evSeq: Int64?
    /// Advances each time a restart starts a replay, so an answer to an older fetch cannot complete a newer one.
    public private(set) var generation = 0
    /// The highest `seq` pushed out of the full hold buffer while the fetch is pending (0 = none).
    public private(set) var droppedThrough: Int64 = 0

    private var pending: Fetch?
    private var newestTs: Int64 = 0
    private var seen = Set<Int64>()
    private var seenOrder: [Int64] = []
    /// Live events held while a fetch is pending (capped).
    private var held: [PanelEvent] = []
    /// Events from answers to the pending fetch (bounded by the agent's own queue of 50).
    private var backlog: [PanelEvent] = []
    /// Stream events before the first state of the current connection; nil once that state arrived.
    private var preState: [PanelEvent]?
    /// `evSeq` and `generation` when the current stream connection opened, until its first state.
    private var cursorAtOpen: (evSeq: Int64, generation: Int)?

    public init() {}

    /// A `?ev=0` replay is pending.
    public var isReplayArmed: Bool { pending?.isReplay == true }
    /// The `ev` of a pending catch-up after a same-run reconnect.
    public var catchUpFrom: Int64? { pending.flatMap { $0.isReplay ? nil : $0.from } }
    /// A poll is wanted even while a stream is live.
    public var needsPoll: Bool { pending != nil }
    /// Live events held for the pending fetch, in arrival order (for tests and diagnostics).
    public var heldEvents: [PanelEvent] { held }

    // MARK: - Polling

    public func pollTicket() -> PollTicket {
        if let pending {
            return PollTicket(ev: pending.from, isReplay: pending.isReplay, generation: generation, isCatchUp: !pending.isReplay)
        }
        return PollTicket(ev: evSeq, isReplay: false, generation: generation)
    }

    /// Applies the answer to a poll made with `ticket`.
    public mutating func applyPolled(_ state: AgentState, ticket: PollTicket) -> StateOutcome {
        let answersPending = pending.map { ticket.isReplay == $0.isReplay && ticket.ev == $0.from && ticket.generation == generation } ?? false
        let generationBefore = generation
        var outcome = apply(state, answersPending: answersPending, fromPoll: true)
        if answersPending, generation == generationBefore, let fetch = pending {
            let reached = state.evSeq ?? 0
            if reached >= fetch.through, reached >= droppedThrough {
                pending = nil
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
        cursorAtOpen = evSeq.map { ($0, generation) }
    }

    public mutating func applyStreamed(_ state: AgentState) -> StateOutcome {
        var outcome = apply(state, answersPending: false, fromPoll: false)
        if let pending = preState {
            preState = nil
            // Only a fresh state of the same run as the cursor says what the gap was (a late frame of a connection
            // opened before a restart must not stretch the new run's fetch).
            if outcome.isFresh, !outcome.restarted, let (before, run) = cursorAtOpen, run == generation,
               let now = state.evSeq, now > before {
                // Events between the connections came through neither: fetch them, or widen the pending fetch.
                if var fetch = self.pending {
                    fetch.through = max(fetch.through, now)
                    self.pending = fetch
                } else {
                    self.pending = Fetch(isReplay: false, from: before, through: now)
                }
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

    private mutating func apply(_ state: AgentState, answersPending: Bool, fromPoll: Bool) -> StateOutcome {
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
                backlog.removeAll()
                droppedThrough = 0
                pending = Fetch(isReplay: true, from: 0, through: new)
                generation += 1
                evSeq = 0
                restarted = true
            }
        }
        let isCurrent = answersPending && !restarted
        var delivered: [PanelEvent] = []
        // While a fetch is pending, polled events of this run join its backlog: they must not push held live events
        // out of the capped buffer.
        if isCurrent || (fromPoll && isFresh && pending != nil) {
            for event in state.events where !seen.contains(event.seq) && !backlog.contains(where: { $0.seq == event.seq }) {
                backlog.append(event)
            }
        } else if isFresh {
            for event in state.events { offer(event, into: &delivered) }
        }
        if isFresh { evSeq = max(evSeq ?? 0, state.evSeq ?? 0) }
        return StateOutcome(isFresh: isFresh, isAccepted: isFresh || isCurrent, restarted: restarted, delivered: delivered)
    }

    private mutating func offer(_ event: PanelEvent, into out: inout [PanelEvent]) {
        guard !seen.contains(event.seq) else { return }
        if pending != nil {
            if !held.contains(where: { $0.seq == event.seq }) { held.append(event) }
            if held.count > Self.holdCapacity {
                droppedThrough = max(droppedThrough, held.removeFirst().seq)
            }
        } else {
            mark(event.seq)
            out.append(event)
        }
    }

    /// The backlog and the held events together, in `seq` order, each once.
    private mutating func drain() -> [PanelEvent] {
        var out: [PanelEvent] = []
        for event in (backlog + held).sorted(by: { $0.seq < $1.seq }) where !seen.contains(event.seq) {
            mark(event.seq)
            out.append(event)
        }
        backlog.removeAll()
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
