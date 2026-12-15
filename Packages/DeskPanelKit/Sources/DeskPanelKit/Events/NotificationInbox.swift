// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (handleNotify's `D.notes`).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// The last notifications one computer sent this phone, newest first, at most `capacity`. Phone-local: kept in that
/// host's `HostLocalStore`, so two computers never share an inbox and forgetting a computer drops its inbox.
///
/// The computer's own desktop notifications (`sessionOnly`) are listed too, up to another `capacity` apart from the
/// others, but never encoded: they live only as long as this inbox in memory, as the agent promises (PRIVACY.md).
public struct NotificationInbox: Equatable, Sendable, Codable {
    public struct Entry: Equatable, Sendable, Codable, Identifiable {
        public var id: UUID
        public var title: String
        public var text: String
        /// The level as sent (`info`, `ok`, `success`, `warn`, `error`…).
        public var level: String
        /// When it arrived on this phone.
        public var at: Date
        /// One of the computer's own notifications: shown for this session, never stored (not encoded).
        public var sessionOnly = false

        public init(id: UUID = UUID(), title: String, text: String, level: String, at: Date, sessionOnly: Bool = false) {
            self.id = id
            self.title = title
            self.text = text
            self.level = level
            self.at = at
            self.sessionOnly = sessionOnly
        }

        private enum CodingKeys: String, CodingKey {
            case id, title, text, level, at
        }

        /// The level as one of the four the panel draws.
        public var shownLevel: PanelNotification.Level { PanelNotification(level: level).level }
    }

    public static let capacity = 30
    /// The `HostLocalStore` key the inbox is kept under.
    public static let storeKey = "events/inbox"

    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = Self.capped(entries)
    }

    private enum CodingKeys: String, CodingKey {
        case entries
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(entries: try container.decode([Entry].self, forKey: .entries))
    }

    /// Encodes only the entries that may be stored: the session-only ones are left out.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(entries.filter { !$0.sessionOnly }, forKey: .entries)
    }

    public var isEmpty: Bool { entries.isEmpty }

    public mutating func add(_ notification: PanelNotification, at date: Date) {
        entries.insert(Entry(title: notification.title, text: notification.text,
                             level: notification.rawLevel.isEmpty ? "info" : notification.rawLevel, at: date,
                             sessionOnly: notification.fromComputer), at: 0)
        entries = Self.capped(entries)
    }

    /// The newest `capacity` stored entries and, apart from them, the newest `capacity` session-only ones.
    private static func capped(_ entries: [Entry]) -> [Entry] {
        var stored = 0
        var sessionOnly = 0
        return entries.filter { entry in
            if entry.sessionOnly {
                sessionOnly += 1
                return sessionOnly <= capacity
            }
            stored += 1
            return stored <= capacity
        }
    }

    public mutating func clear() {
        entries.removeAll()
    }
}
