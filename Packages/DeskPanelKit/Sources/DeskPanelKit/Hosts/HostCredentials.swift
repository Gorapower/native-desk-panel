import Foundation

/// Identifies one paired computer. It is the agent's certificate fingerprint (lower-case hex), which is what the
/// pairing trusts; pairing the same agent again updates its record instead of adding a second one.
public struct HostID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(_ rawValue: String) { self.rawValue = rawValue.lowercased() }

    public var description: String { rawValue }
}

/// Everything needed to talk to one paired computer. The whole record, token included, is stored in the Keychain
/// (one item per host); it is never written to preferences or logs.
public struct HostCredentials: Codable, Hashable, Sendable, Identifiable {
    /// Display name from the pairing (the computer's name).
    public var name: String
    /// Wi-Fi/Tailscale addresses, tried in this order.
    public var hosts: [String]
    public var port: Int
    /// The agent's Wi-Fi key, sent as `Authorization: Bearer`.
    public var token: String
    /// SHA-256 of the agent's certificate; the only certificate this host's connections accept.
    public var fingerprint: String
    public var pairedAt: Date

    public init(name: String, hosts: [String], port: Int, token: String, fingerprint: String, pairedAt: Date = Date()) {
        self.name = name
        self.hosts = hosts
        self.port = port
        self.token = token
        self.fingerprint = fingerprint.lowercased()
        self.pairedAt = pairedAt
    }

    public var id: HostID { HostID(fingerprint) }
    public var checkCode: String { PairLink.checkCode(for: fingerprint) }
}
