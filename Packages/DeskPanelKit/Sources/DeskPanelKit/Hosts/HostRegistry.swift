import Foundation
import Observation

/// All paired computers, each with its own `HostConnection`. There is deliberately no "current host": callers look a
/// connection up by `HostID` and act on that one, so two computers can be shown and controlled side by side.
@MainActor
@Observable
public final class HostRegistry {
    /// In pairing order.
    public private(set) var connections: [HostConnection] = []
    /// Set when the stored hosts could not be read.
    public private(set) var loadError: String?
    /// Whether connections should be polling (the app is in the foreground).
    public private(set) var isActive = false

    @ObservationIgnored private let store: any CredentialStore
    @ObservationIgnored private let makeTransport: TransportFactory
    @ObservationIgnored private let makeCableLink: CableLinkFactory?
    @ObservationIgnored private let identity: ClientIdentity
    @ObservationIgnored private let policy: RetryPolicy
    @ObservationIgnored private let thresholds: HealthThresholds
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void

    public init(
        store: any CredentialStore,
        makeTransport: @escaping TransportFactory,
        makeCableLink: CableLinkFactory? = nil,
        identity: ClientIdentity,
        policy: RetryPolicy = .standard,
        thresholds: HealthThresholds = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep
    ) {
        self.store = store
        self.makeTransport = makeTransport
        self.makeCableLink = makeCableLink
        self.identity = identity
        self.policy = policy
        self.thresholds = thresholds
        self.now = now
        self.sleep = sleep
    }

    public var hostIDs: [HostID] { connections.map(\.id) }

    public func connection(for id: HostID) -> HostConnection? {
        connections.first { $0.id == id }
    }

    /// The hosts whose agent holds an authenticated USB pipe to this phone, in pairing order. The cable wins: when
    /// nothing else was chosen, the app shows one of these first.
    public var cableConnectedIDs: [HostID] {
        connections.filter(\.isCableConnected).map(\.id)
    }

    /// Reads the stored hosts and creates one connection for each.
    public func load() {
        connections.forEach { $0.invalidate() }
        do {
            connections = try store.loadAll().map(makeConnection)
            loadError = nil
        } catch {
            connections = []
            loadError = "The paired computers could not be read from the Keychain (\(error))."
        }
        if isActive { connections.forEach { $0.start() } }
    }

    /// Stores a newly paired host. Pairing the same computer again (same certificate) replaces its record and its
    /// connection; other hosts are untouched.
    @discardableResult
    public func add(_ credentials: HostCredentials) throws -> HostConnection {
        try store.save(credentials)
        let connection = makeConnection(credentials)
        if let index = connections.firstIndex(where: { $0.id == credentials.id }) {
            connections[index].invalidate()
            connections[index] = connection
        } else {
            connections.append(connection)
        }
        if isActive { connection.start() }
        return connection
    }

    /// Forgets one host: deletes its Keychain item and ends its connection.
    public func remove(_ id: HostID) throws {
        try store.delete(id)
        if let index = connections.firstIndex(where: { $0.id == id }) {
            connections[index].invalidate()
            connections.remove(at: index)
        }
    }

    /// Starts or stops every host's polling (scene phase).
    public func setActive(_ active: Bool) {
        isActive = active
        for connection in connections {
            if active { connection.start() } else { connection.stop() }
        }
    }

    private func makeConnection(_ credentials: HostCredentials) -> HostConnection {
        HostConnection(
            credentials: credentials,
            makeTransport: makeTransport,
            makeCableLink: makeCableLink,
            identity: identity,
            policy: policy,
            thresholds: thresholds,
            now: now,
            sleep: sleep
        )
    }
}
