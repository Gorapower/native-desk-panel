// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/slack.js`.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// Slack (`slack`, agent 0.10.4+): `GET /api/slack` and `POST /api/slack/refresh`. The agent holds the Slack token and
// polls Slack itself; the phone never talks to Slack. Shapes from `SlackSnapshot` and `SlackMessage` (SlackMonitor.cs).

public struct SlackAnswer: Decodable, Equatable, Sendable {
    /// The computer's Slack switch.
    public var enabled: Bool
    public var snapshot: SlackSnapshot

    enum CodingKeys: String, CodingKey { case enabled, snapshot }

    public init(enabled: Bool, snapshot: SlackSnapshot) {
        self.enabled = enabled
        self.snapshot = snapshot
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.lenient(.enabled) ?? false
        snapshot = c.lenient(.snapshot) ?? SlackSnapshot()
    }

    public static let path = "/api/slack"
    public static let refreshPath = "/api/slack/refresh"
    public static let interval: TimeInterval = 15
}

public struct SlackSnapshot: Decodable, Equatable, Sendable {
    public var connected = false
    public var error: String?
    /// Unix ms of the last good read; nil before one.
    public var updated: Int64?
    /// All unread mentions and direct messages; a lower bound when `capped`.
    public var count = 0
    public var capped = false
    public var items: [SlackMessage] = []
    /// Unix ms when the agent last tried (good or not).
    public var checked: Int64?

    public init() {}

    enum CodingKeys: String, CodingKey { case connected, error, updated, count, capped, items, checked }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        connected = c.lenient(.connected) ?? false
        error = c.lenient(.error, String.self).flatMap { $0.isEmpty ? nil : $0 }
        updated = c.lenientInt(.updated)
        count = Int(c.lenientInt(.count) ?? 0)
        capped = c.lenient(.capped) ?? false
        items = c.lenient(.items) ?? []
        checked = c.lenientInt(.checked)
    }

    /// "3 unread", "50+ unread".
    public var countText: String {
        let number = "\(count)\(capped ? "+" : "")"
        return L("\(number) unread")
    }
}

public struct SlackMessage: Decodable, Equatable, Sendable {
    /// `mention` or `dm`.
    public var kind: String
    public var sender: String
    public var conversation: String
    /// Unix ms.
    public var at: Int64
    /// Up to 140 characters, only when a Slack widget on the computer shows message text.
    public var text: String?

    public init(kind: String, sender: String, conversation: String, at: Int64, text: String? = nil) {
        self.kind = kind
        self.sender = sender
        self.conversation = conversation
        self.at = at
        self.text = text
    }

    enum CodingKeys: String, CodingKey { case kind, sender, conversation, at, text }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = c.lenient(.kind) ?? "mention"
        sender = c.lenient(.sender) ?? "…"
        conversation = c.lenient(.conversation) ?? ""
        at = c.lenientInt(.at) ?? 0
        text = c.lenient(.text, String.self).flatMap { $0.isEmpty ? nil : $0 }
    }

    public var isDirect: Bool { kind == "dm" }
    /// The conversation, unless it only repeats the sender (a one-to-one message).
    public var place: String? { conversation.isEmpty || conversation == sender ? nil : conversation }
}

/// `POST /api/slack/refresh`: `{accepted, retryIn, checked}`.
public struct SlackRefresh: Decodable, Equatable, Sendable {
    public var accepted: Bool
    /// Seconds before another refresh is taken.
    public var retryIn: Int
    /// The `checked` before this refresh: the list is new once `snapshot.checked` differs.
    public var checked: Int64?

    enum CodingKeys: String, CodingKey { case accepted, retryIn, checked }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accepted = c.lenient(.accepted) ?? false
        retryIn = Int(c.lenientInt(.retryIn) ?? 0)
        checked = c.lenientInt(.checked)
    }
}

public enum SlackRules {
    public enum Body: Equatable, Sendable {
        case loading
        case message(String)
        case list(SlackSnapshot)
    }

    public static func body(_ answer: SlackAnswer?) -> Body {
        guard let answer else { return .loading }
        guard answer.enabled else { return .message(L("Connect Slack in the computer’s settings (General › Slack).")) }
        guard answer.snapshot.updated != nil else { return .message(answer.snapshot.error ?? L("Connecting…")) }
        return .list(answer.snapshot)
    }

    /// The message text, only when this widget shows text (`text` option) and the list is under an hour old.
    public static func text(_ message: SlackMessage, snapshot: SlackSnapshot, showText: Bool, now: Date) -> String? {
        guard showText, let text = message.text, let updated = snapshot.updated,
              now.timeIntervalSince1970 * 1000 - Double(updated) <= 3_600_000 else { return nil }
        return text
    }

    public static var empty: String { L("No unread mentions or direct messages.") }
}
