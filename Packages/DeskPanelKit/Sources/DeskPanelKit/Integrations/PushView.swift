// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (pushView, levelOf, fmtValue) and
// `www/widgets/basic.js` (the `push` widget).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// A pushed value (`GET /api/push` item `{data, at, expiresAt}`) read for display: plain values show as they are;
/// objects may carry `value`/`state`/`status`, `title`/`label`/`name`, `sub`/`subtitle`/`text`/`message`, `unit`,
/// `color`, `icon`, `level`, `progress`, `items`, `min`, `max`; arrays are lists.
public struct PushView: Equatable, Sendable {
    /// Agent clock, Unix ms, when the value was pushed.
    public var at: Int64?
    public var value: JSONValue?
    public var title: String?
    public var sub: String?
    public var unit: String?
    public var color: String?
    public var icon: String?
    /// 0…1.
    public var progress: Double?
    public var items: [JSONValue]?
    public var level: String?
    public var min: Double?
    public var max: Double?

    public init(item: JSONValue) {
        at = item["at"]?.int64Value ?? item["at"]?.doubleValue.map { Int64($0) }
        let data = item["data"] ?? .null
        switch data {
        case let .array(list):
            items = list
        case .object:
            value = Self.first(data, ["value", "state", "status"])
            title = Self.text(Self.first(data, ["title", "label", "name"]))
            sub = Self.text(Self.first(data, ["sub", "subtitle", "text", "message"]))
            unit = data["unit"]?.stringValue
            color = data["color"]?.stringValue
            icon = data["icon"]?.stringValue
            level = data["level"]?.stringValue
            items = data["items"]?.arrayValue
            if let p = data["progress"]?.doubleValue, p.isFinite { progress = p > 1 ? p / 100 : p }
            min = data["min"]?.doubleValue
            max = data["max"]?.doubleValue
            if value == nil, items == nil, sub == nil {
                value = .string(PushFormat.json(data))
            }
        default:
            value = data
        }
    }

    private static func first(_ data: JSONValue, _ keys: [String]) -> JSONValue? {
        for key in keys { if let v = data[key], v != .null { return v } }
        return nil
    }

    private static func text(_ value: JSONValue?) -> String? {
        guard let value else { return nil }
        switch value {
        case let .string(s): return s
        case .number, .bool: return PushFormat.value(value)
        default: return nil
        }
    }

    public enum Level: String, Equatable, Sendable { case ok, warn, error, info }

    /// `level`, else a word in the value: ok/passed/green/up… is ok, failed/error/red/down… is an error,
    /// running/pending/warning/yellow… a warning.
    public var shownLevel: Level? { Self.level(explicit: level, value: value) }

    public static func level(explicit: String?, value: JSONValue?) -> Level? {
        if let explicit = explicit?.lowercased() {
            switch explicit {
            case "ok", "success": return .ok
            case "warn", "warning": return .warn
            case "error", "fail", "failure": return .error
            case "info": return .info
            default: return nil
            }
        }
        guard case let .string(s)? = value else { return nil }
        let word = s.lowercased()
        if ["ok", "pass", "passed", "success", "green", "up", "online"].contains(word) { return .ok }
        if ["fail", "failed", "failure", "error", "red", "down", "offline", "broken"].contains(word) { return .error }
        if ["running", "pending", "building", "warn", "warning", "yellow"].contains(word) { return .warn }
        return nil
    }

    public enum Style: String, Sendable { case big, gauge, list }

    /// The widget's `style` option, `auto` choosing a list for items and a big value otherwise.
    public func style(_ option: String?) -> Style {
        if let option, let style = Style(rawValue: option) { return style }
        return items != nil ? .list : .big
    }

    /// The gauge's fill, 0…1: `progress`, else the value between `min` and `max` (the item's, else the widget's).
    public func gaugeFraction(min optionMin: Double?, max optionMax: Double?) -> Double? {
        if let progress { return Swift.min(Swift.max(progress, 0), 1) }
        guard let number = PushFormat.number(value) else { return nil }
        let lo = min ?? optionMin ?? 0
        let hi = max ?? optionMax ?? 100
        let span = hi - lo == 0 ? 1 : hi - lo
        return Swift.min(Swift.max((number - lo) / span, 0), 1)
    }

    /// The list rows: `items`, or the value alone; at most 30.
    public var rows: [PushRow] {
        let list = items ?? [value ?? .null]
        return list.prefix(30).map(PushRow.init)
    }
}

public struct PushRow: Equatable, Sendable {
    public var label: String?
    public var value: String
    public var level: PushView.Level?

    init(_ raw: JSONValue) {
        if case .object = raw {
            label = (raw["label"] ?? raw["title"] ?? raw["name"])?.stringValue
            let v = raw["value"] ?? raw["status"]
            value = PushFormat.value(v ?? .null)
            level = PushView.level(explicit: raw["level"]?.stringValue, value: v)
        } else {
            label = nil
            value = PushFormat.value(raw)
            level = nil
        }
    }
}

public enum PushFormat {
    /// Numbers: whole from 100 up, one decimal below; booleans On/Off; null "—"; text cut at 200 characters.
    public static func value(_ value: JSONValue?) -> String {
        switch value ?? .null {
        case .null: return "—"
        case let .bool(b): return b ? L("On") : L("Off")
        case let .number(n): return number(n)
        case let .string(s): return s.count > 200 ? String(s.prefix(200)) + "…" : s
        case let .array(list): return list.map { Self.value($0) }.joined(separator: ", ")
        case let .object(o):
            if let v = o["value"] { return Self.value(v) }
            return json(.object(o))
        }
    }

    /// Compact JSON text with sorted keys.
    public static func json(_ value: JSONValue) -> String {
        switch value {
        case .null: return "null"
        case let .bool(b): return b ? "true" : "false"
        case let .number(n): return n.isFinite && n == n.rounded() && abs(n) < 1e15 ? String(Int64(n)) : String(n)
        case let .string(s):
            let data = try? JSONSerialization.data(withJSONObject: [s], options: [.fragmentsAllowed])
            let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
            return String(text.dropFirst().dropLast())
        case let .array(list): return "[" + list.map(json).joined(separator: ",") + "]"
        case let .object(o):
            return "{" + o.keys.sorted().map { json(.string($0)) + ":" + json(o[$0] ?? .null) }.joined(separator: ",") + "}"
        }
    }

    public static func number(_ n: Double) -> String {
        guard n.isFinite else { return "—" }
        if abs(n) >= 100 { return String(format: "%.0f", n.rounded()) }
        let r = (n * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
    }

    public static func number(_ value: JSONValue?) -> Double? {
        switch value {
        case let .number(n)?: return n.isFinite ? n : nil
        case let .string(s)?: return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    /// "just now" under a minute, else "5 min ago", "3 h ago", "2 d ago".
    public static func ago(ms: Int64?, now: Date) -> String? {
        guard let ms, ms > 0 else { return nil }
        let seconds = now.timeIntervalSince1970 - Double(ms) / 1000
        return ago(seconds: seconds)
    }

    public static func ago(seconds: TimeInterval) -> String {
        if seconds < 60 { return L("just now") }
        return L("\(duration(seconds)) ago")
    }

    /// "45 s", "5 min", "3 h", "2 d".
    public static func duration(_ seconds: TimeInterval) -> String {
        let s = Swift.max(0, seconds)
        if s < 60 { return L("\(Int(s)) s") }
        if s < 3600 { return L("\(Int(s / 60)) min") }
        if s < 86400 { return L("\(Int(s / 3600)) h") }
        return L("\(Int(s / 86400)) d")
    }
}
