// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (handleNotify's `D.notes`).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// The last notifications one computer sent this phone, newest first, at most `capacity`. Phone-local: kept in that
/// host's `HostLocalStore`, so two computers never share an inbox and forgetting a computer drops its inbox.
public struct NotificationInbox: Equatable, Sendable, Codable {
    public struct Entry: Equatable, Sendable, Codable, Identifiable {
        public var id: UUID
        public var title: String
        public var text: String
        /// The level as sent (`info`, `ok`, `success`, `warn`, `error`…).
        public var level: String
        /// When it arrived on this phone.
        public var at: Date

        public init(id: UUID = UUID(), title: String, text: String, level: String, at: Date) {
            self.id = id
            self.title = title
            self.text = text
            self.level = level
            self.at = at
        }

        /// The level as one of the four the panel draws.
        public var shownLevel: PanelNotification.Level { PanelNotification(level: level).level }
    }

    public static let capacity = 30
    /// The `HostLocalStore` key the inbox is kept under.
    public static let storeKey = "events/inbox"

    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = Array(entries.prefix(Self.capacity))
    }

    public var isEmpty: Bool { entries.isEmpty }

    public mutating func add(_ notification: PanelNotification, at date: Date) {
        entries.insert(Entry(title: notification.title, text: notification.text,
                             level: notification.rawLevel.isEmpty ? "info" : notification.rawLevel, at: date), at: 0)
        if entries.count > Self.capacity { entries.removeLast(entries.count - Self.capacity) }
    }

    public mutating func clear() {
        entries.removeAll()
    }
}
