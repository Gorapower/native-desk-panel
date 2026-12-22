import DeskPanelKit
import SwiftUI

// Shared pieces of the S3 system widgets: each metric's color, symbol and name, the polling helper and the note after
// an action. The headers, values, meters and charts are the app-wide parts in App/Sources/Look/. Everything here reads
// one host (the widget's `context.connection`); nothing is global.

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
        case .cputemp: return .orange
        case .cpupower: return .yellow
        }
    }

    var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .gpu, .vram, .gpuclock: return "display"
        case .ram, .swap: return "memorychip"
        case .net: return "network"
        case .down: return "arrow.down.circle"
        case .up: return "arrow.up.circle"
        case .ping: return "wave.3.right"
        case .gputemp, .hotspot, .cputemp: return "thermometer.medium"
        case .gpupower, .cpupower: return "bolt"
        }
    }

    /// The name in a widget's header or legend: the usual abbreviation where there is one.
    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .ram: return "RAM"
        case .vram: return "VRAM"
        default: return name
        }
    }

    /// `title` for a narrow card, where the thermometer and the °C say the rest of "GPU temperature".
    var shortTitle: String {
        switch self {
        case .gputemp: return Self.gpu.title
        case .cputemp: return Self.cpu.title
        default: return title
        }
    }

    /// `value` on this metric's own scale, for a chart's axis.
    func axisLabel(_ value: Double, in state: AgentState?) -> String {
        if isRate {
            let rate = SystemFormat.rate(value)
            return value > 0 ? "\(rate.value) \(rate.unit)" : "0"
        }
        let unit = unit(in: state)
        return SystemFormat.whole(value) + (unit == "%" || unit == "°C" ? unit.prefix(1) : "")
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
    var id = "system-action-banner"
    @Environment(\.widgetSpace) private var space

    var body: some View {
        Label {
            Text(text).lineLimit(space.isCompact ? 3 : 2).minimumScaleFactor(0.8)
        } icon: {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? Color.red : Color.green)
        }
        .font((space.isCompact ? Font.caption : .footnote).weight(.medium))
        .padding(.horizontal, space.isCompact ? 10 : 14)
        .padding(.vertical, space.isCompact ? 6 : 8)
        .floatingSurface(in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .accessibilityIdentifier(id)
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
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: WidgetMetrics.cornerRadius, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("agent-update-notice")
        }
    }
}
