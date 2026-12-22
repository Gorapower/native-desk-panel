import DeskPanelKit
import SwiftUI
import UIKit

// Web & data widgets the phone fetches itself (S11): Hacker News, exchange rates, crypto prices and a picture.

/// Hacker News (`hackernews`): the top stories, as many as fit, every 15 minutes.
struct HackerNewsWidget: View {
    let context: WidgetContext
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 33

    var body: some View {
        let feed = HackerNews.feed(host: context.connection.id)
        TimelineView(.everyMinute) { timeline in
            VStack(alignment: .leading, spacing: 4) {
                WebTitle(text: "Hacker News", trailing: feed.fetchedAt.map { SkyFormat.ago($0, now: timeline.date) })
                GeometryReader { geometry in
                    if let stories = feed.value, !stories.isEmpty {
                        // `rows(height:)` counts rows of 33 points under a 30-point title.
                        let fit = HackerNews.rows(height: geometry.size.height * 33 / rowHeight + 30)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(stories.prefix(fit).enumerated()),
                                    id: \.element.id) { index, story in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(verbatim: "\(index + 1)").font(.caption.weight(.bold).monospacedDigit())
                                        .foregroundStyle(Color(red: 1, green: 0.4, blue: 0)).frame(minWidth: 18, alignment: .trailing)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(story.title).font(.subheadline).lineLimit(1)
                                        Text(story.meta).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                .frame(height: rowHeight, alignment: .leading)
                            }
                        }
                    } else {
                        WebEmpty(text: feed.isLoading ? L("Loading…") : L("Offline"))
                    }
                }
            }
            .padding(10)
        }
        .watching([feed])
        .accessibilityIdentifier("web-hackernews")
    }
}

/// One row of rates or prices: code, price, change and a trend line.
private struct PriceRow: View {
    let symbol: String
    let price: String
    let change: Double?
    let series: [Double]
    let rising: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(symbol).font(.subheadline.weight(.bold)).lineLimit(1).frame(minWidth: 38, alignment: .leading)
            Text(price).font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            if let change { ChangeLabel(percent: change) } else { Text("—").font(.caption).foregroundStyle(.secondary) }
            Sparkline(values: series)
                .stroke(rising ? WebColors.up : WebColors.down, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                .frame(width: 56, height: 20)
        }
    }
}

/// Exchange rates (`exchange`): ECB reference rates against a base currency, the daily change and 30 days' trend.
struct ExchangeWidget: View {
    let context: WidgetContext

    var body: some View {
        let options = ExchangeOptions(options: context.options)
        let feed = ExchangeSeries.feed(host: context.connection.id, options: options)
        VStack(alignment: .leading, spacing: 6) {
            WebTitle(text: "1 \(options.base)", trailing: feed.value?.lastDay.map { "ECB · \($0)" },
                     trailingSymbol: feed.failed && feed.value != nil ? "exclamationmark.triangle.fill" : nil)
            if let series = feed.value, series.lastDay != nil {
                VStack(spacing: 0) {
                    ForEach(series.rows(options.symbols)) { row in
                        PriceRow(symbol: row.symbol, price: MarketFormat.number(row.last), change: row.change,
                                 series: row.series, rising: row.rising)
                            .frame(maxHeight: .infinity)
                    }
                }
            } else {
                WebEmpty(text: feed.isLoading ? L("Loading…") : L("Rates unavailable"))
            }
        }
        .padding(10)
        .watching([feed])
        .accessibilityIdentifier("web-exchange")
    }
}

/// Crypto prices (`crypto`): CoinGecko prices with the 24-hour change and a 7-day trend.
struct CryptoWidget: View {
    let context: WidgetContext

    var body: some View {
        let options = CryptoOptions(options: context.options)
        let feed = CryptoPrice.feed(host: context.connection.id, options: options)
        VStack(alignment: .leading, spacing: 6) {
            WebTitle(text: L("Crypto"), trailing: L("\(options.currency.uppercased()) · 24 h · 7 d"),
                     trailingSymbol: feed.failed && feed.value != nil ? "exclamationmark.triangle.fill" : nil)
            if let coins = feed.value, !coins.isEmpty {
                VStack(spacing: 0) {
                    ForEach(coins) { coin in
                        PriceRow(symbol: coin.symbol, price: MarketFormat.number(coin.price), change: coin.change24h,
                                 series: coin.week, rising: coin.change24h >= 0)
                            .frame(maxHeight: .infinity)
                    }
                }
            } else {
                WebEmpty(text: feed.isLoading ? L("Loading…") : L("Prices unavailable"))
            }
        }
        .padding(10)
        .watching([feed])
        .accessibilityIdentifier("web-crypto")
    }
}

/// Image (`image`): a picture by address, reloaded every so many minutes (a webcam). Only `https` addresses load.
struct WebImageWidget: View {
    let context: WidgetContext

    var body: some View {
        let options = WebImageOptions(options: context.options)
        Group {
            if options.url == nil {
                WebEmpty(text: L("Set an image address (https://…) in the widget's settings")).padding(10)
            } else if !options.isHTTPS {
                WebEmpty(text: L("Only https:// pictures load on iPhone and iPad")).padding(10)
            } else {
                loaded(options)
            }
        }
        .accessibilityIdentifier("web-image")
    }

    private func loaded(_ options: WebImageOptions) -> some View {
        let feed = WebImageOptions.feed(host: context.connection.id, options: options)
        return ZStack(alignment: .bottom) {
            if let data = feed.value, let image = UIImage(data: data) {
                Color.clear.overlay {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: options.fill ? .fill : .fit)
                }
                .clipped()
            } else {
                WebEmpty(text: feed.isLoading ? L("Loading…") : L("The picture did not load"))
            }
            if let caption = options.caption {
                Text(caption).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(.black.opacity(0.45))
            }
        }
        .watching([feed])
    }
}
