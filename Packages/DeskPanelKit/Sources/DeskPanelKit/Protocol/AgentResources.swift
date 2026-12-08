import Foundation

/// One event from the agent's queue (`PanelEvent` in the agent's `PushStore.cs`). Events reach the phone through the
/// stream's `event` frames and through `events` in `GET /api/state?ev=<seq>`; `seq` numbers them within one agent
/// run and starts again at 1 when the agent restarts.
public struct PanelEvent: Decodable, Equatable, Sendable {
    public var seq: Int64
    /// `notify`, `goto`, `back`, `refresh`, `reload`, `approval`, `approval-done` or `push`. Unknown kinds are kept.
    public var kind: String
    public var data: JSONValue?
    /// Agent clock, Unix milliseconds.
    public var at: Int64?

    public init(seq: Int64, kind: String, data: JSONValue? = nil, at: Int64? = nil) {
        self.seq = seq
        self.kind = kind
        self.data = data
        self.at = at
    }
}

/// The agent payloads one host's `HostSession` keeps besides `state`. Each is loaded by its own `GET`.
public enum HostResource: String, CaseIterable, Sendable {
    case config
    case push
    case work
    case approvals
    case quotas

    public var path: String { "/api/\(rawValue)" }
}

/// `GET /api/config`: the layout and settings for this device (pages, widgets, shortcuts' labels, rules, display…).
/// The layout itself is read by the layout engine; this slice only keeps it current.
public struct AgentConfig: Decodable, Equatable, Sendable {
    /// Matches `state.cfgVersion` once loaded; a different `cfgVersion` means the layout changed on the computer.
    public var version: String
    public var config: JSONValue

    public init(version: String, config: JSONValue) {
        self.version = version
        self.config = config
    }

    enum CodingKeys: String, CodingKey { case version, config }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeLenientString(forKey: .version) ?? ""
        config = try c.decodeIfPresent(JSONValue.self, forKey: .config) ?? .null
    }
}

/// `GET /api/push`: values pushed into the agent through its webhook API, by key.
public struct PushValues: Decodable, Equatable, Sendable {
    public var version: Int64
    public var items: [String: JSONValue]

    public init(version: Int64, items: [String: JSONValue]) {
        self.version = version
        self.items = items
    }

    enum CodingKeys: String, CodingKey { case version, items }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeLenientInt64(forKey: .version) ?? 0
        items = try c.decodeIfPresent([String: JSONValue].self, forKey: .items) ?? [:]
    }
}

/// `GET /api/approvals`: AI permission prompts waiting for a phone, and the agent's clock when it answered.
public struct ApprovalList: Decodable, Equatable, Sendable {
    public var items: [JSONValue]
    /// Agent clock, Unix milliseconds.
    public var now: Int64?

    public init(items: [JSONValue], now: Int64? = nil) {
        self.items = items
        self.now = now
    }

    enum CodingKeys: String, CodingKey { case items, now }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([JSONValue].self, forKey: .items) ?? []
        now = try c.decodeLenientInt64(forKey: .now)
    }
}

extension KeyedDecodingContainer {
    /// A string, or a number written as a string (the agent sends `cfgVersion` as a string of digits).
    func decodeLenientString(forKey key: Key) throws -> String? {
        guard let value = try decodeIfPresent(JSONValue.self, forKey: key) else { return nil }
        switch value {
        case let .string(s): return s
        case let .number(n): return n.rounded() == n ? String(Int64(n)) : String(n)
        default: return nil
        }
    }

    /// A whole number, or a string of digits.
    func decodeLenientInt64(forKey key: Key) throws -> Int64? {
        guard let value = try decodeIfPresent(JSONValue.self, forKey: key) else { return nil }
        switch value {
        case .number: return value.int64Value
        case let .string(s): return Int64(s)
        default: return nil
        }
    }
}
