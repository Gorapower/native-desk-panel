// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/basic.js` (the `mqtt` widget) and
// `agent/PhoneBox.Agent/MqttActions.cs` (the action route and its refusals).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// MQTT (`mqtt`, agent 0.10.0+): `GET /api/mqtt/status`, values from the host's push store, and actions from
// `config.mqttActions` sent with `POST /api/mqtt/action/{id}?widget=<page>/<widget>[&value=]`.

/// `GET /api/mqtt/status`.
public struct MQTTStatus: Decodable, Equatable, Sendable {
    /// `off`, `connecting`, `connected` or `error`.
    public var state: String
    /// Unix ms of the last message received (kept across reconnects).
    public var lastMessageAt: Int64?
    /// With `error`: `dns`, `refused`, `timeout`, `tls`, `auth`, `protocol`, `config`, `other`.
    public var errorKind: String?

    public init(state: String, lastMessageAt: Int64? = nil, errorKind: String? = nil) {
        self.state = state
        self.lastMessageAt = lastMessageAt
        self.errorKind = errorKind
    }

    enum CodingKeys: String, CodingKey { case state, lastMessageAt, errorKind }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = c.lenient(.state) ?? "off"
        lastMessageAt = c.lenientInt(.lastMessageAt)
        errorKind = c.lenient(.errorKind)
    }

    public static let path = "/api/mqtt/status"
    public static let interval: TimeInterval = 5

    public enum Tone: Equatable, Sendable { case good, busy, bad, off }

    public var tone: Tone {
        switch state {
        case "connected": return .good
        case "connecting": return .busy
        case "error": return .bad
        default: return .off
        }
    }

    /// The connection line under the title.
    public var text: String {
        switch state {
        case "connected": return L("Connected")
        case "connecting": return L("Connecting…")
        case "error":
            switch errorKind ?? "" {
            case "dns", "refused", "timeout": return L("The broker could not be reached. Check the address, the port and the network.")
            case "tls": return L("The broker’s certificate was not accepted. Check the CA file and the address.")
            case "auth": return L("The broker refused the user name or password.")
            case "config": return L("Check the broker address and the CA file in the computer’s settings.")
            default: return L("The connection failed. Check the transport, the WebSocket path and the CA file.")
            }
        default: return L("Turn on MQTT in the computer’s settings (General › MQTT).")
        }
    }
}

/// One action of `config.mqttActions` (never its topic or payload).
public struct MQTTActionDefinition: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case button, toggle, slider }

    public var id: String
    public var name: String
    public var kind: Kind
    /// Tap twice (or confirm a slider value) before sending. Defaults to true.
    public var askFirst: Bool
    /// The push key holding the current state (toggles always, sliders may).
    public var stateKey: String?
    public var min: Double
    public var max: Double
    public var step: Double

    public init(id: String, name: String, kind: Kind, askFirst: Bool = true, stateKey: String? = nil,
                min: Double = 0, max: Double = 100, step: Double = 1) {
        self.id = id
        self.name = name
        self.kind = kind
        self.askFirst = askFirst
        self.stateKey = stateKey
        self.min = min
        self.max = max
        self.step = step
    }

    init?(_ raw: JSONValue) {
        guard let id = raw["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        name = raw["name"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? id
        kind = raw["kind"]?.stringValue.flatMap(Kind.init) ?? .button
        askFirst = raw["askFirst"]?.boolValue ?? true
        stateKey = raw["stateKey"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
        let range = raw["range"]
        min = range?["min"]?.doubleValue ?? 0
        max = range?["max"]?.doubleValue ?? 100
        let step = range?["step"]?.doubleValue ?? 1
        self.step = step > 0 ? step : 1
        if max < min { max = min }
    }

    /// Decimals shown: as many as `min` or `step` has, at most 6.
    public var decimals: Int {
        func places(_ x: Double) -> Int {
            var text = String(format: "%.6f", x)
            while text.hasSuffix("0") { text.removeLast() }
            guard let dot = text.firstIndex(of: ".") else { return 0 }
            return text.distance(from: dot, to: text.endIndex) - 1
        }
        return Swift.min(6, Swift.max(places(min), places(step)))
    }

    /// A slider value clamped to the range and snapped to the step from `min`, like the agent: the last step may not
    /// reach `max`, so a value past it lands on the last step inside the range.
    public func snap(_ value: Double) -> Double {
        // decimal arithmetic, as the agent does, so large or fractional ranges land on the same step
        func dec(_ x: Double) -> Decimal { Decimal(string: String(x)) ?? Decimal(x) }
        let lo = dec(min), hi = dec(max), st = dec(step)
        let clamped = Swift.min(Swift.max(dec(value), lo), hi)
        var steps = (clamped - lo) / st
        var rounded = Decimal()
        NSDecimalRound(&rounded, &steps, 0, .plain)
        var snapped = lo + rounded * st
        if snapped > hi { snapped -= st }
        return NSDecimalNumber(decimal: snapped).doubleValue
    }

    /// The largest value the agent takes: the last step inside the range.
    public var top: Double { snap(max) }

    public func format(_ value: Double) -> String { String(format: "%.\(decimals)f", value) }

    /// The `value=` text: a plain decimal, no exponent.
    public func valueText(_ value: Double) -> String {
        var text = String(format: "%.\(Swift.max(decimals, 0))f", snap(value))
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text == "-0" ? "0" : text
    }
}

/// The MQTT widget's options (`title`, `keys`, `actions`, `control`) and its actions.
public struct MQTTOptions: Sendable {
    /// Push keys to show, at most 32.
    public var keys: [String]
    /// Action ids, at most 32, in the widget's order.
    public var actionIDs: [String]
    public var control: Bool

    public init(_ options: JSONValue) {
        keys = Self.list(options["keys"])
        actionIDs = Self.list(options["actions"])
        control = options["control"]?.boolValue == true
    }

    static func list(_ raw: JSONValue?) -> [String] {
        let parts: [String]
        if let text = raw?.stringValue {
            parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        } else {
            parts = (raw?.arrayValue ?? []).compactMap(\.stringValue)
        }
        var seen = Set<String>()
        return Array(parts.filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(32))
    }

    /// The actions this widget shows: only with `control`, the ids it lists that the computer offers this phone.
    public func actions(config: JSONValue?) -> [MQTTActionDefinition] {
        guard control else { return [] }
        let offered = (config?["mqttActions"]?.arrayValue ?? []).compactMap(MQTTActionDefinition.init)
        let byID = Dictionary(offered.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return actionIDs.compactMap { byID[$0] }
    }

    /// `POST /api/mqtt/action/{id}?widget=<page>/<widget>[&value=]`, no body, sent once.
    public static func actionPath(_ id: String, widget: WidgetKey, value: String? = nil) -> String {
        ServicePath.make("/api/mqtt/action/\(DeckPath.encode(id))", [("widget", widget.agentReference), ("value", value)])
    }

    /// The sentence for a refusal: by the agent's `code`, else its text.
    public static func describe(_ error: ServiceError) -> String {
        switch error {
        case .notAllowed: return L("Not allowed on the computer: this widget may not send this action.")
        case let .coded(code, text):
            switch code {
            case "not-allowed": return L("Not allowed on the computer: this widget may not send this action.")
            case "not-connected": return L("MQTT is not connected on the computer.")
            case "state-unknown": return L("The state of this toggle is not known yet.")
            case "rate": return L("Too many taps. Try again in a moment.")
            case "refused": return L("The broker did not take the message.")
            case "value": return text ?? L("The computer refused this number.")
            default: return text ?? code
            }
        default: return error.message
        }
    }
}

public enum MQTTState {
    /// A toggle's state value is on, by the agent's rule (`DataIsOn`): `true`, a non-zero number, or text other than
    /// 0/false/off/no, looking inside `{value}`; anything else (null, objects, arrays) is off. Nil while the key has no
    /// pushed value at all.
    public static func isOn(_ item: JSONValue?) -> Bool? {
        guard let item, let data = item["data"] else { return nil }
        switch data["value"] ?? data {
        case let .bool(b): return b
        case let .number(n): return n != 0
        case let .string(s): return !["", "0", "false", "off", "no"].contains(s.lowercased())
        default: return false
        }
    }

    /// A slider's state value as a number.
    public static func number(_ item: JSONValue?) -> Double? {
        guard let data = item?["data"] else { return nil }
        return PushFormat.number(data["value"] ?? data)
    }
}
