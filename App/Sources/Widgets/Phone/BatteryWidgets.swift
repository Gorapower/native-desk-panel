import DeskPanelKit
import SwiftUI

/// Phone battery (`battery`): this phone's level and whether it charges (PH-3). iOS gives no battery temperature
/// (EX-11). Read every 20 s.
struct PhoneBatteryWidget: View {
    let context: WidgetContext

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            let reading = context.connection.phone.device?.battery()
            GeometryReader { geo in
                let ring = max(0, min(geo.size.width, geo.size.height - 34) * 0.84)
                VStack(spacing: 4) {
                    BatteryRing(level: reading?.level, band: nil, color: reading.map { BatteryTone.dial($0).color } ?? .gray,
                                size: ring)
                        .frame(maxWidth: .infinity)
                    Text("PHONE").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    Text(reading.map { $0.plugged ? L("Charging") : L("On battery") } ?? L("Battery level unavailable"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(8)
        }
        .accessibilityElement(children: .combine)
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
            GeometryReader { geo in
                let ring = max(0, min(geo.size.width, geo.size.height - 44) * 0.84)
                VStack(spacing: 4) {
                    Text("Battery care").font(.caption.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                    BatteryRing(level: reading?.level, band: settings.enabled ? (settings.min, settings.max) : nil,
                                color: reading.map { BatteryTone.care($0, settings: settings).color } ?? .gray, size: ring)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    HStack(spacing: 4) {
                        if let reading {
                            Image(systemName: reading.plugged ? "bolt.fill" : "battery.75percent")
                                .foregroundStyle(reading.plugged ? .green : .secondary)
                        }
                        Text(reading.map { ChargeCareText.line($0, settings: settings) } ?? L("Battery level unavailable"))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("charge-care")
    }
}

/// A level ring, with the care band drawn under it when given.
struct BatteryRing: View {
    let level: Int?
    let band: (min: Int, max: Int)?
    let color: Color
    let size: CGFloat

    var body: some View {
        let width = max(4, size * 0.1)
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: width)
            if let band {
                Circle()
                    .trim(from: CGFloat(band.min) / 100, to: CGFloat(max(band.min, band.max)) / 100)
                    .stroke(Color.green.opacity(0.35), style: StrokeStyle(lineWidth: width * 1.8))
                    .rotationEffect(.degrees(-90))
            }
            Circle()
                .trim(from: 0, to: CGFloat(level ?? 0) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if size >= 36 {
                Text(level.map { "\($0)%" } ?? "—")
                    .font(.system(size: max(9, size * 0.24), weight: .bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, width)
            }
        }
        .frame(width: size, height: size)
    }
}

extension BatteryTone {
    var color: Color {
        switch self {
        case .charging: return .green
        case .low: return .red
        case .warning, .over: return .orange
        case .fair: return Color(red: 0.52, green: 0.8, blue: 0.09)
        case .normal: return .accentColor
        }
    }
}
