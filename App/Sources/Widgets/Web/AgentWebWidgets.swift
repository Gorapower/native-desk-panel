import DeskPanelKit
import SwiftUI

// Web & data widgets whose data the computer fetches (S11): News feeds (`/api/feeds`), Stocks (`/api/stocks`) and
// Stock forum (`/api/guba`). Reads go to the widget's own host; opening an article is one POST to that host.

/// What these widgets say when the computer has nothing for them.
@MainActor private func agentMissing<Value>(_ feed: ServiceFeed<Value>) -> String {
    guard let error = feed.lastError else { return L("Loading…") }
    return error == .notOffered ? L("Not offered by this computer") : L("Offline")
}

/// News feeds (`feeds`): headlines from the computer's RSS and Atom feeds; a tap opens the article in the computer's
/// browser when this widget and the computer allow it. Articles opened from this phone lose their accent.
struct FeedsWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel?

    var body: some View {
        let options = FeedsOptions(options: context.options)
        let feed = ServiceFeed<FeedsSnapshot>.for(context.connection, path: "/api/feeds", interval: { _ in 60 })
        let read = Set(context.localStore.value([String].self, for: FeedsReadList.storeKey) ?? [])
        TimelineView(.everyMinute) { timeline in
            VStack(alignment: .leading, spacing: 6) {
                if let title = options.shownTitle {
                    WebTitle(text: title, trailingSymbol: feed.value.map { options.errors($0).isEmpty } == false
                             ? "exclamationmark.triangle.fill" : nil)
                }
                if let snapshot = feed.value {
                    let items = options.items(snapshot)
                    if items.isEmpty {
                        WebEmpty(text: options.emptyText(snapshot))
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(items) { item in
                                    row(item, options: options, snapshot: snapshot, read: read.contains(item.id), now: timeline.date)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                } else {
                    WebEmpty(text: agentMissing(feed))
                }
                ServiceStatusLine(model: model)
            }
            .padding(10)
        }
        .watching([feed])
        .onAppear { if model == nil { model = ServiceWidgetModel(connection: context.connection) } }
        .accessibilityIdentifier("web-feeds")
    }

    private func row(_ item: FeedsSnapshot.Item, options: FeedsOptions, snapshot: FeedsSnapshot, read: Bool, now: Date) -> some View {
        let link = item.openable && options.canOpen(snapshot)
        return Button {
            open(item, options: options, snapshot: snapshot)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(link && !read ? Color.orange : Color.clear)
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.subheadline).lineLimit(options.lines).multilineTextAlignment(.leading)
                    let meta = options.meta(item, now: now)
                    if !meta.isEmpty { Text(meta).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!item.openable)
        .accessibilityIdentifier("feeds-item-\(item.id)")
    }

    private func open(_ item: FeedsSnapshot.Item, options: FeedsOptions, snapshot: FeedsSnapshot) {
        guard item.openable, let model else { return }
        guard options.canOpen(snapshot) else {
            model.show(L("Opening articles is off: turn on “Open articles on the PC” in the widget’s settings"), error: true)
            return
        }
        let store = context.localStore
        Task {
            await model.perform("open-\(item.id)", done: L("Opening on the computer")) { client in
                _ = try await client.action(FeedsOptions.openPath(id: item.id))
                let ids = store.value([String].self, for: FeedsReadList.storeKey) ?? []
                store.set(FeedsReadList.adding(item.id, to: ids), for: FeedsReadList.storeKey)
            }
        }
    }
}

/// Stocks (`stocks`): the computer's watchlist as a price list, or intraday charts in a grid.
struct StocksWidget: View {
    let context: WidgetContext

    var body: some View {
        let options = StocksOptions(options: context.options)
        let feed = ServiceFeed<StocksSnapshot>.for(context.connection, path: "/api/stocks",
                                                   interval: { _ in options.chart ? 60 : 30 })
        Group {
            if options.chart {
                chart(feed, options: options)
            } else {
                list(feed, options: options)
            }
        }
        .padding(10)
        .watching([feed])
        .accessibilityIdentifier("web-stocks")
    }

    private static var chinese: Bool { Localization.locale.language.languageCode == .chinese }

    private func color(_ percent: Double, _ options: StocksOptions) -> Color {
        switch StocksOptions.direction(percent) {
        case 1: return options.greenUp ? WebColors.up : WebColors.down
        case -1: return options.greenUp ? WebColors.down : WebColors.up
        default: return .secondary
        }
    }

    private func stale(_ feed: ServiceFeed<StocksSnapshot>) -> Bool {
        feed.value?.error != nil || (feed.lastError != nil && feed.value != nil)
    }

    private func list(_ feed: ServiceFeed<StocksSnapshot>, options: StocksOptions) -> some View {
        let snapshot = feed.value
        let updated = snapshot?.updated.map { Date(timeIntervalSince1970: Double($0) / 1000).formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Localization.locale)) }
        return VStack(alignment: .leading, spacing: 6) {
            WebTitle(text: L("Stocks"), trailing: snapshot?.quotes.isEmpty == false ? (stale(feed) ? L("Some data may be stale") : updated) : nil)
            if let quotes = snapshot?.quotes, !quotes.isEmpty {
                VStack(spacing: 0) {
                    ForEach(quotes) { quote in
                        HStack(spacing: 8) {
                            Text(quote.displayName(chinese: Self.chinese)).font(.subheadline.weight(.bold)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(quote.price.formatted(.number.precision(.fractionLength(0...8))))
                                .font(.subheadline.monospacedDigit())
                            Text(quote.percentText).font(.subheadline.weight(.semibold).monospacedDigit())
                                .frame(minWidth: 62, alignment: .trailing)
                            Text(quote.changeText).font(.caption.monospacedDigit()).frame(minWidth: 52, alignment: .trailing)
                        }
                        .foregroundStyle(color(quote.changePercent, options))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxHeight: .infinity)
                    }
                }
            } else {
                WebEmpty(text: snapshot != nil ? L("Rates unavailable") : agentMissing(feed))
            }
        }
    }

    private func chart(_ feed: ServiceFeed<StocksSnapshot>, options: StocksOptions) -> some View {
        let quotes = Array((feed.value?.quotes ?? []).prefix(options.count))
        return VStack(alignment: .leading, spacing: 4) {
            if stale(feed) { Text("Some data may be stale").font(.caption2).foregroundStyle(.secondary) }
            if quotes.isEmpty {
                WebEmpty(text: feed.value != nil ? L("Rates unavailable") : agentMissing(feed))
            } else {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(0..<options.rows, id: \.self) { r in
                        GridRow {
                            ForEach(0..<options.columns, id: \.self) { c in
                                let i = r * options.columns + c
                                if i < quotes.count {
                                    StockChartTile(connection: context.connection, quote: quotes[i], options: options,
                                                   color: color(quotes[i].changePercent, options))
                                } else {
                                    Color.clear
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// One intraday chart: the day's prices against yesterday's close.
private struct StockChartTile: View {
    let connection: HostConnection
    let quote: StockQuote
    let options: StocksOptions
    let color: Color

    var body: some View {
        let feed = ServiceFeed<StockMinutes>.for(connection, path: StockMinutes.path(code: quote.code), interval: { _ in 60 })
        VStack(spacing: 2) {
            HStack {
                Text(quote.displayName(chinese: Localization.locale.language.languageCode == .chinese)).font(.caption2.weight(.bold))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(quote.percentText).font(.caption2.monospacedDigit()).foregroundStyle(color)
                if feed.lastError != nil && feed.value != nil || feed.value?.error != nil {
                    Image(systemName: "exclamationmark.triangle.fill").font(.caption2).foregroundStyle(.orange)
                        .accessibilityLabel("Some data may be stale")
                }
            }
            if let minutes = feed.value, minutes.points.count >= 2 {
                IntradayChart(minutes: minutes, code: quote.code, color: color)
            } else {
                WebEmpty(text: feed.lastError != nil ? L("Offline") : (feed.value != nil ? L("Rates unavailable") : L("Loading…")))
                    .font(.caption2)
            }
        }
        .padding(5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.secondary.opacity(0.3)))
        .watching([feed])
    }
}

private struct IntradayChart: View {
    let minutes: StockMinutes
    let code: String
    let color: Color

    var body: some View {
        Canvas { canvas, size in
            let prices = minutes.points.map(\.price)
            let prev = minutes.prevClose > 0 ? minutes.prevClose : prices[0]
            let low = min(prices.min()!, prev), high = max(prices.max()!, prev)
            let span = high - low == 0 ? max(abs(high) * 0.001, 1) : high - low
            let pad = size.height * 0.1
            func y(_ p: Double) -> CGFloat { pad + (size.height - pad * 2) * CGFloat(1 - (p - low) / span) }
            let xs = StocksOptions.xPositions(minutes.points, code: code)
            var line = Path()
            for (i, p) in prices.enumerated() {
                let point = CGPoint(x: size.width * CGFloat(xs[i]), y: y(p))
                i == 0 ? line.move(to: point) : line.addLine(to: point)
            }
            var base = Path()
            base.move(to: CGPoint(x: 0, y: y(prev)))
            base.addLine(to: CGPoint(x: size.width, y: y(prev)))
            canvas.stroke(base, with: .color(.gray.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            var fill = line
            fill.addLine(to: CGPoint(x: size.width * CGFloat(xs.last!), y: y(prev)))
            fill.addLine(to: CGPoint(x: size.width * CGFloat(xs[0]), y: y(prev)))
            fill.closeSubpath()
            canvas.fill(fill, with: .color(color.opacity(0.15)))
            canvas.stroke(line, with: .color(color), lineWidth: 1.5)
        }
    }
}

/// Stock forum (`guba`): the latest East Money forum posts for one stock, fetched by the computer.
struct GubaWidget: View {
    let context: WidgetContext

    var body: some View {
        let options = GubaOptions(options: context.options)
        let feed = options.path.map { ServiceFeed<GubaSnapshot>.for(context.connection, path: $0, interval: { _ in 300 }) }
        VStack(alignment: .leading, spacing: 6) {
            if let feed, let code = options.code {
                let updated = feed.value?.updated.map { Date(timeIntervalSince1970: Double($0) / 1000).formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Localization.locale)) }
                WebTitle(text: L("Stock forum · \(code)"),
                         trailing: feed.value?.error == "stale" ? [updated, L("Offline")].compactMap { $0 }.joined(separator: " · ") : updated)
                if let posts = feed.value?.posts, !posts.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(posts) { post in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(String(post.title.prefix(40))).font(.caption).lineLimit(1)
                                HStack(spacing: 8) {
                                    Text(String(post.author.prefix(10)))
                                    Text(post.shortTime)
                                    Text(L("Reads \(post.reads)"))
                                    Text(L("Comments \(post.comments)"))
                                }
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(maxHeight: .infinity, alignment: .leading)
                        }
                    }
                } else {
                    WebEmpty(text: feed.value != nil ? L("Offline") : agentMissing(feed))
                }
            } else {
                WebTitle(text: L("Stock forum"))
                WebEmpty(text: L("Set a six-digit stock code in the widget's settings"))
            }
        }
        .padding(10)
        .watching(feed.map { [$0 as ServiceWatchable] } ?? [])
        .accessibilityIdentifier("web-guba")
    }
}
