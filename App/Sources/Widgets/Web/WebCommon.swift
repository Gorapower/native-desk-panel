import DeskPanelKit
import SwiftUI

// Shared parts of the S11 widgets: phone-fetched data (weather, sky, rates, top stories, pictures) and the data the
// computer fetches for them (feeds, stocks, stock forum).

/// A phone-fetched feed is watched like an integration feed: while its widget is on screen and the app in front.
extension WebFeed: ServiceWatchable {
    func refresh(after delay: TimeInterval) {}
}

extension WidgetContext {
    /// The weather place of this widget's host.
    @MainActor var weatherPlace: WeatherPlace { WeatherPlace(config: session.config?.config) }

    @MainActor var weatherFeed: WebFeed<WeatherReport> { WeatherReport.feed(host: connection.id, place: weatherPlace) }
}

/// A weather symbol in the sky's own colors, readable on a light and on a dark card.
struct WeatherSymbol: View {
    let name: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let sun: Color = scheme == .dark ? .yellow : .orange
        let cloud = Color(.systemGray2)
        let layers: (Color, Color, Color) = switch true {
        case name.hasPrefix("sun"): (sun, sun, sun)
        case name.hasPrefix("moon"): (.indigo, sun, sun)
        case name.contains("cloud.sun"): (cloud, sun, .blue)
        case name.contains("cloud.moon"): (cloud, .indigo, .blue)
        case name.contains("bolt"): (cloud, sun, .blue)
        case name.contains("snow"), name.contains("sleet"): name == "snowflake" ? (.cyan, .cyan, .cyan) : (cloud, .cyan, .cyan)
        case name.contains("fog"): (cloud, Color(.systemGray3), cloud)
        case name.hasPrefix("cloud"): (cloud, .blue, .blue)
        default: (.secondary, .secondary, .secondary)
        }
        Image(systemName: name)
            .symbolRenderingMode(.palette)
            .foregroundStyle(layers.0, layers.1, layers.2)
            .accessibilityHidden(true)
    }
}

/// Which way a price went, in the system's green and red.
enum PriceTrend {
    case good, bad, flat

    init(_ percent: Double) { self = percent >= 0 ? .good : .bad }

    /// Lines and text on the card.
    var tint: Color {
        switch self {
        case .good: .green
        case .bad: .red
        case .flat: .secondary
        }
    }

    /// Behind white text: the system's darker green and red, in every appearance.
    var fill: Color {
        switch self {
        case .good: Color(red: 0.14, green: 0.54, blue: 0.24)
        case .bad: Color(red: 0.84, green: 0, blue: 0.08)
        case .flat: Color(red: 0.42, green: 0.42, blue: 0.45)
        }
    }
}

/// A row of a price list: the name, the trend where there is room, the price, and the change on its color.
struct PriceRow: View {
    let name: String
    let price: String
    /// The change in percent; none when it is not known.
    let percent: Double?
    /// The change as the list writes it ("+1.24%").
    let change: String
    /// The color of the change: a list may show a rise in red.
    let trend: PriceTrend
    /// The change in the price itself, in a wide card.
    var detail: String?
    var series: [Double] = []
    var seriesTrend: PriceTrend = .flat
    @Environment(\.widgetSpace) private var space
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @ScaledMetric(relativeTo: .footnote) private var pillWidth: CGFloat = 62
    @ScaledMetric(relativeTo: .subheadline) private var priceWidth: CGFloat = 72

    var body: some View {
        Group {
            if space.size.width < 230 {
                // As much as the width holds; in the narrowest card the price has the color of its change.
                ViewThatFits(in: .horizontal) {
                    if series.count > 1 {
                        HStack(spacing: 6) {
                            shortName
                            TrendChart(lines: [Self.line(series, seriesTrend.tint)], showsGrid: false).frame(width: 26, height: 14)
                            Text(price).layoutPriority(1)
                            Text(percent == nil ? "—" : change).fontWeight(.medium).foregroundStyle(trend.tint).layoutPriority(1)
                        }
                    }
                    HStack(spacing: 6) {
                        shortName
                        Text(price).layoutPriority(1)
                        Text(percent == nil ? "—" : change).fontWeight(.medium).foregroundStyle(trend.tint).layoutPriority(1)
                    }
                    HStack(spacing: 4) {
                        Text(name).fontWeight(.semibold)
                        Spacer(minLength: 0)
                        if withoutColor {
                            Image(systemName: (percent ?? 0) == 0 ? "minus" : percent! > 0 ? "arrow.up" : "arrow.down").imageScale(.small).foregroundStyle(trend.tint)
                        }
                        Text(price).fontWeight(.medium).foregroundStyle(trend.tint).layoutPriority(1)
                    }
                }
                .font(.caption)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: [name, price, percent == nil ? "" : change].joined(separator: ", ")))
            } else {
                HStack(spacing: 10) {
                    Text(name).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
                    if series.count > 1, space.size.width >= 290 {
                        TrendChart(lines: [Self.line(series, seriesTrend.tint)], showsGrid: false)
                            .frame(maxWidth: 90, minHeight: 18, maxHeight: 30)
                    }
                    if let detail, space.size.width >= 330 * priceWidth / 72 { Text(detail).foregroundStyle(.secondary) }
                    Text(price).minimumScaleFactor(0.7).frame(minWidth: space.size.width >= 290 ? priceWidth : nil, alignment: .trailing).layoutPriority(1)
                    Text(percent == nil ? "—" : change)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .frame(minWidth: pillWidth, alignment: .trailing)
                        .background(percent == nil ? PriceTrend.flat.fill : trend.fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .layoutPriority(1)
                }
                .font(.subheadline)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    /// The name in a narrow row: cut when it is long, so the numbers stay whole.
    private var shortName: some View {
        Text(name).fontWeight(.semibold).frame(minWidth: 28, idealWidth: 28, maxWidth: .infinity, alignment: .leading)
    }

    /// The series over its own lowest value, so a small move is still visible.
    private static func line(_ values: [Double], _ tint: Color) -> TrendLine {
        let low = values.min() ?? 0
        return TrendLine(id: "price", points: values.enumerated().map {
            .init(date: Date(timeIntervalSinceReferenceDate: Double($0.offset)), value: $0.element - low)
        }, maximum: (values.max() ?? 0) - low, tint: tint)
    }
}

/// A price list: the rows share the card's height while all of them fit, else they scroll.
struct PriceRows<Element: Identifiable, Row: View>: View {
    let data: [Element]
    @ViewBuilder let row: (Element) -> Row

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 4) {
                ForEach(data) { row($0).frame(maxHeight: 52) }
            }
            WidgetRows(data: data, spacing: 6, scrolls: true, row: row)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Fetches the forecast again when the widget's host sends `refresh` (`POST /api/refresh` on the computer), like the
/// stock panel; only while the widget is on screen.
private struct RefreshOnHostEvent: ViewModifier {
    let connection: HostConnection
    @State private var subscription: HostEventSubscription?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard subscription == nil else { return }
                subscription = connection.events.subscribe { [connection] command in
                    // the place as it is now (it may have changed while the widget stayed on screen)
                    guard command == .refresh else { return }
                    WeatherReport.feed(host: connection.id, place: WeatherPlace(config: connection.session.config?.config)).refresh()
                }
            }
            .onDisappear { subscription = nil }
    }
}

extension View {
    func refreshesWeather(_ context: WidgetContext) -> some View {
        modifier(RefreshOnHostEvent(connection: context.connection))
    }
}
