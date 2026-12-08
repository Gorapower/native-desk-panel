import Foundation
import Observation

/// The permission prompts of one paired computer and the answers sent to it. One per `HostConnection`
/// (`connection.prompts`), bound to that connection: an answer goes only to the computer whose card it was given on,
/// only for that card, once. The list itself is loaded by the connection (`GET /api/approvals` every 5 s and at once
/// on `approval` / `approval-done` events); `sync(at:)` takes each new list into the queue.
@MainActor
@Observable
public final class HostApprovals {
    public nonisolated let hostID: HostID
    public private(set) var queue: ApprovalQueue
    /// What became of the last answer, for a short note on the panel.
    public private(set) var result: Result?

    @ObservationIgnored private weak var connection: HostConnection?
    @ObservationIgnored private var appliedList: ApprovalList?
    /// The card (`key`) the last alert was for.
    @ObservationIgnored private var alertedKey: String?
    @ObservationIgnored private let send: @MainActor (String) async throws -> Data

    public struct Result: Equatable, Sendable, Identifiable {
        public let id = UUID()
        public let cardID: String
        public let decision: ApprovalDecision
        public let outcome: ApprovalQueue.Outcome
        public let message: String
        public let isError: Bool
    }

    init(connection: HostConnection) {
        hostID = connection.id
        var restored = ApprovalQueue()
        restored.restore(answered: connection.localStore.value([String].self, for: Self.answeredKey) ?? [])
        queue = restored
        self.connection = connection
        send = { [weak connection] path in
            guard let connection else { throw HostCommandError.noAddress }
            return try await connection.sendCommand(path)
        }
    }

    /// Takes the session's newest list into the queue and lets expired cards go. Returns true when a card not
    /// alerted yet is now on screen (time to alert), whether a list brought it or an answer moved the queue on.
    /// Called a few times a second while the host's panel is shown.
    @discardableResult
    public func sync(at date: Date = Date()) -> Bool {
        guard let connection else { return false }
        queue.alwaysCountdown = Self.alwaysCountdown(config: connection.session.config?.config, source: queue.head?.source)
        let list = connection.session.approvals
        var next = queue
        if let list, list != appliedList {
            appliedList = list
            next.apply(list, receivedAt: date)
        } else if connection.session.unavailable.contains(.approvals) {
            next.clear()
        } else {
            next.tick(at: date)
        }
        let head = next.head?.key
        let shown = head != nil && head != alertedKey
        alertedKey = head
        // the countdown follows the agent of the card now on screen (OpenCode and WorkBuddy count separately)
        next.alwaysCountdown = Self.alwaysCountdown(config: connection.session.config?.config, source: next.head?.source)
        if next != queue { queue = next }
        return shown
    }

    /// A tap on `decision` for `card` (the card the control was drawn for). Sends the answer once to this host when
    /// the queue clears it; returns what the tap did.
    @discardableResult
    public func answer(_ decision: ApprovalDecision, for card: Approval, at date: Date = Date()) async -> ApprovalQueue.TapResult {
        let tap = queue.tap(decision, on: card, at: date)
        guard case let .send(ticket) = tap else { return tap }
        // the latest list the host gave must still hold this very offer (it may have been withdrawn or offered again)
        let latest = connection?.session.approvals?.items.compactMap(Approval.init) ?? []
        guard latest.contains(where: { $0.key == ticket.key }) else {
            queue.finish(ticket, .notSent, at: Date())
            return .ignored
        }
        // reserved before it goes: should the app stop before the outcome is known, it is not sent again
        persist(queue.answered(reserving: ticket.key))
        let outcome: ApprovalQueue.Outcome
        do {
            _ = try await send(ticket.path)
            outcome = .accepted
        } catch let error as HostCommandError {
            switch error {
            // the agent refuses an answer it does not take with 4xx; anything else may have come after it acted
            case let .refused(status) where (400..<500).contains(status): outcome = .refused(status: status)
            case .refused: outcome = .unknown
            case .noAddress: outcome = .notSent
            case .noAnswer, .badAnswer: outcome = .unknown
            }
        } catch {
            outcome = .unknown
        }
        queue.finish(ticket, outcome, at: Date())
        persist(queue.answered) // a refused or unsent answer frees its card
        result = Self.result(for: ticket, card: card, outcome: outcome, host: connection?.credentials.name ?? L("the computer"))
        return tap
    }

    public func clearResult() { result = nil }

    /// Saves the answered cards in this host's local store, unless the connection ended meanwhile (a forgotten
    /// host's record is not written again, and a replacement connection's is not overwritten).
    private func persist(_ keys: [String]) {
        guard let connection, !connection.isInvalidated else { return }
        connection.localStore.set(keys, for: Self.answeredKey)
    }

    /// Prompts this host's latest list holds that this phone has not answered and that have not expired, read
    /// without the panel (for a notice while another computer, or none, is shown).
    public func waitingCount(at date: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Int {
        guard let connection, !connection.session.unavailable.contains(.approvals),
              let list = connection.session.approvals else { return 0 }
        let answered = Set(queue.answered)
        // the host's clock: the list's own `now` moved on by the monotonic time since it arrived, so neither a phone
        // clock that is off nor one that jumps hides a live prompt or keeps an expired one
        let elapsed = connection.session.approvalsReceivedUptime.map { max(0, uptime - $0) } ?? 0
        let now = list.now.map { $0 + Int64(elapsed * 1000) } ?? queue.agentNow(at: date)
        return list.items.compactMap(Approval.init).filter { card in
            !answered.contains(card.key) && (card.expiresAt == 0 || card.expiresAt > now)
        }.count
    }

    /// The host-local store key of the answered cards.
    static let answeredKey = "ai.approvals.answered"

    // MARK: - Settings

    /// Seconds before Allow always can be pressed: `workBuddy.alwaysCountdownSec` for WorkBuddy's cards,
    /// `opencode.alwaysCountdownSec` for the rest (default 10, 0–60).
    nonisolated static func alwaysCountdown(config: JSONValue?, source: String?) -> TimeInterval {
        let key = CodingAgent(source: source ?? "") == .workbuddy ? "workBuddy" : "opencode"
        let value = config?[key]?["alwaysCountdownSec"]?.lenientDouble ?? 10
        return min(60, max(0, value))
    }

    nonisolated static func result(for ticket: ApprovalQueue.Ticket, card: Approval, outcome: ApprovalQueue.Outcome,
                                   host: String) -> Result {
        let tool = card.tool
        let message: String
        var isError = false
        switch outcome {
        case .accepted:
            switch ticket.decision {
            case .allow: message = L("Allowed \(tool)")
            case .always: message = L("Allowed \(tool) always")
            case .deny: message = L("Denied \(tool)")
            case .skip: message = card.reply ? L("Turn ended") : L("The question is waiting at the computer")
            case let .answer(value):
                let label = card.options.first { $0.value == value }?.label ?? value
                message = L("Answered: \(label)")
            }
        case .refused:
            message = L("Not taken: the prompt was already answered or is no longer waiting")
            isError = true
        case .notSent:
            message = L("Not sent: no address for \(host)")
            isError = true
        case .unknown:
            message = L("No reply from \(host). The answer is not sent again; if it did not arrive, the terminal asks.")
            isError = true
        }
        return Result(cardID: ticket.id, decision: ticket.decision, outcome: outcome, message: message, isError: isError)
    }
}

/// The approval sound and vibration settings from a host's `config.display`.
public struct ApprovalAlertSettings: Equatable, Sendable {
    /// `display.approvalSound` (default off).
    public var sound: Bool
    /// `display.approvalTone` (default "beeps").
    public var tone: String?
    /// `display.finishSoundVolume` (default 70).
    public var volume: Int
    /// `display.vibrate` (default on).
    public var vibrate: Bool

    public init(config: JSONValue?) {
        let display = config?["display"] ?? .null
        sound = display["approvalSound"]?.boolValue == true
        tone = display["approvalTone"]?.stringValue
        volume = display["finishSoundVolume"]?.lenientInt ?? 70
        vibrate = display["vibrate"]?.boolValue != false
    }

    /// The approval card's vibration (the stock panel's `0,120,80,120,80,240`).
    public static let vibration = VibrationPattern("0,120,80,120,80,240")!
}
