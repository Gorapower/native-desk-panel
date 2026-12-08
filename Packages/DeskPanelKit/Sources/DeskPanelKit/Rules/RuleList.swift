// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/pc.js` (the `rules` widget) and
// `agent/PhoneBox.Agent/Config.cs` (RuleConfig).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// One automation rule as `/api/config` lists it. Rules are edited and evaluated on the computer; the phone only
/// shows them and can pause them all.
public struct RuleSummary: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// The trigger (`session-waiting`, `media-playing`, `time`, `cpu-above`…).
    public var when: String
    /// The action (`goto`, `notify`, `push`, `shortcut`, `night`).
    public var then: String
    public var enabled: Bool

    public init(id: String, name: String = "", when: String = "session-waiting", then: String = "goto", enabled: Bool = true) {
        self.id = id
        self.name = name
        self.when = when
        self.then = then
        self.enabled = enabled
    }

    init?(json: JSONValue) {
        guard case .object = json, let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
        self.init(id: id, name: json["name"]?.stringValue ?? "", when: json["when"]?.stringValue ?? "session-waiting",
                  then: json["then"]?.stringValue ?? "goto", enabled: json["enabled"]?.boolValue != false)
    }

    /// The name, or the trigger when the rule has none.
    public var title: String { name.isEmpty ? when : name }
}

/// What the rules widget shows: the enabled rules, active ones first, and whether the computer paused them.
public struct RuleList: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public var rule: RuleSummary
        /// Active now, and rules are not paused.
        public var active: Bool
        public var id: String { rule.id }
    }

    public var rows: [Row]
    /// Rules are paused until then (agent clock).
    public var pausedUntil: Date?

    /// Reads `config.rules` and the state's active rule ids and pause.
    public init(config: JSONValue?, state: AgentState?, now: Date = Date()) {
        let rules = (config?["rules"]?.arrayValue ?? []).compactMap(RuleSummary.init(json:)).filter(\.enabled)
        let active = Set(state?.rules ?? [])
        let until = state?.rulesPaused.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
        pausedUntil = until.flatMap { $0 > now ? $0 : nil }
        let paused = pausedUntil != nil
        // A stable sort: active rules first, otherwise in the computer's order.
        rows = rules.enumerated()
            .sorted { a, b in
                let x = active.contains(a.element.id), y = active.contains(b.element.id)
                return x != y ? x : a.offset < b.offset
            }
            .map { Row(rule: $0.element, active: !paused && active.contains($0.element.id)) }
    }

    public var isPaused: Bool { pausedUntil != nil }
}
