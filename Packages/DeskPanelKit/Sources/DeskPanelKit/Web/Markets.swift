// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/web.js` (`W.hackernews`, `W.exchange`, `W.crypto`,
// `W.image`) and `www/widgets/helpers.js` (`fmtNum`, `lines`).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

/// Widget options that are a list: an array, or text with one entry per line.
public enum WebOptions {
    public static func lines(_ value: JSONValue?, default fallback: [String]) -> [String] {
        let raw: [String]
        if let array = value?.arrayValue {
            raw = array.map { $0.stringValue ?? $0.doubleValue.map { String($0) } ?? "" }
        } else if let text = value?.stringValue {
            raw = text.components(separatedBy: "\n")
        } else {
            raw = fallback
        }
        return raw.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    public static func text(_ value: JSONValue?) -> String? {
        guard let text = value?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    /// A number the computer may have saved as a number or as text.
    public static func number(_ value: JSONValue?) -> Double? {
        if let n = value?.doubleValue, n.isFinite { return n }
        if let s = value?.stringValue, let n = Double(s.trimmingCharacters(in: .whitespaces)), n.isFinite { return n }
        return nil
    }
}

public enum MarketFormat {
    /// The stock panel's price: no decimals from 1 000, two from 10, four significant digits below.
    public static func number(_ value: Double?, locale: Locale = .current) -> String {
        guard let value, value.isFinite else { return "—" }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        if value >= 1000 {
            formatter.maximumFractionDigits = 0
        } else if value >= 10 {
            formatter.minimumFractionDigits = 2
            formatter.maximumFractionDigits = 2
        } else {
            formatter.usesSignificantDigits = true
            formatter.minimumSignificantDigits = 4
            formatter.maximumSignificantDigits = 4
        }
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// "▲ 1.23%" or "▼ 0.40%".
    public static func change(_ percent: Double) -> String {
        (percent >= 0 ? "▲ " : "▼ ") + String(format: "%.2f%%", abs(percent))
    }
}

// MARK: - Hacker News

public struct HackerNewsStory: Decodable, Equatable, Sendable, Identifiable {
    public var id: Int64
    public var title: String
    public var url: String?
    public var score: Int
    public var comments: Int

    enum CodingKeys: String, CodingKey { case id, title, url, score, descendants }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int64.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        url = try? c.decodeIfPresent(String.self, forKey: .url)
        score = (try? c.decodeIfPresent(Int.self, forKey: .score)) ?? 0
        comments = (try? c.decodeIfPresent(Int.self, forKey: .descendants)) ?? 0
    }

    /// The story's site, or Hacker News itself for an Ask or Show post.
    public var site: String {
        guard let url, let host = URL(string: url)?.host else { return "news.ycombinator.com" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// "▲ 574 · 211 comments · example.com".
    public var meta: String { L("▲ \(score) · \(comments) comments · \(site)") }
}

public enum HackerNews {
    public static let topStoriesURL = URL(string: "https://hacker-news.firebaseio.com/v0/topstories.json")!
    public static func itemURL(_ id: Int64) -> URL { URL(string: "https://hacker-news.firebaseio.com/v0/item/\(id).json")! }

    /// The first 15 top stories, in order; a story that does not load is left out.
    public static func load(_ fetcher: any WebFetching) async throws -> [HackerNewsStory] {
        let ids = try await fetcher.json(topStoriesURL, as: [Int64].self).prefix(15)
        return await withTaskGroup(of: (Int, HackerNewsStory?).self) { group in
            for (index, id) in ids.enumerated() {
                group.addTask { (index, try? await fetcher.json(itemURL(id), as: HackerNewsStory.self)) }
            }
            var stories: [(Int, HackerNewsStory)] = []
            for await (index, story) in group { if let story { stories.append((index, story)) } }
            return stories.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// Top stories, every 15 minutes.
    @MainActor
    public static func feed(host: HostID) -> WebFeed<[HackerNewsStory]> {
        WebFeeds.feed(host: host, key: "hn") {
            WebFeed(hostID: host, key: "hn", maxAge: 15 * 60) { try await load($0) }
        }
    }

    /// Rows that fit in `height` points (33 a row under a 30-point title), at least one.
    public static func rows(height: Double) -> Int { max(1, Int(((height - 30) / 33).rounded(.down))) }
}

// MARK: - Exchange rates (Frankfurter, ECB)

public struct ExchangeOptions: Equatable, Sendable {
    public var base: String
    public var symbols: [String]

    public init(options: JSONValue) {
        base = (WebOptions.text(options["base"]) ?? "EUR").uppercased()
        symbols = Array(WebOptions.lines(options["symbols"], default: ["TRY", "USD", "GBP"]).map { $0.uppercased() }.prefix(8))
    }

    private static func safe(_ code: String) -> String { code.filter { $0.isLetter || $0.isNumber } }

    /// The last 31 days of rates for these currencies.
    public func url(now: Date = Date()) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        let from = formatter.string(from: now.addingTimeInterval(-31 * 86_400))
        let list = symbols.map(Self.safe).joined(separator: ",")
        return URL(string: "https://api.frankfurter.dev/v1/\(from)..?base=\(Self.safe(base))&symbols=\(list)")!
    }

    public var key: String { "fx:\(base):\(symbols.joined(separator: ","))" }
}

public struct ExchangeSeries: Decodable, Equatable, Sendable {
    /// Rates by day (`yyyy-MM-dd`) and currency.
    public var rates: [String: [String: Double]]

    enum CodingKeys: String, CodingKey { case rates }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rates = (try? c.decode([String: [String: Double]].self, forKey: .rates)) ?? [:]
    }

    public var days: [String] { rates.keys.sorted() }
    public var lastDay: String? { days.last }

    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String { symbol }
        public var symbol: String
        public var last: Double?
        /// Change since the day before, percent; nil with one day.
        public var change: Double?
        public var series: [Double]
        public var rising: Bool { (series.last ?? 0) >= (series.first ?? 0) }
    }

    public func rows(_ symbols: [String]) -> [Row] {
        let days = days
        return symbols.map { symbol in
            let series = days.compactMap { rates[$0]?[symbol] }.filter { $0.isFinite && $0 > 0 }
            let last = series.last
            let previous = series.count >= 2 ? series[series.count - 2] : nil
            let change = last.flatMap { last in previous.map { (last - $0) / $0 * 100 } }
            return Row(symbol: symbol, last: last, change: change, series: series)
        }
    }

    @MainActor
    public static func feed(host: HostID, options: ExchangeOptions) -> WebFeed<ExchangeSeries> {
        WebFeeds.feed(host: host, key: options.key) {
            WebFeed(hostID: host, key: options.key, maxAge: 60 * 60) { fetcher in
                try await fetcher.json(options.url(), as: ExchangeSeries.self)
            }
        }
    }
}

// MARK: - Crypto (CoinGecko)

public struct CryptoOptions: Equatable, Sendable {
    public var coins: [String]
    public var currency: String

    public init(options: JSONValue) {
        coins = Array(WebOptions.lines(options["coins"], default: ["bitcoin", "ethereum", "solana"])
            .map { $0.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" } }
            .filter { !$0.isEmpty }.prefix(8))
        currency = (WebOptions.text(options["currency"]) ?? "usd").lowercased().filter { $0.isLetter }
    }

    public var url: URL {
        URL(string: "https://api.coingecko.com/api/v3/coins/markets?vs_currency=\(currency)&ids=\(coins.joined(separator: ","))"
            + "&sparkline=true&price_change_percentage=24h")!
    }

    public var key: String { "cg:\(currency):\(coins.joined(separator: ","))" }
}

public struct CryptoPrice: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var symbol: String
    public var price: Double?
    public var change24h: Double
    /// Seven days of prices.
    public var week: [Double]

    enum CodingKeys: String, CodingKey {
        case id, symbol, price = "current_price", change24h = "price_change_percentage_24h", sparkline = "sparkline_in_7d"
    }

    enum SparklineKeys: String, CodingKey { case price }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        symbol = ((try? c.decodeIfPresent(String.self, forKey: .symbol)) ?? nil)?.uppercased() ?? ""
        price = try? c.decodeIfPresent(Double.self, forKey: .price)
        change24h = ((try? c.decodeIfPresent(Double.self, forKey: .change24h)) ?? nil) ?? 0
        let spark = try? c.nestedContainer(keyedBy: SparklineKeys.self, forKey: .sparkline)
        week = ((try? spark?.decodeIfPresent([Double?].self, forKey: .price)) ?? nil)?.compactMap { $0 } ?? []
    }

    @MainActor
    public static func feed(host: HostID, options: CryptoOptions) -> WebFeed<[CryptoPrice]> {
        WebFeeds.feed(host: host, key: options.key) {
            WebFeed(hostID: host, key: options.key, maxAge: 5 * 60) { fetcher in
                try await fetcher.json(options.url, as: [CryptoPrice].self)
            }
        }
    }
}

// MARK: - Image

public struct WebImageOptions: Equatable, Sendable {
    /// The address, when it is `http(s)`; only `https` loads (no ATS exceptions).
    public var url: URL?
    /// Reload every this many minutes; 0 = once.
    public var minutes: Double
    public var fill: Bool
    public var caption: String?

    public init(options: JSONValue) {
        let raw = options["url"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        url = raw.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil ? URL(string: raw) : nil
        minutes = max(0, WebOptions.number(options["minutes"]) ?? 0)
        fill = options["fit"]?.stringValue != "contain"
        caption = WebOptions.text(options["caption"])
    }

    public var isHTTPS: Bool { url?.scheme?.lowercased() == "https" }

    /// The address to load at `now`: with a changing `_t` when it reloads, so a webcam's cache never answers.
    public func address(now: Date = Date()) -> URL? {
        guard let url else { return nil }
        guard minutes > 0 else { return url }
        let joiner = url.absoluteString.contains("?") ? "&" : "?"
        return URL(string: url.absoluteString + joiner + "_t=\(Int64(now.timeIntervalSince1970 * 1000))")
    }

    public var key: String { "image:\(minutes):" + (url?.absoluteString ?? "") }

    /// The picture's bytes, loaded once or every `minutes`.
    @MainActor
    public static func feed(host: HostID, options: WebImageOptions) -> WebFeed<Data> {
        WebFeeds.feed(host: host, key: options.key) {
            WebFeed(hostID: host, key: options.key, maxAge: options.minutes > 0 ? options.minutes * 60 : .greatestFiniteMagnitude) { fetcher in
                guard let url = options.address() else { throw WebFetchError.badAnswer }
                let (status, body) = try await fetcher.get(url, timeout: 15)
                guard status == 200, !body.isEmpty else { throw WebFetchError.status(status) }
                return body
            }
        }
    }
}
