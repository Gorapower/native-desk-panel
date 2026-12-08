// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/clipboard.js`.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// Clipboard history (`clipboard`, agent 0.10.10+, Windows): `GET /api/clipboard`, `POST /api/clipboard/{id}?widget=`
// and `POST /api/clipboard/clear`. Shapes from `ClipItem` (ClipboardHistory.cs).

public struct ClipboardAnswer: Decodable, Equatable, Sendable {
    /// This phone shows a Clipboard history widget that remembers copies, and the computer records them.
    public var recording: Bool
    /// False on Linux and macOS: the history is Windows-only.
    public var windows: Bool
    public var items: [ClipboardItem]

    public init(recording: Bool, windows: Bool, items: [ClipboardItem] = []) {
        self.recording = recording
        self.windows = windows
        self.items = items
    }

    enum CodingKeys: String, CodingKey { case recording, windows, items }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recording = c.lenient(.recording) ?? false
        windows = c.lenient(.windows) ?? false
        items = c.lenient(.items) ?? []
    }

    public static let path = "/api/clipboard"
    public static let clearPath = "/api/clipboard/clear"
    public static let interval: TimeInterval = 2

    /// `POST /api/clipboard/{id}?widget=<page>/<widget>`: put this copy back on the computer's clipboard (and paste
    /// it when the widget's `paste` is on). Sent once.
    public static func usePath(_ id: Int, widget: WidgetKey) -> String {
        ServicePath.make("/api/clipboard/\(id)", [("widget", widget.agentReference)])
    }

    public enum Body: Equatable, Sendable {
        case message(String)
        case list([ClipboardItem])
    }

    public var body: Body {
        if !windows { return .message(L("Clipboard history works on Windows computers.")) }
        if !recording { return .message(L("Turn on “Remember what is copied” in the widget’s settings on the computer.")) }
        if items.isEmpty { return .message(L("Copy some text on the computer.")) }
        return .list(items)
    }
}

public struct ClipboardItem: Decodable, Equatable, Sendable, Identifiable {
    public var id: Int
    /// Up to 300 characters (with "…" when cut).
    public var text: String
    /// The full length.
    public var chars: Int
    /// Unix ms.
    public var at: Int64

    public init(id: Int, text: String, chars: Int, at: Int64) {
        self.id = id
        self.text = text
        self.chars = chars
        self.at = at
    }

    enum CodingKeys: String, CodingKey { case id, text, chars, at }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = Int(c.lenientInt(.id) ?? 0)
        text = c.lenient(.text) ?? ""
        chars = Int(c.lenientInt(.chars) ?? Int64(text.count))
        at = c.lenientInt(.at) ?? 0
    }

    /// Whitespace runs as one space, for a one-line row.
    public var line: String {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }
}
