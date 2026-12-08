// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/lyrics.js` (`parseLrc`, `lyricAt`, `parsePlayerOffsets`,
// `offsetFor`) and `agent/PhoneBox.Agent/LyricsService.cs` (LyricsResult).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

/// `LyricsResult` on the agent (`LyricsService.cs`): the answer of `GET /api/lyrics`. `status` is `ok`, `notfound`,
/// `off` (this widget's lookup is off), `idle` (nothing to look up) or `error` (LRCLIB failed; asked again later).
public struct LyricsAnswer: Decodable, Equatable, Sendable {
    public var status: String
    public var title: String?
    public var artist: String?
    /// Timed lyrics in LRC form.
    public var synced: String?
    public var plain: String?
    public var instrumental: Bool

    public init(status: String, title: String? = nil, artist: String? = nil, synced: String? = nil,
                plain: String? = nil, instrumental: Bool = false) {
        self.status = status
        self.title = title
        self.artist = artist
        self.synced = synced
        self.plain = plain
        self.instrumental = instrumental
    }

    enum CodingKeys: String, CodingKey { case status, title, artist, synced, plain, instrumental }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = ((try? c.decodeIfPresent(String.self, forKey: .status)) ?? nil) ?? "error"
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil
        artist = (try? c.decodeIfPresent(String.self, forKey: .artist)) ?? nil
        synced = (try? c.decodeIfPresent(String.self, forKey: .synced)) ?? nil
        plain = (try? c.decodeIfPresent(String.self, forKey: .plain)) ?? nil
        instrumental = ((try? c.decodeIfPresent(Bool.self, forKey: .instrumental)) ?? nil) ?? false
    }

    /// The widget names itself (`pageId/widgetId`); the agent checks that widget's own lookup option.
    public static func path(page: String, widget: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let value = "\(page)/\(widget)".addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return "/api/lyrics?widget=\(value)"
    }

    public static let error = LyricsAnswer(status: "error")
}

/// One timed line.
public struct LyricLine: Equatable, Sendable {
    public var ms: Int64
    public var text: String

    public init(ms: Int64, text: String) {
        self.ms = ms
        self.text = text
    }
}

public enum LRC {
    /// Timed lines (`[01:02.50] words`) in time order. A line sung twice carries two times; lines without a time are
    /// left out.
    public static func parse(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for raw in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }) {
            var rest = Substring(raw)
            var stamps: [Int64] = []
            while true {
                let trimmed = rest.drop(while: { $0 == " " || $0 == "\t" })
                guard trimmed.first == "[", let close = trimmed.firstIndex(of: "]"),
                      let ms = stamp(trimmed[trimmed.index(after: trimmed.startIndex)..<close]) else { break }
                stamps.append(ms)
                rest = trimmed[trimmed.index(after: close)...]
            }
            guard !stamps.isEmpty else { continue }
            let words = rest.trimmingCharacters(in: .whitespaces)
            for ms in stamps { lines.append(LyricLine(ms: ms, text: words)) }
        }
        // stable: two lines at the same time keep their order
        return lines.enumerated().sorted { ($0.element.ms, $0.offset) < ($1.element.ms, $1.offset) }.map(\.element)
    }

    /// `mm:ss`, `mm:ss.xx` or `mm:ss:xx` → ms; nil for a tag like `[ar: Artist]`.
    static func stamp(_ s: Substring) -> Int64? {
        let parts = s.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, (1...3).contains(parts[0].count), parts[0].allSatisfy(\.isNumber),
              let minutes = Int64(parts[0]) else { return nil }
        let secondsText = parts[1].replacingOccurrences(of: ":", with: ".")
        let pieces = secondsText.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(pieces.count), (1...2).contains(pieces[0].count), pieces[0].allSatisfy(\.isNumber) else {
            return nil
        }
        if pieces.count == 2 {
            guard (1...3).contains(pieces[1].count), pieces[1].allSatisfy(\.isNumber) else { return nil }
        }
        guard let seconds = Double(secondsText) else { return nil }
        return Int64(((Double(minutes) * 60 + seconds) * 1000).rounded())
    }

    /// The line being sung at `ms` (the last one that has started), or nil before the first.
    public static func index(_ lines: [LyricLine], at ms: Double) -> Int? {
        var lo = 0, hi = lines.count - 1
        var at: Int?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if Double(lines[mid].ms) <= ms { at = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return at
    }
}

/// The Synced lyrics widget's options (`widgets[].options`).
public struct LyricsOptions: Equatable, Sendable {
    public var title: String?
    /// "Look up lyrics on LRCLIB": off unless turned on.
    public var lookup: Bool
    /// ms, -5000…5000: a positive value shows the lines earlier.
    public var offset: Int64
    /// Per-player offsets by lower-case player name ("Apple Music=1000").
    public var playerOffsets: [String: Int64]
    /// Show plain (untimed) lyrics as a page when there are no timed ones.
    public var plain: Bool

    public init(_ options: JSONValue) {
        title = options["title"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
        lookup = options["lookup"]?.boolValue == true
        offset = Self.clamp(options["offset"]?.doubleValue ?? Double(options["offset"]?.stringValue ?? "") ?? 0)
        playerOffsets = Self.parseOffsets(options["playerOffsets"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        plain = options["plain"]?.boolValue != false
    }

    static func clamp(_ ms: Double) -> Int64 {
        guard ms.isFinite else { return 0 }
        return Int64(max(-5000, min(5000, ms.rounded())))
    }

    /// `Name=ms` lines; one without a value or a number is skipped (it must not replace the general offset with 0).
    public static func parseOffsets(_ list: [String]) -> [String: Int64] {
        var map: [String: Int64] = [:]
        for raw in list {
            guard let eq = raw.lastIndex(of: "="), eq != raw.startIndex else { continue }
            let name = raw[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            let value = raw[raw.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !value.isEmpty, let ms = Double(value), ms.isFinite else { continue }
            map[name] = clamp(ms)
        }
        return map
    }

    /// The offset for the player named `app`: its own when it has one, else the general one.
    public func offset(for app: String) -> Int64 {
        playerOffsets[app.trimmingCharacters(in: .whitespaces).lowercased()] ?? offset
    }
}

/// What the Synced lyrics widget shows.
public enum LyricsDisplay: Equatable, Sendable {
    case idle
    case loading
    case off
    case notFound
    case instrumental
    case error
    /// Timed lines that follow the position.
    case timed([LyricLine])
    /// Words as a page that does not move, and why.
    case page([String], note: PageNote)

    public enum PageNote: Equatable, Sendable {
        /// Only plain lyrics exist.
        case plain
        /// Timed lyrics, but the player reports no position.
        case noPosition
    }

    /// The message shown instead of lines.
    public var message: String? {
        switch self {
        case .idle: return L("Nothing is playing on the computer")
        case .loading: return L("Looking for the lyrics…")
        case .off: return L("Turn on \"Look up lyrics\" for this widget on the computer")
        case .notFound: return L("No lyrics found for this song")
        case .instrumental: return L("Instrumental")
        case .error: return L("The lyrics could not be loaded. Trying again soon.")
        case .timed: return nil
        case let .page(_, note):
            return note == .plain ? L("These lyrics are not timed") : L("The player does not report its position")
        }
    }

    /// From the song (`hasTrack`), the answer (nil while it loads) and whether the player reports a position.
    public static func make(hasTrack: Bool, answer: LyricsAnswer?, hasPosition: Bool, showPlain: Bool) -> LyricsDisplay {
        guard hasTrack else { return .idle }
        guard let answer else { return .loading }
        switch answer.status {
        case "off": return .off
        case "idle": return .idle
        case "ok", "notfound": break
        default: return .error
        }
        let lines = answer.synced.map(LRC.parse) ?? []
        let plain = showPlain ? answer.plain.flatMap { $0.isEmpty ? nil : $0 } : nil
        if answer.status == "notfound" || (!answer.instrumental && lines.isEmpty && plain == nil) { return .notFound }
        if answer.instrumental && lines.isEmpty { return .instrumental }
        if !lines.isEmpty {
            return hasPosition ? .timed(lines) : .page(lines.map(\.text), note: .noPosition)
        }
        return .page(plain!.components(separatedBy: .newlines), note: .plain)
    }

    /// The position to seek to so that `line` is lit: its time minus the offset, within the song.
    public static func seekTarget(_ line: LyricLine, offset: Int64, durationMs: Int64) -> Int64 {
        max(0, min(durationMs, line.ms - offset))
    }

    /// Seconds before an answer that failed is asked again.
    public static let retryAfter: TimeInterval = 30
}
