import Foundation
import Observation

/// Which paired computer one scene (window) shows: the user's own pick, and the computer actually on screen, which
/// differs from the pick only while the pick does not answer and another computer is shown instead (`Failover`).
///
/// This is navigation state of one scene, not a "current host" of the model: the registry and every connection know
/// nothing about it, and a second scene has its own picker showing another computer (phase 2). It never sends a
/// request: it reads the health that each host's own connection keeps, so a request is never resent to another
/// computer.
@MainActor
@Observable
public final class HostPicker {
    /// The computer the user chose; nil when none is chosen (the list is on screen on iPhone).
    public private(set) var pick: HostID?
    /// The computer on screen: the pick, or after a failover the computer shown in its place.
    public private(set) var shown: HostID?
    /// While another computer is shown in place of the pick: since when.
    public private(set) var failedOverAt: Date?

    @ObservationIgnored private var failover = Failover()

    public init(pick: HostID? = nil) {
        self.pick = pick
        self.shown = pick
    }

    /// Whether another computer is shown in place of the user's pick.
    public var isFailedOver: Bool { shown != nil && shown != pick }

    /// The user chose a computer (the list, the picker or the Computers widget), or none.
    public func select(_ id: HostID?) {
        pick = id
        shown = id
        failover = Failover()
        failedOverAt = nil
    }

    /// The app came back to the foreground: failures from before it was suspended do not count.
    public func resumed() {
        failover.resumed()
    }

    /// The paired computers changed. A forgotten pick is replaced by the computer on screen if that one is still
    /// paired, else by the first paired computer; a forgotten computer shown in place of the pick gives way to the pick.
    public func hostsChanged(_ ids: [HostID]) {
        if let pick, !ids.contains(pick) {
            select(shown.flatMap { ids.contains($0) ? $0 : nil } ?? ids.first)
        } else if let shown, !ids.contains(shown) {
            select(pick)
        }
    }

    /// What one paired computer looks like to the failover rules at one moment.
    public struct Status: Equatable, Sendable {
        public var id: HostID
        /// It answered recently with a state and nothing failed since (`HostConnection.isAnswering`): what a computer
        /// shown in another's place must do.
        public var answering: Bool
        /// It sent any reply recently, a refusal included (`HostConnection.isResponding`): what keeps the computer on
        /// screen from counting as silent.
        public var responding: Bool

        public init(id: HostID, answering: Bool, responding: Bool? = nil) {
            self.id = id
            self.answering = answering
            self.responding = responding ?? answering
        }
    }

    public enum Change: Equatable, Sendable {
        /// `from` answered nothing for `Failover.unreachableFor`; `to` answers and is shown instead.
        case failedOver(from: HostID, to: HostID)
        /// The user's pick answers again and is shown again.
        case returnedToPick(HostID)
    }

    /// Applies the failover rules to the paired computers' health, in pairing order. Called about once a second while
    /// the app is in the foreground. Returns the switch it made, if any.
    @discardableResult
    public func update(_ hosts: [Status], at now: Date) -> Change? {
        guard let shownID = shown, let current = hosts.first(where: { $0.id == shownID }) else { return nil }
        if current.responding {
            failover.answered()
            guard let pick, pick != shownID, failover.shouldCheckPreferred(at: now),
                  hosts.contains(where: { $0.id == pick && $0.answering }) else { return nil }
            show(pick, at: now)
            return .returnedToPick(pick)
        }
        guard hosts.count > 1, failover.failed(at: now) else { return nil }
        // The others, the user's pick first: the first that answers is shown.
        let others = hosts.filter { $0.id != shownID }
        let found = others.first { $0.id == pick && $0.answering } ?? others.first(where: \.answering)
        failover.probeFinished(found: found != nil, at: now)
        guard let found else { return nil }
        show(found.id, at: now)
        return found.id == pick ? .returnedToPick(found.id) : .failedOver(from: shownID, to: found.id)
    }

    /// Applies the rules to the registry's connections.
    @discardableResult
    public func update(in registry: HostRegistry, at now: Date) -> Change? {
        update(registry.connections.map {
            Status(id: $0.id, answering: $0.isAnswering(at: now), responding: $0.isResponding(at: now))
        }, at: now)
    }

    private func show(_ id: HostID, at now: Date) {
        shown = id
        failedOverAt = id == pick ? nil : now
        failover = Failover() // a new computer on screen starts with a clean record, as upstream's new client does
    }

    // MARK: - The Computers widget (`pcswitch`) and the picker

    /// One paired computer as the picker and the Computers widget list it.
    public struct Choice: Identifiable, Equatable, Sendable {
        public var id: HostID
        public var name: String
        public var phase: HostPhase
        /// On screen in this scene.
        public var isShown: Bool
        /// The user's own pick (differs from `isShown` only after a failover).
        public var isPick: Bool
    }

    /// The paired computers in pairing order, for the picker and the Computers widget. The widget offers switching
    /// only when there are two or more.
    public func choices(in registry: HostRegistry, at now: Date) -> [Choice] {
        registry.connections.map { connection in
            Choice(id: connection.id, name: connection.credentials.name, phase: connection.phase(at: now),
                   isShown: connection.id == shown, isPick: connection.id == pick)
        }
    }
}
