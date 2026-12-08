import Foundation

/// Identifies one paired computer. It is the agent's certificate fingerprint (lower-case hex), which is what the
/// pairing trusts; pairing the same agent again updates its record instead of adding a second one.
public struct HostID: Hashable, Codable, Sendable, CustomStringConvertible, Identifiable {
    public let rawValue: String

    public var id: String { rawValue }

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
    /// Addresses typed on this device in the connection settings, tried first. Nothing has checked them, but that is
    /// safe: the computer must still show the pinned certificate before the token is sent. Kept when the same computer
    /// is paired again.
    public var manualHosts: [String]
    /// The last address where a search of this device's network found this computer's certificate. Kept when the same
    /// computer is paired again.
    public var foundHost: String?
    /// The computer's MAC addresses for Wake-on-LAN (`AA:BB:CC:DD:EE:FF`, at most 4), from the claim and refreshed
    /// from `GET /api/wake/macs` (agent 0.9.25 and later). Kept when the same computer is paired again without them.
    public var macs: [String]

    public init(name: String, hosts: [String], port: Int, token: String, fingerprint: String, pairedAt: Date = Date(),
                manualHosts: [String] = [], foundHost: String? = nil, macs: [String] = []) {
        self.name = name
        self.hosts = hosts
        self.port = port
        self.token = token
        self.fingerprint = fingerprint.lowercased()
        self.pairedAt = pairedAt
        self.manualHosts = manualHosts
        self.foundHost = foundHost
        self.macs = macs
    }

    /// Every address to try, in order: the typed ones, then the one found on this network, then the paired ones.
    public var addresses: [String] {
        var seen = Set<String>()
        return (manualHosts + [foundHost].compactMap { $0 } + hosts).filter { seen.insert($0).inserted }
    }

    private enum CodingKeys: String, CodingKey {
        case name, hosts, port, token, fingerprint, pairedAt, manualHosts, foundHost, macs
    }

    /// Records stored before typed and found addresses or MACs existed decode with none.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try c.decode(String.self, forKey: .name),
            hosts: try c.decode([String].self, forKey: .hosts),
            port: try c.decode(Int.self, forKey: .port),
            token: try c.decode(String.self, forKey: .token),
            fingerprint: try c.decode(String.self, forKey: .fingerprint),
            pairedAt: try c.decode(Date.self, forKey: .pairedAt),
            manualHosts: try c.decodeIfPresent([String].self, forKey: .manualHosts) ?? [],
            foundHost: try c.decodeIfPresent(String.self, forKey: .foundHost),
            macs: try c.decodeIfPresent([String].self, forKey: .macs) ?? []
        )
    }

    public var id: HostID { HostID(fingerprint) }
    public var checkCode: String { PairLink.checkCode(for: fingerprint) }
}
