import DeskPanelKit
import SwiftUI
import UIKit

// Web & data widgets the phone fetches itself (S11): Hacker News, exchange rates, crypto prices and a picture.

/// Hacker News (`hackernews`): the top stories, as many as fit, every 15 minutes.
struct HackerNewsWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let feed = HackerNews.feed(host: context.connection.id)
        // Two rows of cells hold more stories without their score and site.
        let short = space.size.height < 130
        TimelineView(.everyMinute) { timeline in
            VStack(alignment: .leading, spacing: space.isCompact ? 6 : 10) {
                WidgetHeader(title: "Hacker News", symbol: "y.square.fill", tint: .orange,
                             note: feed.fetchedAt.map { SkyFormat.ago($0, now: timeline.date) } ?? "")
                if let stories = feed.value, !stories.isEmpty {
                    WidgetRows(data: IndexedRow.rows(stories), spacing: short ? 3 : 10) { row in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(verbatim: "\(row.id + 1)").font(.caption.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(.secondary).frame(minWidth: 16, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(row.value.title).font(space.isCompact ? .footnote : .subheadline).fontWeight(.medium)
                                if !short { Text(row.value.meta).font(.caption).foregroundStyle(.secondary) }
                            }
                            .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } else {
                    WidgetMessage(text: feed.isLoading ? L("Loading…") : L("Offline"), symbol: "wifi.slash", isLoading: feed.isLoading)
                }
            }
            .widgetInsets()
        }
        .watching([feed])
        .accessibilityIdentifier("web-hackernews")
    }
}

/// The mark on a list whose last update failed: it still shows what it had.
struct StaleMark: View {
    let isStale: Bool

    var body: some View {
        if isStale {
            Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                .accessibilityLabel("Some data may be stale")
        }
    }
}

/// Exchange rates (`exchange`): ECB reference rates against a base currency, the daily change and 30 days' trend.
struct ExchangeWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let options = ExchangeOptions(options: context.options)
        let feed = ExchangeSeries.feed(host: context.connection.id, options: options)
        VStack(alignment: .leading, spacing: space.isCompact ? 6 : 10) {
            WidgetHeader(title: "1 \(options.base)", symbol: "arrow.left.arrow.right", tint: .green,
                         note: space.size.width >= 170 ? feed.value?.lastDay.map { "ECB · \($0)" } ?? "" : "") {
                StaleMark(isStale: feed.failed && feed.value != nil)
            }
            if let series = feed.value, series.lastDay != nil {
                PriceRows(data: series.rows(options.symbols)) { row in
                    PriceRow(name: row.symbol, price: MarketFormat.number(row.last), percent: row.change, change: MarketFormat.change(row.change ?? 0),
                             trend: PriceTrend(row.change ?? 0), series: row.series, seriesTrend: row.rising ? .good : .bad)
                }
            } else {
                WidgetMessage(text: feed.isLoading ? L("Loading…") : L("Rates unavailable"), symbol: "arrow.left.arrow.right", isLoading: feed.isLoading)
            }
        }
        .widgetInsets()
        .watching([feed])
        .accessibilityIdentifier("web-exchange")
    }
}

/// Crypto prices (`crypto`): CoinGecko prices with the 24-hour change and a 7-day trend.
struct CryptoWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let options = CryptoOptions(options: context.options)
        let feed = CryptoPrice.feed(host: context.connection.id, options: options)
        VStack(alignment: .leading, spacing: space.isCompact ? 6 : 10) {
            WidgetHeader(title: L("Crypto"), symbol: "bitcoinsign.circle.fill", tint: .orange,
                         note: space.size.width >= 170 ? L("\(options.currency.uppercased()) · 24 h · 7 d") : "") {
                StaleMark(isStale: feed.failed && feed.value != nil)
            }
            if let coins = feed.value, !coins.isEmpty {
                PriceRows(data: coins) { coin in
                    PriceRow(name: coin.symbol, price: MarketFormat.number(coin.price), percent: coin.change24h, change: MarketFormat.change(coin.change24h),
                             trend: PriceTrend(coin.change24h), series: coin.week, seriesTrend: PriceTrend(coin.change24h))
                }
            } else {
                WidgetMessage(text: feed.isLoading ? L("Loading…") : L("Prices unavailable"), symbol: "bitcoinsign.circle", isLoading: feed.isLoading)
            }
        }
        .widgetInsets()
        .watching([feed])
        .accessibilityIdentifier("web-crypto")
    }
}

/// Image (`image`): a picture by address, reloaded every so many minutes (a webcam). Only `https` addresses load.
struct WebImageWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let options = WebImageOptions(options: context.options)
        Group {
            if options.url == nil {
                WidgetMessage(text: L("Set an image address (https://…) in the widget's settings"), symbol: "photo").widgetInsets()
            } else if !options.isHTTPS {
                WidgetMessage(text: L("Only https:// pictures load on iPhone and iPad"), symbol: "lock.slash").widgetInsets()
            } else {
                loaded(options)
            }
        }
        .accessibilityIdentifier("web-image")
    }

    private func loaded(_ options: WebImageOptions) -> some View {
        let feed = WebImageOptions.feed(host: context.connection.id, options: options)
        let image = feed.value.flatMap(UIImage.init(data:))
        return Group {
            if let image {
                Color.clear.overlay {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: options.fill ? .fill : .fit)
                }
                .clipped()
            } else {
                WidgetMessage(text: feed.isLoading ? L("Loading…") : L("The picture did not load"), symbol: "photo", isLoading: feed.isLoading)
                    .widgetInsets()
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let caption = options.caption, space.size.width >= 100 {
                Text(caption).font(.footnote.weight(.semibold)).lineLimit(1)
                    .foregroundStyle(image == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white))
                    .padding(EdgeInsets(top: 20, leading: 14, bottom: 10, trailing: 14))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Keeps the text readable on a bright picture.
                    .background { if image != nil { LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom) } }
            }
        }
        .watching([feed])
    }
}
