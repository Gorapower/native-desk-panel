// Behavior reproduced from PhoneBox `agent/PhoneBox.Agent/ApprovalStore.cs` (Approval, Decide) and
// `android/app/src/main/assets/www/main.js` (permission prompts: renderApproval, decide, confirmGate).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// One AI permission prompt waiting for a phone (`Approval` in the agent's `ApprovalStore.cs`), as listed by
/// `GET /api/approvals`. Times are the agent's clock, Unix milliseconds.
public struct Approval: Equatable, Sendable, Identifiable {
    public enum Kind: String, Equatable, Sendable {
        /// Allow / Deny (and Allow always when `always`).
        case permission
        /// An agent question: one of `options`, a typed answer when `custom`, or a reply card when `reply`.
        case question
    }

    public var id: String
    /// The coding agent: "Claude Code", "Codex", "OpenCode", "WorkBuddy", "Vibe"…
    public var source: String
    public var session: String
    public var project: String
    public var cwd: String
    /// The tool the agent wants to use (Bash, Edit, an MCP tool…) or the question's title.
    public var tool: String
    /// What it wants to do: the command, the file path, the URL, or the question's text.
    public var detail: String
    public var description: String?
    public var createdAt: Int64
    public var expiresAt: Int64
    public var kind: Kind
    public var options: [ApprovalOption]
    /// A typed answer is accepted.
    public var custom: Bool
    /// Allow always is offered (the agent saves a pattern or a workspace + tool).
    public var always: Bool
    /// The agent refuses Allow always before this moment (its own countdown).
    public var alwaysNotBefore: Int64
    /// What Allow always would save, shown on the card.
    public var alwaysPattern: String?
    /// The agent judged this a high-risk write: Allow (and Always, and an `approve…` choice) needs a second tap.
    public var highRisk: Bool
    /// A reply card at the end of a Claude Code turn: a typed reply, or Done (`skip`) to end the turn.
    public var reply: Bool

    public init(id: String, source: String = "", session: String = "", project: String = "", cwd: String = "",
                tool: String = "", detail: String = "", description: String? = nil, createdAt: Int64 = 0,
                expiresAt: Int64 = 0, kind: Kind = .permission, options: [ApprovalOption] = [], custom: Bool = false,
                always: Bool = false, alwaysNotBefore: Int64 = 0, alwaysPattern: String? = nil, highRisk: Bool = false,
                reply: Bool = false) {
        self.id = id
        self.source = source
        self.session = session
        self.project = project
        self.cwd = cwd
        self.tool = tool
        self.detail = detail
        self.description = description
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.kind = kind
        self.options = options
        self.custom = custom
        self.always = always
        self.alwaysNotBefore = alwaysNotBefore
        self.alwaysPattern = alwaysPattern
        self.highRisk = highRisk
        self.reply = reply
    }

    /// Reads one item of `/api/approvals`; nil without an id. Unknown kinds read as a permission prompt (the
    /// agent's default), unknown fields are ignored.
    public init?(_ value: JSONValue) {
        guard let id = value["id"]?.stringValue, !id.isEmpty else { return nil }
        func text(_ key: String) -> String { value[key]?.stringValue ?? "" }
        self.init(id: id,
                  source: text("source"), session: text("session"), project: text("project"), cwd: text("cwd"),
                  tool: text("tool"), detail: text("detail"),
                  description: value["description"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 },
                  createdAt: value["createdAt"]?.int64Value ?? 0,
                  expiresAt: value["expiresAt"]?.int64Value ?? 0,
                  kind: value["kind"]?.stringValue == "question" ? .question : .permission,
                  options: (value["options"]?.arrayValue ?? []).compactMap(ApprovalOption.init),
                  custom: value["custom"]?.boolValue == true,
                  always: value["always"]?.boolValue == true,
                  alwaysNotBefore: value["alwaysNotBefore"]?.int64Value ?? 0,
                  alwaysPattern: value["alwaysPattern"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 },
                  highRisk: value["highRisk"]?.boolValue == true,
                  reply: value["reply"]?.boolValue == true)
    }

    /// One offer: the id with its creation time. An agent may offer a request again under the same id.
    public var key: String { "\(id)@\(createdAt)" }

    /// The answers this card offers on the phone.
    public var offersAllowDeny: Bool { kind == .permission }
    public var offersAlways: Bool { kind == .permission && always }
    /// A typed answer field.
    public var offersText: Bool { kind == .question && custom }
    /// "Done" on a reply card; "Got it" on a question the phone cannot answer (no choices, no text).
    public var offersSkip: Bool { kind == .question && (reply || (options.isEmpty && !custom)) }

    /// Whether `decision` needs the high-risk second tap: Allow and Always on a high-risk permission card, and an
    /// `approve…` choice on a high-risk question. Deny and other answers never wait.
    public func needsConfirm(_ decision: ApprovalDecision) -> Bool {
        guard highRisk else { return false }
        switch decision {
        case .allow, .always: return kind == .permission
        case let .answer(value): return kind == .question && value.hasPrefix("approve") && options.contains { $0.value == value }
        case .deny, .skip: return false
        }
    }

    /// Whether the agent would take `decision` for this card (its `Decide` rules), apart from time. The phone only
    /// sends answers the card offers.
    public func accepts(_ decision: ApprovalDecision) -> Bool {
        switch (kind, decision) {
        case (.permission, .allow), (.permission, .deny): return true
        case (.permission, .always): return always
        case (.question, .skip): return offersSkip
        case let (.question, .answer(value)):
            if options.contains(where: { $0.value == value }) && !value.isEmpty { return true }
            return custom && !ApprovalDecision.typed(value).isEmpty
        default: return false
        }
    }

    /// The coding agent this card came from, for its mark.
    public var agent: CodingAgent { CodingAgent(source: source) }

    /// The card's detail cut to its first lines (6 lines, 400 characters) with "…", or nil when it is short enough.
    public var clampedDetail: String? {
        let lines = detail.split(separator: "\n", omittingEmptySubsequences: false)
        guard detail.count > 400 || lines.count > 6 else { return nil }
        return String(lines.prefix(6).joined(separator: "\n").prefix(400)) + "…"
    }
}

/// One answer an agent question offers.
public struct ApprovalOption: Equatable, Sendable, Hashable {
    public var value: String
    public var label: String
    public var description: String?

    public init(value: String, label: String, description: String? = nil) {
        self.value = value
        self.label = label
        self.description = description
    }

    init?(_ json: JSONValue) {
        guard let value = json["value"]?.stringValue else { return nil }
        let label = json["label"]?.stringValue ?? ""
        self.init(value: value, label: label.isEmpty ? value : label,
                  description: json["description"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 })
    }
}

/// An answer to one card: `POST /api/approvals/{id}?decision=…[&value=…]`.
public enum ApprovalDecision: Equatable, Sendable {
    case allow
    case deny
    /// Allow always (only where offered, after its countdown).
    case always
    /// "Done" on a reply card, "Got it" on a question answered at the computer.
    case skip
    /// A choice's value, or a typed answer.
    case answer(String)

    /// A typed answer as the agent keeps it: trimmed, at most 500 characters.
    public static func typed(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
    }

    var queryValue: String {
        switch self {
        case .allow: return "decision=allow"
        case .deny: return "decision=deny"
        case .always: return "decision=always"
        case .skip: return "decision=skip"
        case let .answer(value): return "decision=answer&value=" + Self.encode(value)
        }
    }

    /// The command path for card `id`.
    public func path(for id: String) -> String {
        "/api/approvals/" + Self.encode(id) + "?" + queryValue
    }

    /// Percent-encodes a path segment or query value (RFC 3986 unreserved characters only).
    static func encode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}

/// The coding agents the panel knows by name (its mark and color); anything else is `.other`.
public enum CodingAgent: String, Equatable, Sendable, CaseIterable {
    case claude, codex, opencode, cursor, antigravity, grok, pi, gentleShell = "gentle-shell", workbuddy, vibe, t3, other

    public init(source: String) {
        let s = source.lowercased()
        if s.contains("opencode") { self = .opencode }
        else if s.contains("codex") { self = .codex }
        else if s.contains("claude") { self = .claude }
        else if s.contains("vibe") { self = .vibe }
        else if s.contains("workbuddy") { self = .workbuddy }
        else if s.contains("cursor") { self = .cursor }
        else if s.contains("antigravity") { self = .antigravity }
        else if s.contains("grok") { self = .grok }
        else if s.contains("gentle") { self = .gentleShell }
        else if s == "pi" || s.hasPrefix("pi ") || s.hasPrefix("pi:") { self = .pi }
        else { self = .other }
    }

    /// A session row's `tool` field.
    public init(tool: String) {
        self = CodingAgent(rawValue: tool.lowercased()) ?? CodingAgent(source: tool)
    }

    public var name: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .opencode: return "OpenCode"
        case .cursor: return "Cursor"
        case .antigravity: return "Antigravity"
        case .grok: return "Grok"
        case .pi: return "Pi"
        case .gentleShell: return "Gentle Shell"
        case .workbuddy: return "WorkBuddy"
        case .vibe: return "Mistral Vibe"
        case .t3: return "T3 Code"
        case .other: return L("AI agent")
        }
    }
}
