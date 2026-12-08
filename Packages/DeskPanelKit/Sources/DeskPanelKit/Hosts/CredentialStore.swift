import Foundation

/// Persists one credential record per paired host.
public protocol CredentialStore: AnyObject, Sendable {
    func loadAll() throws -> [HostCredentials]
    /// Adds or replaces the record for `credentials.id`.
    func save(_ credentials: HostCredentials) throws
    func delete(_ id: HostID) throws
}

/// For tests and previews.
public final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [HostID: HostCredentials]

    public init(_ initial: [HostCredentials] = []) {
        records = Dictionary(initial.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    public func loadAll() throws -> [HostCredentials] {
        lock.lock(); defer { lock.unlock() }
        return records.values.sorted { $0.pairedAt < $1.pairedAt }
    }

    public func save(_ credentials: HostCredentials) throws {
        lock.lock(); defer { lock.unlock() }
        records[credentials.id] = credentials
    }

    public func delete(_ id: HostID) throws {
        lock.lock(); defer { lock.unlock() }
        records[id] = nil
    }
}

#if canImport(Security)
import Security

public enum KeychainError: Error, Equatable, Sendable {
    case status(OSStatus)
}

/// One generic-password Keychain item per host: service `service`, account = the host id (certificate
/// fingerprint), data = the JSON-encoded `HostCredentials`. Items are `AfterFirstUnlockThisDeviceOnly`, so they are
/// not migrated by backups to another device.
public final class KeychainCredentialStore: CredentialStore, @unchecked Sendable {
    public let service: String

    public init(service: String = "io.github.gorapower.nativedeskpanel.hosts") {
        self.service = service
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    public func loadAll() throws -> [HostCredentials] {
        var query = baseQuery
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw KeychainError.status(status) }
        let items = result as? [[String: Any]] ?? []
        let decoder = JSONDecoder()
        return items
            .compactMap { $0[kSecValueData as String] as? Data }
            .compactMap { try? decoder.decode(HostCredentials.self, from: $0) }
            .sorted { $0.pairedAt < $1.pairedAt }
    }

    public func save(_ credentials: HostCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        var query = baseQuery
        query[kSecAttrAccount as String] = credentials.id.rawValue
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeychainError.status(status) }
        query.merge(update) { _, new in new }
        let added = SecItemAdd(query as CFDictionary, nil)
        guard added == errSecSuccess else { throw KeychainError.status(added) }
    }

    public func delete(_ id: HostID) throws {
        var query = baseQuery
        query[kSecAttrAccount as String] = id.rawValue
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError.status(status) }
    }

    /// Removes every host this store holds (tests).
    public func deleteAll() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError.status(status) }
    }
}
#endif
