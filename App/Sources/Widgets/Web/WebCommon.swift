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

/// A widget's small title line: the name on the left, a note on the right.
struct WebTitle: View {
    let text: String
    var trailing: String?
    var trailingSymbol: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(text.uppercased(with: Localization.locale)).font(.caption.weight(.bold)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            if let trailingSymbol { Image(systemName: trailingSymbol).font(.caption2).foregroundStyle(.orange) }
            if let trailing {
                Text(trailing).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// "Loading…", "Weather unavailable" and the like, in the middle of the card.
struct WebEmpty: View {
    let text: String

    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A trend line drawn to fill its frame.
struct Sparkline: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count >= 2, let low = values.min(), let high = values.max() else { return path }
        let span = high - low == 0 ? 1 : high - low
        for (i, value) in values.enumerated() {
            let point = CGPoint(x: rect.minX + rect.width * CGFloat(i) / CGFloat(values.count - 1),
                                y: rect.maxY - 2 - (rect.height - 4) * CGFloat((value - low) / span))
            i == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        return path
    }
}

enum WebColors {
    static let up = Color(red: 0.13, green: 0.77, blue: 0.37)    // #22c55e
    static let down = Color(red: 0.94, green: 0.27, blue: 0.27)  // #ef4444

    static func hex(_ text: String) -> Color { RGBColor(hex: text).map(Color.init) ?? .accentColor }
}

/// "▲ 1.23%" in green or "▼ 0.40%" in red.
struct ChangeLabel: View {
    let percent: Double

    var body: some View {
        Text(MarketFormat.change(percent))
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(percent >= 0 ? WebColors.up : WebColors.down)
            .lineLimit(1)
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
