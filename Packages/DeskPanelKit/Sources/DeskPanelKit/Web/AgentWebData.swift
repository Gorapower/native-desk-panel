// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/web.js` (`W.feeds`, `W.stocks`, `W.guba`) and the
// agent's answers in `agent/PhoneBox.Agent/Program.cs` (`/api/feeds`, `/api/stocks`, `/api/stocks/minutes`,
// `/api/guba`), `FeedMonitor.cs`, `Stocks.cs` and `GubaFeed.cs`.
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

// MARK: - News feeds (`GET /api/feeds`, `POST /api/feeds/open?id=`)

/// The headlines the computer fetched from its RSS and Atom feeds. The article addresses stay on the computer: the
/// phone opens one there by its id.
public struct FeedsSnapshot: Decodable, Equatable, Sendable {
    public struct Item: Decodable, Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var source: String
        /// Unix milliseconds; 0 when the feed gave no date.
        public var published: Int64
        public var category: String
        public var openable: Bool

        enum CodingKeys: String, CodingKey { case id, title, source, published, category, openable }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = c.lenientID(.id) ?? ""
            title = c.lenient(.title, String.self) ?? ""
            source = c.lenient(.source, String.self) ?? ""
            published = c.lenientInt(.published) ?? 0
            category = c.lenient(.category, String.self) ?? ""
            openable = c.lenient(.openable, Bool.self) ?? false
        }
    }

    public var items: [Item]
    /// Unix milliseconds of the last fetch; 0 before the first.
    public var updated: Int64
    /// "Feed name: reason" for each feed that failed.
    public var errors: [String]
    /// Some widget on the computer allows opening articles.
    public var canOpen: Bool

    enum CodingKeys: String, CodingKey { case items, updated, errors, canOpen }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = (c.lenient(.items, [Lossy<Item>].self) ?? []).compactMap(\.value).filter { !$0.id.isEmpty }
        updated = c.lenientInt(.updated) ?? 0
        errors = (c.lenient(.errors, [JSONValue].self) ?? []).compactMap(\.stringValue)
        canOpen = c.lenient(.canOpen, Bool.self) ?? false
    }
}

/// A Feeds widget's options and which headlines it shows.
public struct FeedsOptions: Equatable, Sendable {
    public static let shown = 60

    /// nil: the default "News"; "": no title.
    public var title: String?
    public var feed: String
    public var category: String
    public var showSource: Bool
    public var showTime: Bool
    /// 1, 2 or 3 lines per headline.
    public var lines: Int
    /// "Open articles on the PC" on this widget (the computer checks that some widget allows it).
    public var open: Bool

    public init(options: JSONValue) {
        title = options["title"]?.stringValue
        feed = (options["feed"]?.stringValue ?? "").trimmingCharacters(in: .whitespaces)
        category = (options["category"]?.stringValue ?? "").trimmingCharacters(in: .whitespaces)
        showSource = options["showSource"]?.boolValue ?? true
        showTime = options["showTime"]?.boolValue ?? true
        let lines = options["lines"]?.stringValue ?? options["lines"]?.doubleValue.map { String(Int($0)) } ?? "1"
        self.lines = ["2", "3"].contains(lines) ? Int(lines)! : 1
        open = options["open"]?.boolValue == true
    }

    public var shownTitle: String? {
        guard let title else { return L("News") }
        return title.isEmpty ? nil : title
    }

    public func items(_ snapshot: FeedsSnapshot) -> [FeedsSnapshot.Item] {
        let feed = feed.lowercased(), category = category.lowercased()
        return Array(snapshot.items.filter { item in
            (feed.isEmpty || item.source.lowercased() == feed) && (category.isEmpty || item.category.lowercased() == category)
        }.prefix(Self.shown))
    }

    /// The feed errors this widget shows (only its own feed's when it shows one).
    public func errors(_ snapshot: FeedsSnapshot) -> [String] {
        let feed = feed.lowercased()
        return snapshot.errors.filter { feed.isEmpty || $0.lowercased().hasPrefix(feed + ":") }
    }

    /// A tap opens articles: this widget allows it and the computer does.
    public func canOpen(_ snapshot: FeedsSnapshot?) -> Bool { open && snapshot?.canOpen == true }

    /// What the widget says when it has no headline to show.
    public func emptyText(_ snapshot: FeedsSnapshot) -> String {
        if let error = errors(snapshot).first { return error }
        if snapshot.updated > 0, !snapshot.items.isEmpty {
            let name = !category.isEmpty && !feed.isEmpty ? "\(category) · \(feed)" : (category.isEmpty ? feed : category)
            return L("No headlines from “\(name)”")
        }
        return L("Add a feed in Settings › General on the computer")
    }

    /// One line under a headline: "Feed · 5 min ago".
    public func meta(_ item: FeedsSnapshot.Item, now: Date = Date()) -> String {
        [showSource ? item.source : "",
         showTime && item.published > 0 ? SkyFormat.ago(Date(timeIntervalSince1970: Double(item.published) / 1000), now: now) : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    public static func openPath(id: String) -> String { "/api/feeds/open?id=" + DeckPath.encode(id) }
}

/// The ids of the articles this phone opened from one host (the last 500), kept in that host's local store: an opened
/// headline loses its accent.
public enum FeedsReadList {
    public static let storeKey = "web.feedsRead"
    public static let limit = 500

    public static func adding(_ id: String, to ids: [String]) -> [String] {
        Array((ids.filter { $0 != id } + [id]).suffix(limit))
    }
}

// MARK: - Stocks (`GET /api/stocks`, `GET /api/stocks/minutes?code=`)

public struct StockQuote: Decodable, Equatable, Sendable, Identifiable {
    public var id: String { code }
    public var code: String
    public var name: String
    public var englishName: String?
    public var price: Double
    public var prevClose: Double
    public var change: Double
    public var changePercent: Double

    enum CodingKeys: String, CodingKey { case code, name, englishName, price, prevClose, change, changePct }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.lenient(.code, String.self) ?? ""
        name = c.lenient(.name, String.self) ?? ""
        englishName = c.lenient(.englishName, String.self)
        price = c.lenient(.price, Double.self) ?? 0
        prevClose = c.lenient(.prevClose, Double.self) ?? 0
        change = c.lenient(.change, Double.self) ?? 0
        changePercent = c.lenient(.changePct, Double.self) ?? 0
    }

    /// The Chinese name for a Chinese reader, else the English one; the code when there is neither.
    public func displayName(chinese: Bool) -> String {
        let shown = chinese ? name : (englishName?.isEmpty == false ? englishName! : name)
        return shown.isEmpty ? code : shown
    }

    /// "+1.23%".
    public var percentText: String { (changePercent > 0 ? "+" : "") + String(format: "%.2f%%", changePercent) }
    /// "+0.45".
    public var changeText: String { (change > 0 ? "+" : "") + String(format: "%.2f", change) }
}

public struct StocksSnapshot: Decodable, Equatable, Sendable {
    public var quotes: [StockQuote]
    /// Unix milliseconds.
    public var updated: Int64?
    /// Set when the last fetch failed and the quotes are older.
    public var error: String?

    enum CodingKeys: String, CodingKey { case quotes, updated, error }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        quotes = (c.lenient(.quotes, [Lossy<StockQuote>].self) ?? []).compactMap(\.value).filter { !$0.code.isEmpty }
        updated = c.lenientInt(.updated)
        error = c.lenient(.error, String.self)
    }
}

public struct StockMinutes: Decodable, Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        /// "0931" (local market time).
        public var time: String
        public var price: Double
    }

    public var points: [Point]
    public var prevClose: Double
    public var error: String?

    enum CodingKeys: String, CodingKey { case points, prevClose, error }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rows = c.lenient(.points, [JSONValue].self) ?? []
        points = rows.compactMap { row in
            guard let pair = row.arrayValue, pair.count >= 2, let price = pair[1].doubleValue, price.isFinite, price > 0 else { return nil }
            return Point(time: pair[0].stringValue ?? pair[0].doubleValue.map { String(Int($0)) } ?? "", price: price)
        }
        prevClose = c.lenient(.prevClose, Double.self) ?? 0
        error = c.lenient(.error, String.self)
    }

    public static func path(code: String) -> String { "/api/stocks/minutes?code=" + DeckPath.encode(code) }
}

/// The Stocks widget's options and the chart geometry.
public struct StocksOptions: Equatable, Sendable {
    public var chart: Bool
    public var rows: Int
    public var columns: Int
    /// Green on a rise (else the A-share colours: red on a rise).
    public var greenUp: Bool

    public init(options: JSONValue) {
        chart = (options["mode"]?.stringValue ?? "list") == "chart"
        greenUp = options["colours"]?.stringValue == "green-up"
        let grid = options["chartGrid"]?.stringValue ?? ""
        let parts = grid.trimmingCharacters(in: .whitespaces)
            .components(separatedBy: CharacterSet(charactersIn: "*xX×")).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, let r = Int(parts[0]), let c = Int(parts[1]) {
            rows = min(5, max(1, r))
            columns = min(5, max(1, c))
        } else {
            columns = max(1, min(4, Int(WebOptions.number(options["chartCount"]) ?? 2)))
            rows = 1
        }
    }

    public var count: Int { rows * columns }

    static func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

    /// -1 falling, 0 flat, 1 rising.
    public static func direction(_ percent: Double) -> Int { percent > 0 ? 1 : percent < 0 ? -1 : 0 }

    /// Where each point sits across the chart, 0…1: by clock on the market's whole day for Shanghai and Shenzhen
    /// (09:15–15:30) and Hong Kong (09:30–16:00), so half a day fills half the chart; else spread evenly.
    public static func xPositions(_ points: [StockMinutes.Point], code: String) -> [Double] {
        let n = points.count
        guard n > 0 else { return [] }
        func minutes(_ s: String) -> Int? {
            guard s.count == 4, s.allSatisfy(Self.isDigit), let h = Int(s.prefix(2)), let m = Int(s.suffix(2)) else { return nil }
            return h * 60 + m
        }
        let window: (Int, Int)? = code.hasPrefix("sh") || code.hasPrefix("sz") ? (9 * 60 + 15, 15 * 60 + 30)
            : code.hasPrefix("hk") ? (9 * 60 + 30, 16 * 60) : nil
        if let (start, end) = window, minutes(points[0].time) != nil {
            return points.map { p in Double((minutes(p.time) ?? start) - start) / Double(end - start) }
        }
        return points.indices.map { n > 1 ? Double($0) / Double(n - 1) : 0 }
    }
}

// MARK: - Stock forum (`GET /api/guba?code=&count=`)

public struct GubaSnapshot: Decodable, Equatable, Sendable {
    public struct Post: Decodable, Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var author: String
        /// "2026-11-23 22:35:10".
        public var time: String
        public var reads: Int64
        public var comments: Int64

        enum CodingKeys: String, CodingKey { case id, title, author, time, reads, comments }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = c.lenientID(.id) ?? UUID().uuidString
            title = c.lenient(.title, String.self) ?? ""
            author = c.lenient(.author, String.self) ?? ""
            time = c.lenient(.time, String.self) ?? ""
            reads = c.lenientInt(.reads) ?? 0
            comments = c.lenientInt(.comments) ?? 0
        }

        /// "11-23 22:35".
        public var shortTime: String {
            let chars = Array(time)
            guard chars.count >= 16 else { return time }
            return String(chars[5..<16])
        }
    }

    public var posts: [Post]
    public var updated: Int64?
    /// "stale" when the posts are older than the last try.
    public var error: String?

    enum CodingKeys: String, CodingKey { case posts, updated, error }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        posts = (c.lenient(.posts, [Lossy<Post>].self) ?? []).compactMap(\.value)
        updated = c.lenientInt(.updated)
        error = c.lenient(.error, String.self)
    }
}

public struct GubaOptions: Equatable, Sendable {
    /// Six digits, or nil (the widget says the code is not valid).
    public var code: String?
    public var count: Int

    public init(options: JSONValue) {
        let raw = (options["code"]?.stringValue ?? options["code"]?.doubleValue.map { String(Int($0)) } ?? "002317")
            .trimmingCharacters(in: .whitespaces)
        code = raw.count == 6 && raw.allSatisfy(Self.isDigit) ? raw : nil
        count = max(1, min(15, Int(WebOptions.number(options["count"]) ?? 10)))
    }

    public var path: String? { code.map { "/api/guba?code=\($0)&count=\(count)" } }

    static func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }
}
