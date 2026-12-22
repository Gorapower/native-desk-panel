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
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let options = FeedsOptions(options: context.options)
        let feed = ServiceFeed<FeedsSnapshot>.for(context.connection, path: "/api/feeds", interval: { _ in 60 })
        let read = Set(context.localStore.value([String].self, for: FeedsReadList.storeKey) ?? [])
        TimelineView(.everyMinute) { timeline in
            VStack(alignment: .leading, spacing: space.isCompact ? 6 : 10) {
                if let title = options.shownTitle {
                    WidgetHeader(title: title, symbol: "newspaper.fill", tint: look.accentColor) {
                        StaleMark(isStale: feed.value.map { !options.errors($0).isEmpty } ?? false)
                    }
                }
                if let snapshot = feed.value {
                    let items = options.items(snapshot)
                    if items.isEmpty {
                        WidgetMessage(text: options.emptyText(snapshot), symbol: "newspaper")
                    } else {
                        WidgetRows(data: items, spacing: space.isCompact ? 8 : 12, scrolls: true, snaps: options.lines == 1) { item in
                            row(item, options: options, snapshot: snapshot, read: read.contains(item.id), now: timeline.date)
                        }
                    }
                } else {
                    WidgetMessage(text: agentMissing(feed), symbol: "newspaper", isLoading: feed.lastError == nil)
                }
                ServiceStatusLine(model: model)
            }
            .widgetInsets()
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
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // An unread article, as in Mail.
                if options.canOpen(snapshot) {
                    Image(systemName: "circle.fill").font(.caption).imageScale(.small)
                        .foregroundStyle(link && !read ? look.accentColor : .clear)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(space.isCompact ? .footnote : .subheadline).fontWeight(.medium)
                        .lineLimit(options.lines).multilineTextAlignment(.leading)
                    let meta = options.meta(item, now: now)
                    if !meta.isEmpty { Text(meta).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle().inset(by: -5))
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
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let options = StocksOptions(options: context.options)
        let feed = ServiceFeed<StocksSnapshot>.for(context.connection, path: "/api/stocks",
                                                   interval: { _ in options.chart ? 60 : 30 })
        VStack(alignment: .leading, spacing: space.isCompact ? 6 : 10) {
            if options.chart {
                chart(feed, options: options)
            } else {
                list(feed, options: options)
            }
        }
        .widgetInsets()
        .watching([feed])
        .accessibilityIdentifier("web-stocks")
    }

    fileprivate static var chinese: Bool { Localization.locale.language.languageCode == .chinese }

    private func trend(_ percent: Double, _ options: StocksOptions) -> PriceTrend {
        switch StocksOptions.direction(percent) {
        case 1: return options.greenUp ? .good : .bad
        case -1: return options.greenUp ? .bad : .good
        default: return .flat
        }
    }

    private func stale(_ feed: ServiceFeed<StocksSnapshot>) -> Bool {
        feed.value?.error != nil || (feed.lastError != nil && feed.value != nil)
    }

    @ViewBuilder
    private func missing(_ feed: ServiceFeed<StocksSnapshot>) -> some View {
        WidgetMessage(text: feed.value != nil ? L("Rates unavailable") : agentMissing(feed), symbol: "chart.line.uptrend.xyaxis",
                      isLoading: feed.value == nil && feed.lastError == nil)
    }

    @ViewBuilder
    private func list(_ feed: ServiceFeed<StocksSnapshot>, options: StocksOptions) -> some View {
        let quotes = feed.value?.quotes ?? []
        WidgetHeader(title: L("Stocks"), symbol: "chart.line.uptrend.xyaxis", tint: look.accentColor,
                     note: quotes.isEmpty || space.size.width < 170 ? "" : stale(feed) ? L("Some data may be stale") : updatedText(feed.value?.updated) ?? "") {
            StaleMark(isStale: stale(feed))
        }
        if quotes.isEmpty {
            missing(feed)
        } else {
            PriceRows(data: quotes) { quote in
                PriceRow(name: quote.displayName(chinese: Self.chinese),
                         price: quote.price.formatted(.number.precision(.fractionLength(0...8))),
                         percent: quote.changePercent, change: quote.percentText, trend: trend(quote.changePercent, options), detail: quote.changeText)
            }
        }
    }

    @ViewBuilder
    private func chart(_ feed: ServiceFeed<StocksSnapshot>, options: StocksOptions) -> some View {
        let quotes = Array((feed.value?.quotes ?? []).prefix(options.count))
        if stale(feed) { Text("Some data may be stale").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        if quotes.isEmpty {
            missing(feed)
        } else {
            Grid(horizontalSpacing: 16, verticalSpacing: 12) {
                ForEach(0..<options.rows, id: \.self) { r in
                    GridRow {
                        ForEach(0..<options.columns, id: \.self) { c in
                            let i = r * options.columns + c
                            if i < quotes.count {
                                StockChartTile(connection: context.connection, quote: quotes[i], color: trend(quotes[i].changePercent, options).tint)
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

/// When the computer last read its data.
private func updatedText(_ milliseconds: Int64?) -> String? {
    milliseconds.map {
        Date(timeIntervalSince1970: Double($0) / 1000).formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Localization.locale))
    }
}

/// One intraday chart: the day's prices against yesterday's close.
private struct StockChartTile: View {
    let connection: HostConnection
    let quote: StockQuote
    let color: Color

    var body: some View {
        let feed = ServiceFeed<StockMinutes>.for(connection, path: StockMinutes.path(code: quote.code), interval: { _ in 60 })
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Text(quote.displayName(chinese: StocksWidget.chinese)).fontWeight(.semibold)
                Spacer(minLength: 2)
                Text(quote.percentText).fontWeight(.medium).monospacedDigit().foregroundStyle(color)
                StaleMark(isStale: feed.lastError != nil && feed.value != nil || feed.value?.error != nil)
            }
            .font(.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if let minutes = feed.value, minutes.points.count >= 2 {
                IntradayChart(minutes: minutes, code: quote.code, color: color)
            } else {
                WidgetMessage(text: feed.lastError != nil ? L("Offline") : feed.value != nil ? L("Rates unavailable") : L("Loading…"),
                              isLoading: feed.lastError == nil && feed.value == nil)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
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
            canvas.stroke(base, with: .color(Color(.systemGray3)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            var fill = line
            fill.addLine(to: CGPoint(x: size.width * CGFloat(xs.last!), y: y(prev)))
            fill.addLine(to: CGPoint(x: size.width * CGFloat(xs[0]), y: y(prev)))
            fill.closeSubpath()
            canvas.fill(fill, with: .color(color.opacity(0.15)))
            canvas.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Stock forum (`guba`): the latest East Money forum posts for one stock, fetched by the computer.
struct GubaWidget: View {
    let context: WidgetContext

    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let options = GubaOptions(options: context.options)
        let feed = options.path.map { ServiceFeed<GubaSnapshot>.for(context.connection, path: $0, interval: { _ in 300 }) }
        let isStale = feed?.value?.error == "stale"
        let short = space.size.height < 130
        let narrow = space.size.width < 230
        let name = options.code.map { L("Stock forum · \($0)") } ?? L("Stock forum")
        let updated = updatedText(feed?.value?.updated)
        let status = [updated, isStale ? L("Offline") : nil].compactMap { $0 }.joined(separator: " · ")
        VStack(alignment: .leading, spacing: space.isCompact ? 6 : 10) {
            // A narrow card names the stock alone and says "Offline" with its mark, so the time has room.
            WidgetHeader(title: narrow ? options.code ?? name : name, symbol: "text.bubble.fill", tint: look.accentColor,
                         note: space.size.width < 170 ? "" : narrow ? updated ?? "" : status, shrinks: true) {
                StaleMark(isStale: isStale)
            }
            .dynamicTypeSize(...(narrow ? DynamicTypeSize.large : .accessibility5))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(status.isEmpty ? name : "\(name), \(status)")
            if let feed {
                if let posts = feed.value?.posts, !posts.isEmpty {
                    WidgetRows(data: posts, spacing: short ? 3 : 10, scrolls: true) { post in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(post.title).font(space.isCompact ? .footnote : .subheadline).fontWeight(.medium)
                            if !short {
                                HStack(spacing: 8) {
                                    if typeSize <= .xLarge || space.size.width >= 420 { Text(post.author).layoutPriority(-1) }
                                    Text(post.shortTime)
                                    if space.size.width >= 230 {
                                        Text(L("Reads \(post.reads)"))
                                        Text(L("Comments \(post.comments)"))
                                    }
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .lineLimit(1)
                        .accessibilityElement(children: .combine)
                    }
                } else {
                    WidgetMessage(text: feed.value != nil ? L("Offline") : agentMissing(feed), symbol: "text.bubble",
                                  isLoading: feed.value == nil && feed.lastError == nil)
                }
            } else {
                WidgetMessage(text: L("Set a six-digit stock code in the widget's settings"), symbol: "text.bubble")
            }
        }
        .widgetInsets()
        .watching(feed.map { [$0 as ServiceWatchable] } ?? [])
        .accessibilityIdentifier("web-guba")
    }
}
