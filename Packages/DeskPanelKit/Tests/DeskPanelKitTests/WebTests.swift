import Foundation
import XCTest
@testable import DeskPanelKit
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

/// Answers the phone's public-web requests from the recorded responses in `Fixtures/synthetic/web/recorded/`. Nothing
/// reaches a real service.
final class RecordedWeb: WebFetching, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [URL] = []
    private let routes: [(String, String)]
    var failing = false

    init(_ routes: [(String, String)]) { self.routes = routes }

    var requests: [URL] { lock.lock(); defer { lock.unlock() }; return log }

    func get(_ url: URL, timeout: TimeInterval) async throws -> (status: Int, body: Data) {
        lock.lock(); log.append(url); let failing = failing; lock.unlock()
        if failing { throw WebFetchError.unreachable }
        guard let (_, file) = routes.first(where: { url.absoluteString.contains($0.0) }) else { return (404, Data()) }
        return (200, try Fixture.data("synthetic/web/recorded/" + file))
    }

    static var all: RecordedWeb { RecordedWeb([
        ("api.open-meteo.com/v1/forecast", "open-meteo-forecast.json"),
        ("air-quality-api.open-meteo.com", "open-meteo-air-quality.json"),
        ("api.frankfurter.dev", "frankfurter-eur.json"),
        ("api.coingecko.com", "coingecko-markets.json"),
        ("hacker-news.firebaseio.com/v0/topstories.json", "hackernews/topstories.json"),
    ] + hackerNewsItems) }

    static var hackerNewsItems: [(String, String)] {
        let ids = (try? JSONDecoder().decode([Int64].self, from: Fixture.data("synthetic/web/recorded/hackernews/topstories.json"))) ?? []
        return ids.map { ("/v0/item/\($0).json", "hackernews/\($0).json") }
    }
}

private let hostA = HostID(String(repeating: "a", count: 64))
private let hostB = HostID(String(repeating: "b", count: 64))

private func web(_ file: String) throws -> Data { try Fixture.data("synthetic/web/" + file) }

// MARK: - Weather and sky (Open-Meteo, recorded)

final class WeatherTests: XCTestCase {
    private func forecast() throws -> WeatherForecast {
        try JSONDecoder().decode(WeatherForecast.self, from: Fixture.data("synthetic/web/recorded/open-meteo-forecast.json"))
    }

    func testPlaceFromConfigAndDefaults() {
        let config: JSONValue = .object(["weather": .object(["city": .string("Oslo"), "lat": .number(59.91), "lon": .number(10.75),
                                                             "unit": .string("fahrenheit"), "model": .string("ecmwf_ifs025")])])
        let place = WeatherPlace(config: config)
        XCTAssertEqual(place.city, "Oslo")
        XCTAssertTrue(place.fahrenheit)
        XCTAssertEqual(place.model, "ecmwf_ifs025")
        XCTAssertTrue(place.forecastURL.absoluteString.contains("latitude=59.91&longitude=10.75"))
        XCTAssertTrue(place.forecastURL.absoluteString.hasSuffix("&models=ecmwf_ifs025"))
        XCTAssertEqual(place.degrees(0), 32)
        // nothing set: the stock default; a model that is not a plain name never reaches the address
        XCTAssertEqual(WeatherPlace(config: nil), .standard)
        let odd = WeatherPlace(config: .object(["weather": .object(["lat": .number(1), "lon": .number(2), "model": .string("x&y=1")])]))
        XCTAssertEqual(odd.model, "")
        XCTAssertFalse(odd.forecastURL.absoluteString.contains("models"))
        XCTAssertEqual(WeatherPlace(config: .object(["weather": .object(["lat": .number(200), "lon": .number(2)])])).latitude, 59.437)
    }

    /// F-1: the weather line under the AOD clock asks for a forecast only in AOD and only with a place set
    /// (`main.js` `aodWeatherWanted`: a city and numeric coordinates).
    func testAODWeatherLineNeedsAODAndAPlace() throws {
        let oslo: JSONValue = .object(["weather": .object(["city": .string("Oslo"), "lat": .number(59.91), "lon": .number(10.75),
                                                           "unit": .string("fahrenheit")])])
        let place = try XCTUnwrap(WeatherPlace.aod(true, config: oslo))
        XCTAssertEqual(place.city, "Oslo")
        XCTAssertEqual(place.latitude, 59.91)
        XCTAssertTrue(place.fahrenheit)
        XCTAssertNil(WeatherPlace.aod(false, config: oslo), "the night screen without AOD has no weather line")
        XCTAssertNil(WeatherPlace.aod(true, config: nil), "no place: never the stock default place")
        XCTAssertNil(WeatherPlace.aod(true, config: .object(["weather": .object(["city": .string(""), "lat": .number(1), "lon": .number(2)])])))
        XCTAssertNil(WeatherPlace.aod(true, config: .object(["weather": .object(["city": .string("Oslo"), "lat": .null, "lon": .number(2)])])))
        XCTAssertNil(WeatherPlace.aod(true, config: .object(["weather": .object(["city": .string("Oslo"), "lat": .string("59"), "lon": .number(2)])])))
        let stock = try JSONDecoder().decode(JSONValue.self, from: Fixture.data("stock-0.10.19/config/system.json"))
        XCTAssertEqual(WeatherPlace.aod(true, config: stock["config"] ?? stock)?.city, "Tallinn")
    }

    func testRecordedForecastDecodesAndReadsLikeTheStockPanel() throws {
        let f = try forecast()
        XCTAssertEqual(f.utcOffsetSeconds, 7200)
        XCTAssertEqual(f.current.code, 3)
        let now = try XCTUnwrap(WeatherNow(forecast: f, place: .standard))
        XCTAssertEqual(now.temperature, "3°")
        XCTAssertEqual(now.description, "Overcast · Tallinn")
        XCTAssertEqual(now.range, "↑5° ↓2° · Feels like -4°")
        XCTAssertEqual(now.symbol, "cloud.fill")
        XCTAssertEqual(WeatherNow(forecast: f, place: .standard, humidity: true)?.range, "↑5° ↓2° · Feels like -4° · 73% humidity")
        XCTAssertEqual(WeatherCondition.of(0).symbol(isDay: false), "moon.stars.fill")
        XCTAssertEqual(WeatherCondition.of(1234).text, "—")
    }

    func testAnErrorAnswerIsNotAForecast() {
        XCTAssertThrowsError(try WeatherReport(data: Data(#"{"error":true,"reason":"Latitude must be in range"}"#.utf8)))
    }

    func testHourlyStartsAtTheCurrentHourAndSkipsEveryOtherWhenFewFit() throws {
        let f = try forecast()
        let twelve = ForecastLayout.hourly(f, place: .standard, count: 12)
        XCTAssertEqual(twelve.count, 12)
        XCTAssertEqual(twelve[0].label, "Now")
        XCTAssertEqual(twelve[0].id, "2026-12-08T18:00")
        XCTAssertEqual(twelve[1].label, "19")
        XCTAssertEqual(twelve[0].rain, 74)
        XCTAssertNil(twelve[11].rain) // 0 %
        let few = ForecastLayout.hourly(f, place: .standard, count: 4)
        XCTAssertEqual(few.map(\.id), ["2026-12-08T18:00", "2026-12-08T20:00", "2026-12-08T22:00", "2026-12-09T00:00"])
        XCTAssertEqual(ForecastLayout.count(daily: false, width: 600, height: 150), 11)
        XCTAssertEqual(ForecastLayout.count(daily: true, width: 900, height: 150), 7)
        XCTAssertEqual(ForecastLayout.count(daily: false, width: 100, height: 300), 9) // stacked: 30 a row
        XCTAssertEqual(ForecastLayout.count(daily: false, width: 60, height: 50), 3)
    }

    func testDailyStopsAtTheFirstDayWithoutAForecast() throws {
        var f = try forecast()
        let days = ForecastLayout.daily(f, place: .standard, count: 7, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days[0].label, "Today")
        XCTAssertEqual(days[1].label, "Wed") // 2026-12-09
        XCTAssertEqual(days[0].high, 5)
        XCTAssertEqual(days[0].low, 2)
        f.daily?.high[3] = nil
        XCTAssertEqual(ForecastLayout.daily(f, place: .standard, count: 7).count, 3)
    }

    func testSunFromTheRecordedForecast() throws {
        let sun = try XCTUnwrap(SunDay(forecast: forecast()))
        let rise = ISO8601DateFormatter().date(from: "2026-12-08T07:03:00Z")!
        XCTAssertEqual(sun.rise, rise)
        XCTAssertEqual(sun.summary, "Day 6 h 18 min · UV 0")
        XCTAssertEqual(sun.status(at: rise.addingTimeInterval(-3600 - 5 * 60)), "rises in 1 h 5 min")
        XCTAssertEqual(sun.status(at: rise.addingTimeInterval(3600)), "5 h 18 min of light left")
        XCTAssertEqual(sun.status(at: sun.set.addingTimeInterval(60)), "after sunset")
        XCTAssertEqual(sun.fraction(at: rise), 0)
        XCTAssertEqual(sun.fraction(at: sun.set.addingTimeInterval(9999)), 1)
        XCTAssertTrue(sun.isNight(at: sun.set.addingTimeInterval(1)))
    }

    func testMoonPhase() {
        let newMoon = MoonPhase(at: Date(timeIntervalSince1970: 947_182_440))
        XCTAssertEqual(newMoon.name, "New moon")
        XCTAssertEqual(newMoon.percentLit, 0)
        let full = MoonPhase(at: Date(timeIntervalSince1970: 947_182_440 + 15 * 86_400))
        XCTAssertEqual(full.name, "Full moon")
        XCTAssertEqual(full.percentLit, 100)
        XCTAssertEqual(full.next, "New moon in 15 days")
        let waxing = MoonPhase(at: Date(timeIntervalSince1970: 947_182_440 + 4 * 86_400))
        XCTAssertEqual(waxing.name, "Waxing crescent")
        XCTAssertEqual(waxing.next, "Full moon in 11 days")
        // the lit limb is on the right while waxing, the left while waning
        XCTAssertGreaterThan(waxing.litOutline()[16].x, 0.9)
        XCTAssertLessThan(MoonPhase(at: Date(timeIntervalSince1970: 947_182_440 + 20 * 86_400)).litOutline()[16].x, 0.1)
    }

    func testRecordedAirQuality() throws {
        let air = try JSONDecoder().decode(AirQuality.self, from: Fixture.data("synthetic/web/recorded/open-meteo-air-quality.json"))
        XCTAssertEqual(air.index, 22)
        XCTAssertEqual(air.band?.name, "Fair")
        XCTAssertEqual(air.chips, ["PM2.5 2", "PM10 3", "O₃ 64", "NO₂ 3"])
        let none = try JSONDecoder().decode(AirQuality.self, from: Data(#"{"current":{"european_aqi":null}}"#.utf8))
        XCTAssertNil(none.band)
        XCTAssertNil(none.index)
    }

    func testDurations() {
        XCTAssertEqual(SkyFormat.duration(59 * 60), "59 min")
        XCTAssertEqual(SkyFormat.duration(26 * 3600), "1 d 2 h")
        let now = Date()
        XCTAssertEqual(SkyFormat.ago(now.addingTimeInterval(-30), now: now), "just now")
        XCTAssertEqual(SkyFormat.ago(now.addingTimeInterval(-3 * 3600), now: now), "3 h ago")
    }
}

// MARK: - Phone-fetched lists (recorded)

final class WebListTests: XCTestCase {
    func testHackerNewsTopStoriesInOrder() async throws {
        let recorded = RecordedWeb.all
        let stories = try await HackerNews.load(recorded)
        let ids = try JSONDecoder().decode([Int64].self, from: Fixture.data("synthetic/web/recorded/hackernews/topstories.json"))
        XCTAssertEqual(stories.map(\.id), ids)
        XCTAssertEqual(stories[0].title, "Security Update Regarding HashiCorp CI Systems")
        XCTAssertTrue(stories[0].meta.hasPrefix("▲ 574 · 211 comments · "))
        XCTAssertEqual(HackerNews.rows(height: 200), 5)
        XCTAssertEqual(HackerNews.rows(height: 10), 1)
    }

    func testExchangeRatesFromTheRecordedSeries() throws {
        let options = ExchangeOptions(options: .object(["base": .string("eur"), "symbols": .string("try\nUSD\n\n gbp ")]))
        XCTAssertEqual(options.symbols, ["TRY", "USD", "GBP"])
        let url = options.url(now: ISO8601DateFormatter().date(from: "2026-12-08T12:00:00Z")!).absoluteString
        XCTAssertEqual(url, "https://api.frankfurter.dev/v1/2026-11-07..?base=EUR&symbols=TRY,USD,GBP")
        let series = try JSONDecoder().decode(ExchangeSeries.self, from: Fixture.data("synthetic/web/recorded/frankfurter-eur.json"))
        XCTAssertEqual(series.lastDay, "2026-12-08")
        let rows = series.rows(options.symbols)
        XCTAssertEqual(rows.map(\.symbol), ["TRY", "USD", "GBP"])
        XCTAssertGreaterThan(rows[1].series.count, 15)
        XCTAssertNotNil(rows[1].change)
        let empty = try JSONDecoder().decode(ExchangeSeries.self, from: Data(#"{"message":"not found"}"#.utf8))
        XCTAssertNil(empty.lastDay)
        XCTAssertEqual(ExchangeOptions(options: .object([:])).symbols, ["TRY", "USD", "GBP"])
    }

    func testCryptoFromTheRecordedMarkets() throws {
        let options = CryptoOptions(options: .object(["coins": .array([.string("Bitcoin"), .string("ethereum"), .string("solana")])]))
        XCTAssertTrue(options.url.absoluteString.contains("vs_currency=usd&ids=bitcoin,ethereum,solana&sparkline=true"))
        let coins = try JSONDecoder().decode([CryptoPrice].self, from: Fixture.data("synthetic/web/recorded/coingecko-markets.json"))
        XCTAssertEqual(coins.map(\.symbol), ["BTC", "ETH", "SOL"])
        XCTAssertEqual(coins[0].price, 46453)
        XCTAssertGreaterThan(coins[0].week.count, 100)
        XCTAssertEqual(MarketFormat.number(46453, locale: Locale(identifier: "en_US")), "46,453")
        XCTAssertEqual(MarketFormat.number(12.5, locale: Locale(identifier: "en_US")), "12.50")
        XCTAssertEqual(MarketFormat.number(0.8341, locale: Locale(identifier: "en_US")), "0.8341")
        XCTAssertEqual(MarketFormat.change(-0.4), "▼ 0.40%")
    }

    func testImageOptions() {
        let image = WebImageOptions(options: .object(["url": .string("https://example.com/cam.jpg?size=l"), "minutes": .number(5),
                                                      "fit": .string("contain")]))
        XCTAssertTrue(image.isHTTPS)
        XCTAssertFalse(image.fill)
        XCTAssertEqual(image.address(now: Date(timeIntervalSince1970: 1))?.absoluteString, "https://example.com/cam.jpg?size=l&_t=1000")
        XCTAssertNil(WebImageOptions(options: .object(["url": .string("ftp://x")])).url)
        XCTAssertFalse(WebImageOptions(options: .object(["url": .string("http://x.test/a.png")])).isHTTPS)
        XCTAssertEqual(WebImageOptions(options: .object(["url": .string("https://x.test/a.png")])).address()?.absoluteString,
                       "https://x.test/a.png")
    }

    func testFetcherRefusesPlainHTTP() async {
        do {
            _ = try await PublicWebFetcher.shared.get(URL(string: "http://example.com")!, timeout: 1)
            XCTFail("http must not be fetched")
        } catch {
            XCTAssertEqual(error as? WebFetchError, .notHTTPS)
        }
    }
}

// MARK: - The shared, host-scoped feed

@MainActor
final class WebFeedTests: XCTestCase {
    func testFetchesWhileWatchedKeepsTheLastAnswerAndRetries() async throws {
        let recorded = RecordedWeb.all
        let sleeper = ManualSleeper()
        let clock = TestClock()
        let feed = WebFeed<AirQuality>(hostID: hostA, key: "air-test", maxAge: 1800, retry: 60, fetcher: recorded,
                                       sleep: sleeper.sleep, now: clock.closure) { fetcher in
            try await fetcher.json(WeatherPlace.standard.airQualityURL, as: AirQuality.self)
        }
        XCTAssertTrue(feed.isLoading)
        XCTAssertEqual(recorded.requests.count, 0) // nothing before a widget watches it
        let token = feed.watch()
        await waitUntil("first answer") { feed.value != nil }
        XCTAssertEqual(feed.value?.index, 22)
        await waitUntil("next fetch waits") { sleeper.pending == 1 }
        XCTAssertEqual(sleeper.asked.last, 1800)
        recorded.failing = true
        clock.advance(1800)
        sleeper.fire()
        await waitUntil("failed refresh") { feed.failed }
        XCTAssertEqual(feed.value?.index, 22) // the last answer stays
        await waitUntil("retry waits") { sleeper.pending == 1 }
        XCTAssertEqual(sleeper.asked.last, 60)
        feed.unwatch(token)
        sleeper.fire()
        let count = recorded.requests.count
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(recorded.requests.count, count) // stops when no widget watches
    }

    func testFeedsAreSharedPerHostNeverAcrossHosts() {
        let a1 = HackerNews.feed(host: hostA)
        let a2 = HackerNews.feed(host: hostA)
        let b = HackerNews.feed(host: hostB)
        XCTAssertTrue(a1 === a2)
        XCTAssertFalse(a1 === b)
        XCTAssertEqual(b.hostID, hostB)
        WebFeeds.forget(hostA)
        XCTAssertFalse(HackerNews.feed(host: hostA) === a1)
        XCTAssertTrue(HackerNews.feed(host: hostB) === b)
    }
}

// MARK: - Data the computer fetches (feeds, stocks, stock forum)

final class AgentWebDataTests: XCTestCase {
    func testFeedsFilteringErrorsAndOpening() throws {
        let snapshot = try JSONDecoder().decode(FeedsSnapshot.self, from: web("feeds.json"))
        XCTAssertEqual(snapshot.items.count, 5)
        XCTAssertTrue(snapshot.canOpen)
        let all = FeedsOptions(options: .object([:]))
        XCTAssertEqual(all.shownTitle, "News")
        XCTAssertEqual(all.lines, 1)
        XCTAssertFalse(all.canOpen(snapshot)) // the widget's own option is off by default
        let swift = FeedsOptions(options: .object(["feed": .string("swift blog"), "title": .string(""), "lines": .string("3"),
                                                   "open": .bool(true)]))
        XCTAssertNil(swift.shownTitle)
        XCTAssertEqual(swift.lines, 3)
        XCTAssertEqual(swift.items(snapshot).map(\.id), ["a1f0", "d4c3"])
        XCTAssertTrue(swift.canOpen(snapshot))
        XCTAssertEqual(swift.errors(snapshot), [])
        XCTAssertEqual(all.errors(snapshot), ["Broken Feed: The feed answered HTTP 404."])
        let science = FeedsOptions(options: .object(["category": .string("SCIENCE")]))
        XCTAssertEqual(science.items(snapshot).map(\.id), ["b2e1", "e5b4"])
        let none = FeedsOptions(options: .object(["feed": .string("Nope")]))
        XCTAssertEqual(none.emptyText(snapshot), "No headlines from “Nope”")
        let broken = FeedsOptions(options: .object(["feed": .string("Broken Feed")]))
        XCTAssertEqual(broken.emptyText(snapshot), "Broken Feed: The feed answered HTTP 404.")
        let now = Date(timeIntervalSince1970: 1_796_712_152.26)
        XCTAssertEqual(all.meta(snapshot.items[0], now: now), "Swift Blog · 25 min ago")
        XCTAssertEqual(all.meta(snapshot.items[4], now: now), "Science Daily") // no date
        XCTAssertEqual(FeedsOptions(options: .object(["showSource": .bool(false)])).meta(snapshot.items[1], now: now), "2 h ago")
        XCTAssertEqual(FeedsOptions.openPath(id: "a/b&c"), "/api/feeds/open?id=a%2Fb%26c")
        var read: [String] = []
        for i in 0..<510 { read = FeedsReadList.adding("id\(i)", to: read) }
        read = FeedsReadList.adding("id20", to: read)
        XCTAssertEqual(read.count, 500)
        XCTAssertEqual(read.last, "id20")
    }

    func testStocksQuotesMinutesAndChartGrid() throws {
        let stocks = try JSONDecoder().decode(StocksSnapshot.self, from: web("stocks.json"))
        XCTAssertEqual(stocks.quotes.count, 4)
        XCTAssertNil(stocks.error)
        XCTAssertEqual(stocks.quotes[0].displayName(chinese: false), "SSE Composite")
        XCTAssertEqual(stocks.quotes[0].displayName(chinese: true), "上证指数")
        XCTAssertEqual(stocks.quotes[0].percentText, "+0.63%")
        XCTAssertEqual(stocks.quotes[1].changeText, "-47.25")
        XCTAssertEqual(StocksOptions.direction(stocks.quotes[2].changePercent), 0)
        let chart = StocksOptions(options: .object(["mode": .string("chart"), "chartGrid": .string(" 2 × 3 ")]))
        XCTAssertTrue(chart.chart)
        XCTAssertEqual(chart.count, 6)
        XCTAssertEqual(StocksOptions(options: .object(["chartGrid": .string("9*0")])).columns, 1)
        XCTAssertEqual(StocksOptions(options: .object(["chartCount": .number(3)])).count, 3)
        XCTAssertFalse(StocksOptions(options: .object([:])).greenUp)
        let minutes = try JSONDecoder().decode(StockMinutes.self, from: web("stocks-minutes.json"))
        XCTAssertEqual(minutes.points.first?.time, "0930")
        let x = StocksOptions.xPositions(minutes.points, code: "sh000001")
        XCTAssertEqual(x[0], 15.0 / 375, accuracy: 1e-9) // 09:30 on the 09:15–15:30 day
        XCTAssertEqual(x.last!, 345.0 / 375, accuracy: 1e-9) // 15:00
        XCTAssertEqual(StocksOptions.xPositions(minutes.points, code: "usAAPL").last, 1)
        XCTAssertEqual(StockMinutes.path(code: "sh000001"), "/api/stocks/minutes?code=sh000001")
    }

    /// Answers recorded from the stock 0.10.19 Linux agent (two feeds, one broken; a watchlist; a Guba widget).
    func testStockAgentAnswersDecode() throws {
        let feeds = try JSONDecoder().decode(FeedsSnapshot.self, from: Fixture.data("stock-0.10.19/web/feeds.json"))
        XCTAssertEqual(feeds.items.count, 8)
        XCTAssertTrue(feeds.canOpen)
        XCTAssertEqual(feeds.errors, ["Broken: HTTP 404"])
        XCTAssertTrue(feeds.items.allSatisfy { $0.source == "Hacker News" && $0.category == "Tech" && $0.openable && $0.published > 0 })
        XCTAssertEqual(FeedsOptions(options: .object(["feed": .string("broken")])).emptyText(feeds), "Broken: HTTP 404")
        let stocks = try JSONDecoder().decode(StocksSnapshot.self, from: Fixture.data("stock-0.10.19/web/stocks.json"))
        XCTAssertEqual(stocks.quotes.map(\.code), ["sh000001", "hk00700", "usaapl"])
        XCTAssertNil(stocks.quotes[0].englishName)
        XCTAssertEqual(stocks.quotes[0].displayName(chinese: false), "上证指数") // no English name: the Chinese one
        XCTAssertNil(stocks.error)
        let minutes = try JSONDecoder().decode(StockMinutes.self, from: Fixture.data("stock-0.10.19/web/stocks-minutes-sh000001.json"))
        XCTAssertEqual(minutes.points.count, 242)
        XCTAssertEqual(minutes.prevClose, 3600.62)
        XCTAssertEqual(minutes.points.first?.time, "0930")
        let guba = try JSONDecoder().decode(GubaSnapshot.self, from: Fixture.data("stock-0.10.19/web/guba-600519.json"))
        XCTAssertEqual(guba.posts.count, 3)
        XCTAssertEqual(guba.posts[0].shortTime, "12-08 14:19")
        XCTAssertEqual(ServiceAnswer.reason(try Fixture.data("stock-0.10.19/web/feeds-open-400.json")),
                       "That headline is no longer in the list")
    }

    func testGuba() throws {
        let guba = try JSONDecoder().decode(GubaSnapshot.self, from: web("guba.json"))
        XCTAssertEqual(guba.posts.count, 3)
        XCTAssertEqual(guba.posts[0].shortTime, "12-08 22:35")
        XCTAssertEqual(guba.posts[0].reads, 1532)
        XCTAssertEqual(GubaOptions(options: .object([:])).path, "/api/guba?code=002317&count=10")
        XCTAssertNil(GubaOptions(options: .object(["code": .string("00231")])).path)
        XCTAssertNil(GubaOptions(options: .object(["code": .string("../x?y")])).code)
        XCTAssertEqual(GubaOptions(options: .object(["code": .string("600519"), "count": .number(99)])).count, 15)
    }
}

// MARK: - Custom HTML

@MainActor
final class CustomHTMLTests: XCTestCase {
    private func config(_ ids: [String]) -> JSONValue {
        .object(["shortcuts": .array(ids.map { .object(["id": .string($0), "label": .string($0)]) })])
    }

    func testOptions() {
        XCTAssertEqual(CustomHTMLOptions(options: .object(["url": .string(" https://example.com/x "), "html": .string("<b>")])).content,
                       .page(URL(string: "https://example.com/x")!))
        XCTAssertEqual(CustomHTMLOptions(options: .object(["url": .string("javascript:alert(1)"), "html": .string("<b>")])).content,
                       .html("<b>"))
        XCTAssertEqual(CustomHTMLOptions(options: .object(["url": .string("file:///etc/passwd")])).content, .html(""))
        XCTAssertTrue(CustomHTMLOptions(options: .object(["transparent": .bool(true)])).transparent)
    }

    func testWrapperKeepsTheUserHTMLInsideTheSandboxedFrame() {
        let page = CustomHTMLDocument.wrapper(html: #"<div id="v">"x"</div><script>parent.document.body.remove()</script></iframe><p>"#,
                                              nonce: "N0NCE")
        XCTAssertTrue(page.contains("nonce:&#39;N0NCE&#39;") || page.contains("nonce:'N0NCE'"))
        XCTAssertFalse(page.contains("__PB_NONCE__"))
        XCTAssertTrue(CustomHTMLDocument.relayScript(nonce: "N0NCE").contains("m.nonce!=='N0NCE'"))
        XCTAssertTrue(CustomHTMLDocument.relayScript(nonce: "N0NCE").contains("r.phonebox==='ready')return")) // only the relay says ready
        XCTAssertNotEqual(CustomHTMLDocument.makeNonce(), CustomHTMLDocument.makeNonce())
        XCTAssertTrue(page.contains(#"sandbox="allow-scripts""#))
        XCTAssertFalse(page.contains("allow-same-origin"))
        XCTAssertFalse(page.contains("allow-top-navigation"))
        XCTAssertFalse(page.contains("allow-popups"))
        // the user's quotes and tags cannot end the attribute or the frame
        XCTAssertTrue(page.contains("&lt;div id=&quot;v&quot;&gt;&quot;x&quot;&lt;/div&gt;"))
        XCTAssertEqual(page.components(separatedBy: "</iframe>").count, 2)
        XCTAssertFalse(page.contains("<script>")) // no script in the wrapper itself; the relay is an isolated-world script
    }

    func testMessages() {
        XCTAssertEqual(HTMLBridgeMessage(json: #"{"phonebox":"run","id":"mute"}"#), .run(id: "mute"))
        XCTAssertEqual(HTMLBridgeMessage(json: #"{"phonebox":"run","id":"vol","value":0.5,"asked":12.5}"#),
                       .runValue(id: "vol", value: 0.5, asked: 12.5))
        XCTAssertEqual(HTMLBridgeMessage(json: #"{"phonebox":"goto","page":2}"#), .goto(page: "2"))
        XCTAssertEqual(HTMLBridgeMessage(json: #"{"phonebox":"goto","page":"music"}"#), .goto(page: "music"))
        XCTAssertEqual(HTMLBridgeMessage(json: #"{"phonebox":"touch"}"#), .touch)
        XCTAssertEqual(HTMLBridgeMessage(json: #"{"phonebox":"ready"}"#), .ready)
        XCTAssertNil(HTMLBridgeMessage(json: #"{"phonebox":"run","id":""}"#))
        XCTAssertNil(HTMLBridgeMessage(json: #"{"phonebox":"run","id":"vol","value":"loud"}"#))
        XCTAssertNil(HTMLBridgeMessage(json: #"{"phonebox":"fetch","url":"/api/state"}"#))
        XCTAssertNil(HTMLBridgeMessage(json: "not json"))
        XCTAssertNil(HTMLBridgeMessage(json: #"{"phonebox":"goto","page":"\#(String(repeating: "p", count: 300))"}"#))
    }

    func testRunReachesOnlyAllowedShortcutsOnce() async {
        let host = FakeDeckHost(id: hostA)
        let bridge = HTMLBridge(host: host, allowList: { HTMLBridge.allowList(config: self.config(["mute", "lights"])) },
                                goto: { _ in }, touch: {})
        XCTAssertEqual(bridge.handle(.run(id: "mute")), .ran("mute"))
        await waitUntil("run sent") { host.posts.count == 1 }
        XCTAssertEqual(host.posts, ["/api/run/mute"])
        // not on the allow-list: nothing is sent
        XCTAssertEqual(bridge.handle(.run(id: "shutdown")), .refused("shutdown"))
        XCTAssertEqual(bridge.handle(.runValue(id: "shutdown", value: 1, asked: nil)), .refused("shutdown"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(host.posts, ["/api/run/mute"])
    }

    func testARunThatGetsNoAnswerIsNotSentAgain() async {
        let host = FakeDeckHost(id: hostA)
        host.answer = { _ in throw HostCommandError.noAnswer }
        var problems: [String] = []
        let bridge = HTMLBridge(host: host, allowList: { ["mute"] }, goto: { _ in }, touch: {})
        bridge.onProblem = { problems.append($0) }
        bridge.handle(.run(id: "mute"))
        await waitUntil("problem shown") { problems.count == 1 }
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(host.posts, ["/api/run/mute"])
    }

    func testTheBridgeCannotReachAnotherHost() async {
        let a = FakeDeckHost(id: hostA)
        let b = FakeDeckHost(id: hostB)
        // host B has a "unlock" shortcut; the widget is on host A's page, whose configuration does not
        let configs: [HostID: JSONValue] = [hostA: config(["mute"]), hostB: config(["unlock"])]
        let bridgeA = HTMLBridge(host: a, allowList: { HTMLBridge.allowList(config: configs[hostA]) }, goto: { _ in }, touch: {})
        let bridgeB = HTMLBridge(host: b, allowList: { HTMLBridge.allowList(config: configs[hostB]) }, goto: { _ in }, touch: {})
        XCTAssertEqual(bridgeA.hostID, hostA)
        XCTAssertEqual(bridgeA.handle(.run(id: "unlock")), .refused("unlock"))
        // a message cannot name a host: extra fields are not read
        XCTAssertEqual(HTMLBridgeMessage(json: #"{"phonebox":"run","id":"mute","host":"\#(hostB.rawValue)"}"#), .run(id: "mute"))
        bridgeA.handle(.run(id: "mute"))
        await waitUntil("A ran") { a.posts.count == 1 }
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(a.posts, ["/api/run/mute"])
        XCTAssertEqual(b.posts, [])
        bridgeB.handle(.run(id: "unlock"))
        await waitUntil("B ran") { b.posts.count == 1 }
        XCTAssertEqual(a.posts, ["/api/run/mute"])
    }

    func testValuesArePacedNewestWinsAndATooFastValueIsNotRetried() async {
        let host = FakeDeckHost(id: hostA)
        host.answer = { path in
            if path.contains("value=0.3") { throw HostCommandError.refused(status: 429) }
            return Data()
        }
        let sleeper = ManualSleeper()
        let clock = TestClock()
        var problems: [String] = []
        let bridge = HTMLBridge(host: host, allowList: { ["vol"] }, goto: { _ in }, touch: {}, gap: 0.3,
                                clock: { clock.now.timeIntervalSince1970 }, sleep: sleeper.sleep)
        bridge.onProblem = { problems.append($0) }
        XCTAssertEqual(bridge.handle(.runValue(id: "vol", value: 0.1, asked: 1)), .valueQueued("vol"))
        await waitUntil("first value") { host.posts.count == 1 }
        bridge.handle(.runValue(id: "vol", value: 0.2, asked: 2))
        bridge.handle(.runValue(id: "vol", value: 0.3, asked: 3))
        // an older value than one already taken (another frame) is dropped
        XCTAssertEqual(bridge.handle(.runValue(id: "vol", value: 0.9, asked: 2.5)), .dropped("vol"))
        await waitUntil("paced") { sleeper.pending == 1 }
        clock.advance(0.3)
        sleeper.fire()
        await waitUntil("newest sent") { host.posts.count == 2 }
        XCTAssertEqual(host.posts, ["/api/run/vol?value=0.1", "/api/run/vol?value=0.3"])
        await waitUntil("refusal shown") { problems.count == 1 }
        clock.advance(2)
        try? await Task.sleep(nanoseconds: 50_000_000)
        sleeper.fire()
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(host.posts.count, 2) // a 429 is not tried again from Custom HTML
    }

    func testGotoAndTouchStayOnThePanel() {
        var pages: [String] = []
        var touches = 0
        let bridge = HTMLBridge(host: FakeDeckHost(id: hostA), allowList: { [] }, goto: { pages.append($0) }, touch: { touches += 1 })
        XCTAssertEqual(bridge.handle(.goto(page: "music")), .wentTo("music"))
        XCTAssertEqual(bridge.handle(.touch), .touched)
        XCTAssertEqual(pages, ["music"])
        XCTAssertEqual(touches, 1)
    }

    func testNavigationPolicy() {
        let about = URL(string: "about:blank")
        XCTAssertTrue(HTMLNavigationPolicy.allows(about, mode: .html, mainFrame: true, initial: true))
        XCTAssertFalse(HTMLNavigationPolicy.allows(URL(string: "https://evil.test"), mode: .html, mainFrame: true, initial: false))
        XCTAssertFalse(HTMLNavigationPolicy.allows(about, mode: .html, mainFrame: true, initial: false))
        XCTAssertTrue(HTMLNavigationPolicy.allows(URL(string: "about:srcdoc"), mode: .html, mainFrame: false, initial: false))
        XCTAssertTrue(HTMLNavigationPolicy.allows(URL(string: "https://cdn.test/x"), mode: .html, mainFrame: false, initial: false))
        for blocked in ["file:///var/mobile/x", "nativedeskpanel://pair", "phonebox://pair?x", "tel:123", "javascript:alert(1)"] {
            XCTAssertFalse(HTMLNavigationPolicy.allows(URL(string: blocked), mode: .html, mainFrame: false, initial: false), blocked)
            XCTAssertFalse(HTMLNavigationPolicy.allows(URL(string: blocked), mode: .page, mainFrame: true, initial: false), blocked)
        }
        // a page by address: its moves stay in its frame, never the top document (no hand-off to another app)
        XCTAssertFalse(HTMLNavigationPolicy.allows(URL(string: "https://example.com/next"), mode: .page, mainFrame: true, initial: false))
        XCTAssertTrue(HTMLNavigationPolicy.allows(URL(string: "https://example.com/next"), mode: .page, mainFrame: false, initial: false,
                                                  targetDocument: URL(string: "https://example.com/")))
        // the bridged frame cannot leave its own document (the relay would still take a new page's messages)
        let srcdoc = URL(string: "about:srcdoc")
        XCTAssertFalse(HTMLNavigationPolicy.allows(URL(string: "https://evil.test/"), mode: .html, mainFrame: false, initial: false,
                                                   targetDocument: srcdoc))
        XCTAssertFalse(HTMLNavigationPolicy.allows(URL(string: "https://evil.test/"), mode: .html, mainFrame: false, initial: false,
                                                   targetDocument: URL(string: "about:srcdoc#moved")))
        XCTAssertTrue(HTMLNavigationPolicy.allows(srcdoc, mode: .html, mainFrame: false, initial: false, targetDocument: URL(string: "about:blank")))
        // a frame the page itself embeds may load web content
        XCTAssertTrue(HTMLNavigationPolicy.allows(URL(string: "https://www.youtube.com/embed/x"), mode: .html, mainFrame: false,
                                                  initial: false, targetDocument: URL(string: "about:blank")))
        let page = CustomHTMLDocument.pageWrapper(url: URL(string: "https://example.com/a?b=1&c=\"x\"")!)
        XCTAssertTrue(page.contains(#"sandbox="allow-scripts allow-same-origin allow-forms""#))
        XCTAssertFalse(page.contains("allow-top-navigation"))
        XCTAssertTrue(page.contains("src=\"https://example.com/a?b=1&amp;c=%22x%22\""))
    }

    func testAQueuedValueIsDroppedWhenItsShortcutLeavesTheAllowList() async {
        let host = FakeDeckHost(id: hostA)
        let sleeper = ManualSleeper()
        let clock = TestClock()
        var allowed: Set<String> = ["vol"]
        let bridge = HTMLBridge(host: host, allowList: { allowed }, goto: { _ in }, touch: {}, gap: 0.3,
                                clock: { clock.now.timeIntervalSince1970 }, sleep: sleeper.sleep)
        bridge.handle(.runValue(id: "vol", value: 0.1, asked: 1))
        await waitUntil("first value") { host.posts.count == 1 }
        bridge.handle(.runValue(id: "vol", value: 0.2, asked: 2))
        await waitUntil("paced") { sleeper.pending == 1 }
        allowed = [] // the computer's settings changed meanwhile
        clock.advance(1)
        sleeper.fire()
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(host.posts, ["/api/run/vol?value=0.1"])
    }

    func testValueRunsAreSharedByTheWidgetsOfOneHost() async {
        let host = FakeDeckHost(id: hostA)
        let first = HTMLBridge(host: host, allowList: { ["vol"] }, goto: { _ in }, touch: {})
        let second = HTMLBridge(host: host, allowList: { ["vol"] }, goto: { _ in }, touch: {})
        XCTAssertEqual(first.handle(.runValue(id: "vol", value: 0.5, asked: 10)), .valueQueued("vol"))
        // another widget's older value for the same key is dropped
        XCTAssertEqual(second.handle(.runValue(id: "vol", value: 0.1, asked: 9)), .dropped("vol"))
        await waitUntil("sent") { host.posts.count == 1 }
        XCTAssertEqual(host.posts, ["/api/run/vol?value=0.5"])
        // another host's widgets have their own
        let other = HTMLBridge(host: FakeDeckHost(id: hostB), allowList: { ["vol"] }, goto: { _ in }, touch: {})
        XCTAssertEqual(other.handle(.runValue(id: "vol", value: 0.1, asked: 9)), .valueQueued("vol"))
    }

    func testDataIsTheHostsOwnAsJSON() throws {
        let state = try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/state-200.json"))
        let text = try XCTUnwrap(state.json?.jsonText)
        let parsed = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        XCTAssertNotNil((parsed["pc"] as? [String: Any])?["cpu"])
        XCTAssertEqual(JSONValue.object(["a": .string("x\"\n\u{2028}"), "n": .number(2), "f": .number(0.5), "z": .null]).jsonText,
                       #"{"a":"x\"\n\u2028","f":0.5,"n":2,"z":null}"#)
        let report = try WeatherReport(data: Fixture.data("synthetic/web/recorded/open-meteo-forecast.json"))
        XCTAssertTrue(report.json.contains(#""timezone":"Europe/Tallinn""#))
        XCTAssertEqual(CustomHTMLDocument.kinds, ["state", "push", "weather", "work", "quotas"])
    }

    #if canImport(JavaScriptCore)
    /// Runs the page's prelude in JavaScriptCore with a stand-in wrapper: data posted to the frame reaches
    /// `phonebox.on`, and `run`, `goto` and value pacing post what the relay passes on.
    func testPreludeDeliversDataAndPostsRequests() throws {
        let source = CustomHTMLDocument.prelude
        let start = try XCTUnwrap(source.range(of: "<script>")), end = try XCTUnwrap(source.range(of: "</script>"))
        let script = String(source[start.upperBound..<end.lowerBound])
        let js = try XCTUnwrap(JSContext())
        js.exceptionHandler = { _, error in XCTFail("JS error: \(error?.toString() ?? "?")") }
        js.evaluateScript("""
        var window = this, listeners = {}, posted = [], timers = [], clock = 0, seen = [], hello = [];
        var addEventListener = function(type, f) { (listeners[type] = listeners[type] || []).push(f); };
        var port1 = { postMessage: function(m) { posted.push(JSON.stringify(m)); }, onmessage: null }, port2 = { side: 2 };
        var MessageChannel = function() { this.port1 = port1; this.port2 = port2; };
        var parent = { postMessage: function(m, origin, transfer) { hello.push({ m: m, transfer: transfer }); } };
        var performance = { now: function() { return clock; }, timeOrigin: 1000 };
        var setTimeout = function(f, ms) { timers.push(f); return timers.length; };
        var clearTimeout = function() {};
        var console = { error: function() {} };
        """)
        js.evaluateScript(script.replacingOccurrences(of: "__PB_NONCE__", with: "N0NCE"))
        js.evaluateScript("""
        phonebox.run('early');   // before the relay takes the port: waits in the channel
        phonebox.on('state', function(s) { seen.push(s.pc.cpu); });
        // data posted to the window (not on the channel) is not taken
        (listeners.message || []).forEach(function(f) { f({ data: { phonebox: 'data', kind: 'state', value: { pc: { cpu: 1 } } } }); });
        port1.onmessage({ data: { phonebox: 'data', kind: 'state', value: { pc: { cpu: 42 } } } });
        port1.onmessage({ data: { phonebox: 'data', kind: 'state', value: { pc: { cpu: 43 } } } });
        phonebox.on('state', function(s) { seen.push('late:' + s.pc.cpu); });
        phonebox.run('mute');
        phonebox.goto(3);
        phonebox.run('vol', 0.2);
        phonebox.run('vol', 0.4);
        phonebox.run('vol', 'x');
        """)
        // the page opened the channel itself and handed the wrapper one end with its nonce
        XCTAssertEqual(js.evaluateScript("JSON.stringify(hello.map(function(h) { return [h.m.phonebox, h.m.nonce, h.transfer[0].side]; }))")?.toString(),
                       #"[["hello","N0NCE",2]]"#)
        XCTAssertEqual(js.evaluateScript("JSON.stringify(seen)")?.toString(), #"[42,43,"late:43"]"#)
        XCTAssertEqual(js.evaluateScript("phonebox.data.state.pc.cpu")?.toInt32(), 43)
        let posted = js.evaluateScript("JSON.stringify(posted)")?.toString() ?? ""
        let messages = try JSONDecoder().decode([String].self, from: Data(posted.utf8)).compactMap(HTMLBridgeMessage.init(json:))
        XCTAssertEqual(messages.count, 4)
        XCTAssertEqual(messages[0], .run(id: "early"))
        XCTAssertEqual(messages[1], .run(id: "mute"))
        XCTAssertEqual(messages[2], .goto(page: "3"))
        guard case let .runValue(id, value, asked) = messages[3] else { return XCTFail("value run") }
        XCTAssertEqual(id, "vol")
        XCTAssertEqual(value, 0.2)
        XCTAssertEqual(asked, 1000)
        // the second value waits for the gap, and only the newest goes
        XCTAssertEqual(js.evaluateScript("timers.length")?.toInt32(), 1)
        js.evaluateScript("clock = 300; timers[0]();")
        let after = try JSONDecoder().decode([String].self, from: Data((js.evaluateScript("JSON.stringify(posted)")?.toString() ?? "").utf8))
        XCTAssertEqual(HTMLBridgeMessage(json: after.last!).map { m -> Double? in
            if case let .runValue(_, v, _) = m { return v } else { return nil }
        } ?? nil, 0.4)
    }
    #endif
}
