import Foundation
import Observation

/// Persists phone-local state per paired computer: what widgets keep on this device and never send to the agent
/// (timers, counters, the notification inbox, the selected media player, …). One record per host, so two computers
/// never share a value and forgetting one removes exactly its record.
public protocol HostLocalStateBackend: AnyObject, Sendable {
    func load(_ host: HostID) -> [String: Data]
    func save(_ values: [String: Data], for host: HostID)
    func remove(_ host: HostID)
    /// Every host that has a record (to drop the records of hosts that are no longer paired).
    func hosts() -> [HostID]
}

/// For tests and previews.
public final class InMemoryHostLocalState: HostLocalStateBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [HostID: [String: Data]] = [:]

    public init() {}

    public func load(_ host: HostID) -> [String: Data] {
        lock.lock(); defer { lock.unlock() }
        return records[host] ?? [:]
    }

    public func save(_ values: [String: Data], for host: HostID) {
        lock.lock(); defer { lock.unlock() }
        records[host] = values.isEmpty ? nil : values
    }

    public func remove(_ host: HostID) {
        lock.lock(); defer { lock.unlock() }
        records[host] = nil
    }

    public func hosts() -> [HostID] {
        lock.lock(); defer { lock.unlock() }
        return Array(records.keys)
    }
}

/// One `UserDefaults` entry per host (`<prefix><host id>`, a dictionary of key → data). Widget state is not secret;
/// the host's key stays in the Keychain.
public final class UserDefaultsHostLocalState: HostLocalStateBackend, @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefix: String

    public init(defaults: UserDefaults = .standard, prefix: String = "hostLocalState.") {
        self.defaults = defaults
        self.prefix = prefix
    }

    public func load(_ host: HostID) -> [String: Data] {
        defaults.dictionary(forKey: prefix + host.rawValue) as? [String: Data] ?? [:]
    }

    public func save(_ values: [String: Data], for host: HostID) {
        if values.isEmpty {
            defaults.removeObject(forKey: prefix + host.rawValue)
        } else {
            defaults.set(values, forKey: prefix + host.rawValue)
        }
    }

    public func remove(_ host: HostID) {
        defaults.removeObject(forKey: prefix + host.rawValue)
    }

    public func hosts() -> [HostID] {
        defaults.dictionaryRepresentation().keys
            .filter { $0.hasPrefix(prefix) }
            .map { HostID(String($0.dropFirst(prefix.count))) }
    }
}

/// One host's phone-local state. Owned by that host's `HostConnection` (`connection.localStore`), so a widget reads
/// and writes the state of the computer it is shown for and nothing else. Keys are the widget's place on that host
/// (the `pageID/widgetID[:cardID]` part of a `WidgetKey`); the host part is which store is asked.
@MainActor
@Observable
public final class HostLocalStore {
    public nonisolated let hostID: HostID
    public private(set) var values: [String: Data]
    @ObservationIgnored private let backend: any HostLocalStateBackend

    public init(hostID: HostID, backend: any HostLocalStateBackend) {
        self.hostID = hostID
        self.backend = backend
        self.values = backend.load(hostID)
    }

    public subscript(key: String) -> Data? {
        get { values[key] }
        set {
            values[key] = newValue
            backend.save(values, for: hostID)
        }
    }

    public func value<Value: Decodable>(_ type: Value.Type, for key: String) -> Value? {
        values[key].flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    public func set<Value: Encodable>(_ value: Value?, for key: String) {
        self[key] = value.flatMap { try? JSONEncoder().encode($0) }
    }

    /// Drops this host's state (the host was forgotten).
    public func removeAll() {
        values = [:]
        backend.remove(hostID)
    }
}
