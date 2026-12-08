import Charts
import DeskPanelKit
import SwiftUI

// Shared pieces of the S3 system widgets: colors, headers, meters, sparklines and the polling helper. Everything here
// reads one host (the widget's `context.connection`); nothing is global.

extension SystemMetric {
    var tint: Color {
        switch self {
        case .cpu: return .blue
        case .gpu, .vram: return .purple
        case .ram: return .teal
        case .swap: return .mint
        case .net, .down: return .green
        case .up: return .orange
        case .ping: return .cyan
        case .gputemp: return .red
        case .hotspot: return .pink
        case .gpupower: return .yellow
        case .gpuclock: return .indigo
        case .cputemp: return Color(red: 0.95, green: 0.45, blue: 0.2)
        case .cpupower: return Color(red: 0.85, green: 0.65, blue: 0.1)
        }
    }

    var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .gpu, .vram, .gpuclock: return "rectangle.3.group"
        case .ram, .swap: return "memorychip"
        case .net, .down: return "arrow.down.circle"
        case .up: return "arrow.up.circle"
        case .ping: return "wave.3.right"
        case .gputemp, .hotspot, .cputemp: return "thermometer.medium"
        case .gpupower, .cpupower: return "bolt"
        }
    }
}

extension SystemMetric.Level {
    func color(otherwise tint: Color) -> Color {
        switch self {
        case .normal: return tint
        case .warning: return .orange
        case .critical: return .red
        }
    }
}

/// The small caption at the top of a widget, with an optional trailing note.
struct SystemWidgetHeader: View {
    let title: String
    var trailing: String = ""
    var tint: Color = .secondary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
            Spacer(minLength: 4)
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }
}

/// A centered, quiet message filling the widget ("Waiting…", "No GPU data").
struct SystemWidgetNote: View {
    let text: String
    var symbol: String?

    var body: some View {
        VStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.title3).foregroundStyle(.tertiary) }
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// A labelled bar: "RAM  20.8 / 30 GB" over a track.
struct SystemMeterRow: View {
    let title: String
    let value: String
    let fraction: Double
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.caption.weight(.medium)).lineLimit(1)
                Spacer(minLength: 6)
                Text(value).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
            SystemBar(fraction: fraction, tint: tint)
        }
        .accessibilityElement(children: .combine)
    }
}

struct SystemBar: View {
    let fraction: Double
    let tint: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                let f = min(max(fraction.isFinite ? fraction : 0, 0), 1)
                Capsule().fill(tint.gradient)
                    .frame(width: f > 0 ? max(geo.size.width * f, height) : 0)
            }
        }
        .frame(height: height)
        .animation(.easeInOut(duration: 0.35), value: fraction)
    }
}

/// One history series as a filled line, scaled 0…`maximum`.
struct SystemSparkline: View {
    let series: [(date: Date, value: Double)]
    let maximum: Double
    let tint: Color
    var showsGrid = false

    var body: some View {
        Chart {
            ForEach(Array(series.enumerated()), id: \.offset) { _, point in
                AreaMark(x: .value("Time", point.date), y: .value("Value", clamp(point.value)))
                    .foregroundStyle(tint.opacity(0.16))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Time", point.date), y: .value("Value", clamp(point.value)))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 1.6))
                    .interpolationMethod(.monotone)
            }
        }
        .chartYScale(domain: 0...max(maximum, 0.000_1))
        .chartXAxis(.hidden)
        .chartYAxis(showsGrid ? .automatic : .hidden)
        .chartLegend(.hidden)
        .accessibilityHidden(true)
    }

    private func clamp(_ v: Double) -> Double { min(max(v, 0), max(maximum, 0.000_1)) }
}

/// Runs `body` now and then every `interval` seconds while the widget is on screen and the app is in front. Reads
/// only: actions are sent once from the widget's own buttons.
struct SystemPolling: ViewModifier {
    let interval: TimeInterval
    let id: String
    let body: @MainActor () async -> TimeInterval?
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.task(id: "\(id)|\(scenePhase == .active)") {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                let next = await body() ?? interval
                try? await Task.sleep(nanoseconds: UInt64(max(next, 0.25) * 1_000_000_000))
            }
        }
    }
}

extension View {
    /// Polls while visible: `load` returns the delay before the next read, or nil for `every`.
    func systemPolling(every interval: TimeInterval, id: String,
                       _ load: @escaping @MainActor () async -> TimeInterval?) -> some View {
        modifier(SystemPolling(interval: interval, id: id, body: load))
    }
}

/// A short message over a widget after an action ("Ended 1 process"), gone after a few seconds.
struct SystemActionBanner: View {
    let text: String
    let isError: Bool

    var body: some View {
        Label(text, systemImage: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            .font(.caption.weight(.medium))
            .foregroundStyle(isError ? Color.red : Color.green)
            .lineLimit(2)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .accessibilityIdentifier("system-action-banner")
    }
}

@MainActor
@Observable
final class SystemBannerState {
    private(set) var message: (text: String, isError: Bool)?
    private var generation = 0

    func show(_ text: String, isError: Bool = false) {
        generation += 1
        let mine = generation
        message = (text, isError)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if self?.generation == mine { self?.message = nil }
        }
    }
}

extension WidgetContext {
    /// The widget's string option, or `fallback` when missing or empty.
    func text(_ key: String, _ fallback: String) -> String {
        let value = options[key]?.stringValue ?? ""
        return value.isEmpty ? fallback : value
    }
}

/// ST-7: a newer agent is available on this computer. Text only; updating runs on the computer.
struct AgentUpdateNoticeView: View {
    let notice: AgentUpdateNotice?

    var body: some View {
        if let version = notice?.newerAgent {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("PhoneBox agent \(version) is available")).font(.subheadline.weight(.semibold))
                    Text("Update it on the computer; this app keeps working meanwhile.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("agent-update-notice")
        }
    }
}
