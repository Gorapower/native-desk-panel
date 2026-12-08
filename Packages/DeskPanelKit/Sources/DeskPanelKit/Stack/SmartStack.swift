// Adapted from PhoneBox (https://github.com/ersinkoc/phonebox), android/app/src/main/assets/www/widgets/stack.js
// (parseWidgets, the rotation timer, goTo, the swipe rule) and widgets/basic.js (the `pagebuttons` widget).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: the cards and their rotation as value types with explicit time; the view does the drawing.
import Foundation

/// A Smart Stack (`stack` widget): several widgets in one slot that take turns.
public struct SmartStack: Equatable, Sendable {
    /// One card of the stack: a widget of its own, keyed `<stackId>:<cardId>`.
    public struct Card: Equatable, Sendable, Identifiable {
        public var id: String
        public var type: String
        public var options: JSONValue
    }

    public static let maxCards = 12
    /// Shown when the stack has no list at all.
    public static let defaultTypes = ["clock", "weather", "media"]

    public var cards: [Card]
    /// Seconds between turns: 0 = only by swipe or dot, otherwise 3 s to 10 minutes (default 10).
    public var interval: TimeInterval
    /// `options.showDots` (default on).
    public var showsDots: Bool

    public init(options: JSONValue) {
        cards = Self.cards(options["widgets"])
        showsDots = options["showDots"]?.boolValue != false
        switch options["interval"] {
        case nil, .null?:
            interval = 10
        case let .string(s)? where s.trimmingCharacters(in: .whitespaces).isEmpty:
            interval = 10
        case let value?:
            if let seconds = value.lenientDouble {
                interval = seconds > 0 ? min(600, max(3, seconds)) : 0
            } else {
                interval = 10
            }
        }
    }

    /// Changes when the cards or their timing change (a new layout from the computer): the view starts over then.
    public var identity: Identity {
        Identity(cards: cards.map { [$0.id, $0.type] }, interval: interval)
    }

    public struct Identity: Hashable, Sendable {
        var cards: [[String]]
        var interval: TimeInterval
    }

    /// Parses `options.widgets`: an array of `{id,type,options,enabled}` or type names, or a string (a JSON array,
    /// or names separated by commas or lines). No nested stacks or `command` cards; disabled cards are left out.
    static func cards(_ raw: JSONValue?) -> [Card] {
        var list: [JSONValue]
        var wasArray = false
        switch raw {
        case let .array(items)?:
            list = items
            wasArray = true
        case let .string(s)?:
            let text = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.hasPrefix("["), text.hasSuffix("]"), let parsed = try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)),
               let items = parsed.arrayValue {
                list = items
            } else {
                list = text.split(whereSeparator: { $0 == "," || $0 == "\n" })
                    .map { .string($0.trimmingCharacters(in: .whitespaces)) }
                    .filter { $0.stringValue?.isEmpty == false }
            }
        default:
            list = []
        }
        if list.isEmpty, !wasArray {
            return defaultTypes.enumerated().map { Card(id: "card-\($0.offset)", type: $0.element, options: .object([:])) }
        }
        var cards: [Card] = []
        for (index, item) in list.prefix(maxCards).enumerated() {
            var object = item
            if case let .string(s) = item {
                let text = s.trimmingCharacters(in: .whitespaces)
                if text.hasPrefix("{"), text.hasSuffix("}"), let parsed = try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)),
                   parsed["type"]?.stringValue != nil {
                    object = parsed
                } else {
                    if !text.isEmpty { cards.append(Card(id: "card-\(index)", type: text, options: .object([:]))) }
                    continue
                }
            }
            guard case .object = object, let type = object["type"]?.stringValue?.trimmingCharacters(in: .whitespaces),
                  !type.isEmpty,
                  object["enabled"]?.boolValue != false, object["active"]?.boolValue != false else { continue }
            let id: String
            switch object["id"] {
            case let .string(s)? where !s.isEmpty: id = s
            case let .number(n)?: id = JSONValue.number(n).int64Value.map(String.init) ?? String(n)
            default: id = "card-\(index)"
            }
            let options = object["options"].flatMap { $0 == .null ? nil : $0 } ?? .object([:])
            cards.append(Card(id: id, type: type, options: options))
        }
        return cards.filter { $0.type != "stack" && $0.type != "command" }
    }
}

/// Which card of a stack is shown, and when it turns next.
public struct StackRotation: Equatable, Sendable {
    public private(set) var index = 0
    public private(set) var isPaused = false
    public private(set) var lastTurn: Date
    public let count: Int
    public let interval: TimeInterval

    public init(count: Int, interval: TimeInterval, now: Date = Date()) {
        self.count = count
        self.interval = interval
        lastTurn = now
    }

    /// One second of the panel's clock. While the stack is off screen or paused, the turn waits a full interval
    /// from when it shows again. Returns true when the card changed.
    @discardableResult
    public mutating func tick(at now: Date, visible: Bool = true, busy: Bool = false) -> Bool {
        if !visible || isPaused {
            lastTurn = now
            return false
        }
        guard interval > 0, count > 1, !busy, now.timeIntervalSince(lastTurn) >= interval else { return false }
        index = (index + 1) % count
        lastTurn = now
        return true
    }

    /// A vertical swipe: up shows the next card, down the previous one. Restarts the timer.
    public mutating func swipe(next: Bool, at now: Date) {
        guard count > 1 else { return }
        index = (index + (next ? 1 : -1) + count) % count
        lastTurn = now
    }

    /// A dot: shows card `target`. Restarts the timer.
    public mutating func show(_ target: Int, at now: Date) {
        guard count > 1, (0..<count).contains(target) else { return }
        index = target
        lastTurn = now
    }

    /// The pause button or a long press on the dots.
    public mutating func togglePause(at now: Date) {
        guard count > 1 else { return }
        isPaused.toggle()
        lastTurn = now
    }

    /// Whether a drag is a stack swipe: mostly vertical, more than 30 pt, within 0.6 s. Returns `next` (up) or
    /// `previous` (down), nil otherwise.
    public static func swipeDirection(dx: Double, dy: Double, duration: TimeInterval) -> Bool? {
        guard duration < 0.6, abs(dy) > 30, abs(dy) > abs(dx) else { return nil }
        return dy < 0
    }
}

/// The `pagebuttons` widget: a button per listed page (or every page), and how many columns suit its shape.
public enum PageButtons {
    /// Indices of the pages to show: those in `options.ids` in panel order, or every page when the list is empty or
    /// names no page that exists.
    public static func pages(_ layout: PanelLayout, options: JSONValue) -> [Int] {
        let ids = options["ids"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let chosen = layout.pages.indices.filter { ids.isEmpty || ids.contains(layout.pages[$0].id) }
        return chosen.isEmpty ? Array(layout.pages.indices) : chosen
    }

    /// Columns for `count` buttons in a `width` × `height` box: buttons about twice as wide as tall, with few empty
    /// cells.
    public static func columns(count: Int, width: Double, height: Double) -> Int {
        guard count > 0, width > 0, height > 0 else { return 1 }
        var best = 1
        var score = Double.infinity
        for cols in 1...count {
            let rows = Double((count + cols - 1) / cols)
            let s = abs(log((width / Double(cols)) / (height / rows) / 2)) + 0.15 * (Double(cols) * rows - Double(count))
            if s < score {
                score = s
                best = cols
            }
        }
        return best
    }
}
