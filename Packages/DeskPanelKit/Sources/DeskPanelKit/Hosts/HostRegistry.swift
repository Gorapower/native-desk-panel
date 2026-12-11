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
    /// The search of this device's network for computers that moved (one search at a time for the whole app).
    public let addressSearch: AddressSearch

    @ObservationIgnored private let store: any CredentialStore
    @ObservationIgnored private let makeTransport: TransportFactory
    @ObservationIgnored private let makeCableLink: CableLinkFactory?
    @ObservationIgnored private let identity: ClientIdentity
    @ObservationIgnored private let policy: RetryPolicy
    @ObservationIgnored private let thresholds: HealthThresholds
    @ObservationIgnored private let clipboard: (any ClipboardWriter)?
    @ObservationIgnored private let bridgePreferences: (any BridgePreferences)?
    @ObservationIgnored private let phoneDevice: (any PhoneDevice)?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private let localState: any HostLocalStateBackend
    @ObservationIgnored private var lastSearched: HostID?

    public init(
        store: any CredentialStore,
        makeTransport: @escaping TransportFactory,
        makeCableLink: CableLinkFactory? = nil,
        identity: ClientIdentity,
        policy: RetryPolicy = .standard,
        thresholds: HealthThresholds = .standard,
        localState: any HostLocalStateBackend = InMemoryHostLocalState(),
        addressSearch: AddressSearch? = nil,
        clipboard: (any ClipboardWriter)? = nil,
        bridgePreferences: (any BridgePreferences)? = nil,
        phoneDevice: (any PhoneDevice)? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep
    ) {
        self.store = store
        self.localState = localState
        self.addressSearch = addressSearch ?? AddressSearch(prober: NoPinProber(), links: { [] }, now: now)
        self.makeTransport = makeTransport
        self.makeCableLink = makeCableLink
        self.identity = identity
        self.policy = policy
        self.thresholds = thresholds
        self.clipboard = clipboard
        self.bridgePreferences = bridgePreferences
        self.phoneDevice = phoneDevice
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

    /// Whether `load()` ran.
    @ObservationIgnored public private(set) var hasLoaded = false

    /// Loads the stored hosts once. A second window (iPad) shares the registry and must not replace the connections
    /// the first window's views hold.
    public func loadIfNeeded() {
        guard !hasLoaded else { return }
        load()
    }

    /// Reads the stored hosts and creates one connection for each.
    public func load() {
        hasLoaded = true
        connections.forEach { $0.invalidate() }
        do {
            connections = try store.loadAll().map(makeConnection)
            loadError = nil
            // Phone-local state of a computer that is no longer paired (forgotten while its state was being written).
            let paired = Set(connections.map(\.id))
            for host in localState.hosts() where !paired.contains(host) { localState.remove(host) }
        } catch {
            connections = []
            loadError = L("The paired computers could not be read from the Keychain (\(error)).")
        }
        if isActive { connections.forEach { $0.start() } }
    }

    /// Stores a newly paired host. Pairing the same computer again (same certificate) replaces its record and its
    /// connection but keeps the addresses typed or found for it and its phone-local state; other hosts are untouched.
    @discardableResult
    public func add(_ credentials: HostCredentials) throws -> HostConnection {
        var credentials = credentials
        if let existing = connection(for: credentials.id)?.credentials {
            if credentials.manualHosts.isEmpty { credentials.manualHosts = existing.manualHosts }
            if credentials.foundHost == nil { credentials.foundHost = existing.foundHost }
            if credentials.macs.isEmpty { credentials.macs = existing.macs }
        }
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

    /// Forgets one host: deletes its Keychain item (key, pin, paired, typed and found addresses), its phone-local
    /// state, and ends its connection. Local data only: the agent has no per-phone revoke.
    public func remove(_ id: HostID) throws {
        try store.delete(id)
        localState.remove(id)
        bridgePreferences?.setReceiveEnabled(false, for: id) // pairing it again must not resume clipboard writes
        WebFeeds.forget(id) // its phone-fetched data (forecast, rates, pictures) goes with it
        HTMLBridge.forget(id)
        if let index = connections.firstIndex(where: { $0.id == id }) {
            connections[index].invalidate()
            connections[index].localStore.removeAll()
            connections.remove(at: index)
        }
    }

    // MARK: - Addresses beyond the pairing (PT-6)

    /// Stores the addresses typed for one host (see `AddressRules.parseManualHosts`; empty text clears them) and
    /// reconnects it from the first address. Returns the stored list, or nil when the text holds something that is
    /// not an address. Throws when the Keychain refuses the record.
    @discardableResult
    public func setManualHosts(_ text: String, for id: HostID) throws -> [String]? {
        guard let list = AddressRules.parseManualHosts(text) else { return nil }
        guard let connection = connection(for: id) else { return nil }
        var updated = connection.credentials
        updated.manualHosts = list
        try store.save(updated)
        connection.updateAddresses(manual: list, found: updated.foundHost)
        return list
    }

    /// Searches this device's network for one host's certificate and, when found, stores that address for it (only
    /// if the same pairing is still there) and reconnects it. `automatic` searches follow the switch and the back-off.
    @discardableResult
    public func searchAddress(for id: HostID, automatic: Bool) async -> String? {
        guard let original = connection(for: id) else { return nil }
        lastSearched = id
        guard let found = await addressSearch.search(for: original.credentials, automatic: automatic) else { return nil }
        // Forgotten (or paired again, perhaps on another port) while the search ran: drop the result.
        guard let connection = connection(for: id), connection === original else { return nil }
        var updated = connection.credentials
        updated.foundHost = found
        do { try store.save(updated) } catch { return nil }
        connection.updateAddresses(manual: updated.manualHosts, found: found)
        return found
    }

    /// Starts an automatic search for one of the hosts a window shows (`ids`: the computer on screen, then the user's
    /// pick) whose addresses all failed, if the switch is on and the back-off allows one. When several qualify, the one
    /// not searched for last goes first, so one host cannot take every turn. Cheap to call every second.
    public func searchAutomaticallyIfNeeded(among ids: [HostID]) {
        guard isActive, addressSearch.mayStartAutomatically() else { return }
        let eligible = ids.filter { id in
            guard let connection = connection(for: id) else { return false }
            return connection.isRunning && connection.isUnreachable
        }
        guard let id = eligible.first(where: { $0 != lastSearched }) ?? eligible.first else { return }
        Task { await self.searchAddress(for: id, automatic: true) }
    }

    /// Starts or stops every host's polling (scene phase).
    public func setActive(_ active: Bool) {
        isActive = active
        for connection in connections {
            if active { connection.start() } else { connection.stop() }
        }
    }

    private func makeConnection(_ credentials: HostCredentials) -> HostConnection {
        let connection = HostConnection(
            credentials: credentials,
            makeTransport: makeTransport,
            makeCableLink: makeCableLink,
            identity: identity,
            policy: policy,
            thresholds: thresholds,
            localState: localState,
            clipboard: clipboard,
            bridgePreferences: bridgePreferences,
            phoneDevice: phoneDevice,
            now: now,
            sleep: sleep
        )
        // MACs refreshed from the computer (S16) go to its Keychain item, unless it was forgotten meanwhile.
        connection.saveCredentials = { [store, weak self] updated in
            guard let self, self.connection(for: updated.id) != nil else { return }
            try? store.save(updated)
        }
        return connection
    }
}
