import DeskPanelKit
import SwiftUI

/// Phone battery (`battery`): this phone's level and whether it charges (PH-3). iOS gives no battery temperature
/// (EX-11). Read every 20 s.
struct PhoneBatteryWidget: View {
    let context: WidgetContext

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            let reading = context.connection.phone.device?.battery()
            let isPad = UIDevice.current.userInterfaceIdiom == .pad
            BatteryCard(title: isPad ? L("This iPad") : L("This iPhone"), symbol: isPad ? "ipad" : "iphone", reading: reading,
                        color: reading.map { BatteryTone.dial($0).color } ?? .secondary,
                        detail: reading.map { $0.plugged ? L("Charging") : L("On battery") } ?? L("Battery level unavailable"))
        }
        .accessibilityIdentifier("phone-battery")
    }
}

/// Battery care (`chargecare`): the phone's level on a ring with the band the computer's charge guard keeps it in
/// (`config.charge`), and what the guard does next (PH-3, PH-11). Read every 15 s.
struct ChargeCareWidget: View {
    let context: WidgetContext

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { _ in
            let settings = ChargeSettings(context.session.config?.config["charge"])
            let reading = context.connection.phone.device?.battery()
            BatteryCard(title: L("Battery care"), symbol: "heart.fill", reading: reading,
                        color: reading.map { BatteryTone.care($0, settings: settings).color } ?? .secondary,
                        detail: reading.map { ChargeCareText.line($0, settings: settings) } ?? L("Battery level unavailable"),
                        range: settings.enabled ? Double(settings.min) / 100...Double(max(settings.min, settings.max)) / 100 : nil)
        }
        .accessibilityIdentifier("charge-care")
    }
}

/// A battery level on a ring, with what it is doing: under the ring, or beside it in a wide card.
private struct BatteryCard: View {
    let title: String
    let symbol: String
    let reading: BatteryReading?
    let color: Color
    let detail: String
    var range: ClosedRange<Double>?
    @Environment(\.widgetSpace) private var space

    var body: some View {
        VStack(alignment: .leading, spacing: space.isCompact ? 4 : 10) {
            WidgetHeader(title: title, symbol: symbol, tint: .green, shrinks: true)
            if space.isWide {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(level).font(.title.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        detailText.lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ring { bolt.font(.title3) }
                }
                .frame(maxHeight: .infinity)
            } else {
                ring {
                    VStack(spacing: 0) {
                        FittedText(text: level, styles: [.title, .title3, .headline, .footnote], singleLine: true).monospacedDigit()
                        if !space.isCompact { bolt.font(.footnote).dynamicTypeSize(...DynamicTypeSize.xxLarge) }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                detailText.lineLimit(space.size.height < 130 ? 1 : 2).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
        }
        .widgetInsets()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(Text(verbatim: [reading.map { "\($0.level)%" }, detail].compactMap { $0 }.joined(separator: ", ")))
    }

    private var level: String { reading.map { "\($0.level)%" } ?? "—" }

    private var detailText: some View {
        Text(detail).font(.caption).foregroundStyle(.secondary).minimumScaleFactor(0.7)
    }

    @ViewBuilder
    private var bolt: some View {
        if reading?.plugged == true { Image(systemName: "bolt.fill").foregroundStyle(.green) }
    }

    private func ring(@ViewBuilder _ label: () -> some View) -> some View {
        Gauge(value: Double(reading?.level ?? 0) / 100) { EmptyView() } currentValueLabel: { label() }
            .gaugeStyle(RingGaugeStyle(tint: color, range: range))
            .frame(maxWidth: 190, maxHeight: 190)
    }
}

extension BatteryTone {
    /// As the system's own battery level: green, orange when it runs down or over the care band, red when low.
    var color: Color {
        switch self {
        case .charging, .fair, .normal: return .green
        case .low: return .red
        case .warning, .over: return .orange
        }
    }
}
