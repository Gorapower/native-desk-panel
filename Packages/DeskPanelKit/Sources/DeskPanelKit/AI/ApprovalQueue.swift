// Behavior reproduced from PhoneBox `agent/PhoneBox.Agent/ApprovalStore.cs` (Approval, Decide) and
// `android/app/src/main/assets/www/main.js` (permission prompts: renderApproval, decide, confirmGate).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// The permission prompts of one host as the phone shows them: oldest first, one card at a time ("1 of N"), with
/// the rules that keep an answer tied to the card it was given for. Pure and synchronous (no I/O, no clock of its
/// own), so every rule is unit-tested; `HostApprovals` drives it for one connection.
///
/// Rules (after the stock panel, `www/main.js` "permission prompts"):
/// - Cards are ordered by `createdAt` (then id); the oldest open card is shown.
/// - A card answered from this phone, or whose answer's outcome is unknown, never comes back from a later list and
///   is never answered again.
/// - One answer at a time per host: while a POST is out, every button is locked.
/// - Times are the agent's clock: each list's `now` gives the offset, so a phone clock that drifts neither locks a
///   card early nor keeps one the agent let go.
/// - An expired card locks at once ("asking in the terminal") and leaves 3 s later.
/// - Allow always arms after the configured countdown from when the card appeared, and not before the agent's own
///   `alwaysNotBefore`.
/// - A card is the offer `id` + `createdAt` (`Approval.key`): an agent may offer a request again under the same id
///   (OpenCode), and an arm, a send lock or an answered mark never carries over to the new offer.
/// - A card ignores taps for its first `tapGrace` seconds, so a tap meant for the card that just left (answered,
///   withdrawn or expired) never answers the one that took its place.
/// - High risk: Allow, Always and an `approve…` choice arm on the first tap and send on a second tap of the same
///   control within 5 s; a second tap under 0.4 s is a double tap and is ignored. Deny never waits.
public struct ApprovalQueue: Equatable, Sendable {
    /// Open cards, oldest first.
    public private(set) var cards: [Approval] = []
    /// Agent clock minus phone clock, seconds.
    public private(set) var offset: TimeInterval = 0
    /// The card (`key`) whose answer is on its way.
    public private(set) var sending: String?
    /// A card (`key`) whose answer the agent refused: it stays locked until a fresh list shows it is still open.
    public private(set) var refused: String?
    /// The card (`key`) on screen and when it appeared (for the Always countdown and the tap grace).
    public private(set) var shownKey: String?
    public private(set) var shownAt: Date?
    /// The armed high-risk confirm.
    public private(set) var confirm: Confirm?
    /// Seconds before Allow always can be pressed, from when the card appeared (the computer's setting, 0–60).
    public var alwaysCountdown: TimeInterval
    /// Seconds a newly shown card ignores taps.
    public var tapGrace: TimeInterval = 0.5
    /// Cards (`key`) answered from this phone (or whose answer may have arrived), newest last; at most `answeredCapacity`.
    public private(set) var answered: [String] = []

    public static let answeredCapacity = 50
    public static let confirmWindow: TimeInterval = 5
    public static let doubleTapWindow: TimeInterval = 0.4
    /// How long an expired card stays on screen, locked, before it leaves.
    public static let expiredLinger: TimeInterval = 3

    public struct Confirm: Equatable, Sendable {
        /// The card's `key`.
        public let key: String
        public let decision: ApprovalDecision
        public let armedAt: Date
    }

    /// An answer cleared to go out, once, for one card.
    public struct Ticket: Equatable, Sendable {
        public let id: String
        /// The card's `key` (id and offer time).
        public let key: String
        public let decision: ApprovalDecision
        public var path: String { decision.path(for: id) }

        public init(card: Approval, decision: ApprovalDecision) {
            id = card.id
            key = card.key
            self.decision = decision
        }
    }

    public enum TapResult: Equatable, Sendable {
        /// Send this, once.
        case send(Ticket)
        /// A high-risk control is armed: tap it again to confirm.
        case armed
        /// Nothing happens (not the card shown, locked, not offered, not armed yet, a double tap).
        case ignored
    }

    /// What became of a sent answer.
    public enum Outcome: Equatable, Sendable {
        /// The agent took it (200).
        case accepted
        /// The agent answered and did not take it (gone, expired, not this card's answer): the buttons come back.
        case refused(status: Int)
        /// It was never sent (no address): the buttons come back.
        case notSent
        /// No answer: it may have reached the agent. It is never sent again and the card leaves.
        case unknown
    }

    public init(alwaysCountdown: TimeInterval = 10) {
        self.alwaysCountdown = alwaysCountdown
    }

    /// Takes back the cards answered before the app last stopped (an answer whose outcome is unknown stays answered).
    public mutating func restore(answered keys: [String]) {
        answered = Array((keys + answered).suffix(Self.answeredCapacity))
    }

    /// The answered cards with `key` reserved: kept before a send, so an answer is never sent again even if the app
    /// stops before its outcome is known.
    public func answered(reserving key: String) -> [String] {
        Array((answered.filter { $0 != key } + [key]).suffix(Self.answeredCapacity))
    }

    /// The card on screen.
    public var head: Approval? { cards.first }

    /// The agent's clock at phone time `date`, Unix ms.
    public func agentNow(at date: Date) -> Int64 {
        Int64(((date.timeIntervalSince1970 + offset) * 1000).rounded())
    }

    /// Phone time of agent time `ms`.
    public func phoneDate(agentMs ms: Int64) -> Date {
        Date(timeIntervalSince1970: TimeInterval(ms) / 1000 - offset)
    }

    public func isExpired(_ card: Approval, at date: Date) -> Bool {
        card.expiresAt > 0 && card.expiresAt <= agentNow(at: date)
    }

    private func isGone(_ card: Approval, at date: Date) -> Bool {
        card.expiresAt > 0 && phoneDate(agentMs: card.expiresAt).addingTimeInterval(Self.expiredLinger) <= date
    }

    /// Applies a list from `GET /api/approvals` noticed at `date` (the offset to the agent's clock is taken from
    /// it). Returns true when a new card is now on screen.
    @discardableResult
    public mutating func apply(_ list: ApprovalList, receivedAt date: Date) -> Bool {
        if let now = list.now {
            offset = TimeInterval(now) / 1000 - date.timeIntervalSince1970
        }
        refused = nil // a fresh list settles whether a refused card is still open
        let held = Set(answered)
        var seen = Set<String>()
        cards = list.items.compactMap(Approval.init)
            .filter { !held.contains($0.key) && seen.insert($0.id).inserted }
            // a list sent before a card expired may still carry it: an expired card is not brought back
            .filter { card in !isExpired(card, at: date) || card.key == shownKey }
            .sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        return tick(at: date)
    }

    /// Lets expired cards leave and notes which card is on screen. Returns true when a new card is now shown.
    @discardableResult
    public mutating func tick(at date: Date) -> Bool {
        let gone = Set(cards.filter { isGone($0, at: date) && $0.key != sending }.map(\.key))
        if !gone.isEmpty { cards.removeAll { gone.contains($0.key) } }
        guard let head else {
            shownKey = nil
            shownAt = nil
            confirm = nil
            return false
        }
        guard head.key != shownKey else { return false }
        shownKey = head.key
        shownAt = date
        confirm = nil
        return true
    }

    // MARK: - The card on screen

    /// Every button of the card is locked: its answer is on its way, or it expired.
    public func isLocked(_ card: Approval, at date: Date) -> Bool {
        sending != nil || refused == card.key || isExpired(card, at: date)
    }

    /// When Allow always can be pressed on the card on screen (nil when it does not offer it).
    public func alwaysReadyAt(_ card: Approval) -> Date? {
        guard card.offersAlways else { return nil }
        let countdown = (card.key == shownKey ? shownAt : nil).map { $0.addingTimeInterval(alwaysCountdown) } ?? .distantFuture
        let agentGate = card.alwaysNotBefore > 0 ? phoneDate(agentMs: card.alwaysNotBefore) : .distantPast
        return max(countdown, agentGate)
    }

    /// Whole seconds until Allow always can be pressed (0 when it can).
    public func alwaysSecondsLeft(_ card: Approval, at date: Date) -> Int {
        guard let ready = alwaysReadyAt(card) else { return 0 }
        return max(0, Int(ready.timeIntervalSince(date).rounded(.up)))
    }

    /// The armed confirm on the card on screen, while it holds.
    public func armed(at date: Date) -> Confirm? {
        guard let confirm, confirm.key == shownKey, date.timeIntervalSince(confirm.armedAt) < Self.confirmWindow else { return nil }
        return confirm
    }

    /// Seconds left on the armed confirm.
    public func confirmSecondsLeft(at date: Date) -> Int {
        guard let confirm = armed(at: date) else { return 0 }
        return max(1, Int((Self.confirmWindow - date.timeIntervalSince(confirm.armedAt)).rounded(.up)))
    }

    /// A tap on `decision` for `drawn`, the card the button was drawn for. Only the card on screen (the same offer)
    /// is answered, only with an answer it offers, only once.
    public mutating func tap(_ decision: ApprovalDecision, on drawn: Approval, at date: Date) -> TapResult {
        guard let card = head, card.key == drawn.key, card.key == shownKey, !isLocked(card, at: date),
              !answered.contains(card.key), card.accepts(decision) else { return .ignored }
        var decision = decision
        if case let .answer(value) = decision, !card.options.contains(where: { $0.value == value }) {
            decision = .answer(ApprovalDecision.typed(value))
        }
        // a tap meant for the card that just left must not answer this one
        if let shownAt, date.timeIntervalSince(shownAt) < tapGrace { return .ignored }
        if decision == .always, let ready = alwaysReadyAt(card), ready > date { return .ignored }
        if card.needsConfirm(decision) {
            if let held = armed(at: date), held.decision == decision {
                // two taps under 0.4 s are one accidental double tap, not "tap, read, tap to confirm"
                if date.timeIntervalSince(held.armedAt) < Self.doubleTapWindow { return .ignored }
            } else {
                confirm = Confirm(key: card.key, decision: decision, armedAt: date)
                return .armed
            }
        }
        confirm = nil
        sending = card.key
        return .send(Ticket(card: card, decision: decision))
    }

    /// Records what became of `ticket`.
    public mutating func finish(_ ticket: Ticket, _ outcome: Outcome, at date: Date) {
        if sending == ticket.key { sending = nil }
        switch outcome {
        case .accepted, .unknown:
            // never shown or sent again, even if a list sent before the answer still carries it
            answered.removeAll { $0 == ticket.key }
            answered.append(ticket.key)
            if answered.count > Self.answeredCapacity { answered.removeFirst(answered.count - Self.answeredCapacity) }
            cards.removeAll { $0.key == ticket.key }
            tick(at: date)
        case .refused:
            refused = ticket.key // the agent did not take it; the next list settles whether the card is still open
        case .notSent:
            break // never left the phone
        }
    }

    /// Forgets the cards (the host was forgotten or its list is unavailable). Answered ids are kept.
    public mutating func clear() {
        cards = []
        shownKey = nil
        shownAt = nil
        confirm = nil
    }
}
