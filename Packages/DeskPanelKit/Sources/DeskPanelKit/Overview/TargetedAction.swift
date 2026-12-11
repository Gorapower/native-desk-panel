import Foundation
import Observation

/// A computer an overview action is aimed at: the deck command host plus what the card shows about it.
/// `HostConnection` is the only conformance in the app; tests use fakes.
@MainActor
public protocol TargetedHost: DeckHost {
    /// The name the card and the confirmation show.
    var displayName: String { get }
    func phase(at date: Date) -> HostPhase
}

extension HostConnection: TargetedHost {
    public var displayName: String { credentials.name }
}

/// One action of the overview, bound to the computer the user chose and to the shortcut id: both are fixed when the
/// button is made, and the runner refuses an action that names another computer than its own.
public struct TargetedAction: Hashable, Sendable, Identifiable {
    public let hostID: HostID
    public let shortcutID: String

    public init(hostID: HostID, shortcutID: String) {
        self.hostID = hostID
        self.shortcutID = shortcutID
    }

    public var id: String { hostID.rawValue + "/" + shortcutID }

    /// What is sent: `POST /api/run/{id}`, once.
    public var run: ShortcutRun { .tap(id: shortcutID) }
}

/// What came of one targeted action.
public enum TargetedActionResult: Equatable, Sendable {
    /// The computer ran it.
    case ran
    /// Nothing was sent.
    case notSent(NotSentReason)
    /// The computer answered and did not run it.
    case refused(ShortcutRunError)
    /// The request got no answer: it may have run on that computer (and only there); it is not sent again.
    case noAnswer

    public enum NotSentReason: Equatable, Sendable {
        /// The computer is offline or has not answered yet since the app started.
        case offline
        /// The computer refuses this phone's key (pair it again).
        case unauthorized
        /// The same action on this computer is still waiting for its answer.
        case busy
        /// The action names another computer than the runner's (never sent elsewhere).
        case wrongComputer
        /// No address is stored for this computer.
        case noAddress
    }
}

/// Runs overview actions on one computer. Made for one host and bound to it: it has no way to reach another, and an
/// action is sent at most once, to that host only. A computer that is offline, still connecting or refusing this phone
/// gets nothing, and the card says so for that computer; there is no failover, redirect or retry to another computer.
/// A host keeps one (`HostConnection.actions`).
@MainActor
@Observable
public final class TargetedActionRunner {
    public nonisolated let hostID: HostID
    /// Weak: the host owns its runner.
    @ObservationIgnored private weak var host: (any TargetedHost)?
    @ObservationIgnored private let now: @Sendable () -> Date

    /// The last outcome per shortcut id, for the card's feedback line.
    public private(set) var feedback: [String: Feedback] = [:]

    public struct Feedback: Equatable, Sendable {
        public var state: State
        /// The computer it was meant for, by name at the time of the tap.
        public var computer: String
        public var at: Date

        public enum State: Equatable, Sendable {
            case sending
            case done
            case failed(TargetedActionResult)
        }

        /// The sentence the card shows, naming the computer.
        public var message: String {
            switch state {
            case .sending: return L("Sending to \(computer)…")
            case .done: return L("Done on \(computer)")
            case let .failed(result): return Self.describe(result, computer: computer)
            }
        }

        public var isError: Bool {
            if case .failed = state { return true }
            return false
        }

        static func describe(_ result: TargetedActionResult, computer: String) -> String {
            switch result {
            case .ran: return L("Done on \(computer)")
            case .notSent(.offline): return L("\(computer) is not answering. Nothing was sent.")
            case .notSent(.unauthorized): return L("\(computer) refuses this phone. Nothing was sent; pair it again.")
            case .notSent(.busy): return L("Still waiting for \(computer).")
            case .notSent(.wrongComputer): return L("Not sent: this action belongs to another computer.")
            case .notSent(.noAddress): return L("No address for \(computer). Nothing was sent.")
            case .noAnswer: return L("No answer from \(computer). It may still have run there.")
            case let .refused(error): return L("\(computer): \(error.message)")
            }
        }
    }

    /// How long the card keeps showing a success; failures stay until the next tap or `failureShownFor`.
    public static let doneShownFor: TimeInterval = 8
    public static let failureShownFor: TimeInterval = 15

    public init(host: any TargetedHost, now: @escaping @Sendable () -> Date = { Date() }) {
        self.host = host
        self.hostID = host.id
        self.now = now
    }

    /// Whether an action is sent to a computer in `phase`: not while it is offline, refusing this phone or without a
    /// first answer. A stale computer still answers requests, so it gets the action and its outcome is shown.
    public nonisolated static func mayRun(in phase: HostPhase) -> Bool {
        switch phase {
        case .online, .stale: return true
        case .offline, .connecting, .unauthorized: return false
        }
    }

    /// The feedback to show for `shortcutID` at `date`, or nil once it has been shown long enough.
    public func visibleFeedback(for shortcutID: String, at date: Date) -> Feedback? {
        guard let feedback = feedback[shortcutID] else { return nil }
        switch feedback.state {
        case .sending: return feedback
        case .done: return date.timeIntervalSince(feedback.at) < Self.doneShownFor ? feedback : nil
        case .failed: return date.timeIntervalSince(feedback.at) < Self.failureShownFor ? feedback : nil
        }
    }

    /// Runs `action` on this runner's computer, once. Returns what came of it; the same is kept in `feedback`.
    @discardableResult
    public func run(_ action: TargetedAction) async -> TargetedActionResult {
        guard let host else { return .notSent(.noAddress) } // the computer was forgotten
        let computer = host.displayName
        guard action.hostID == hostID else {
            // never reached from the UI (each card makes its actions with its own host); kept as a hard stop
            return .notSent(.wrongComputer)
        }
        if case .sending = feedback[action.shortcutID]?.state { return .notSent(.busy) }
        let phase = host.phase(at: now())
        guard Self.mayRun(in: phase) else {
            let result: TargetedActionResult = .notSent(phase == .unauthorized ? .unauthorized : .offline)
            feedback[action.shortcutID] = Feedback(state: .failed(result), computer: computer, at: now())
            return result
        }
        feedback[action.shortcutID] = Feedback(state: .sending, computer: computer, at: now())
        let result: TargetedActionResult
        do {
            try await DeckClient(host: host).run(action.run)
            result = .ran
        } catch let error as ShortcutRunError {
            switch error {
            case .unknownOutcome: result = .noAnswer
            case .notSent: result = .notSent(.noAddress)
            default: result = .refused(error)
            }
        } catch {
            result = .noAnswer
        }
        feedback[action.shortcutID] = Feedback(state: result == .ran ? .done : .failed(result), computer: computer,
                                               at: now())
        return result
    }
}
