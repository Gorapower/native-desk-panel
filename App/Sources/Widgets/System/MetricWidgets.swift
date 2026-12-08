import Charts
import DeskPanelKit
import SwiftUI

/// Metric tile (`stat`): one live value with a sparkline of its recent history.
struct StatWidget: View {
    let context: WidgetContext

    private var metric: SystemMetric { SystemMetric.option(context.options["metric"]) }

    var body: some View {
        let state = context.session.state
        let history = context.session.history.series(metric, last: 90)
        let text = metric.text(in: state)
        ZStack(alignment: .bottom) {
            if !history.isEmpty {
                SystemSparkline(series: history,
                                maximum: metric.maximum(in: state, history: context.session.history.scaleValues(metric, last: 90)),
                                tint: metric.tint)
                    .opacity(0.55)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.top, 24)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(caption(state))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(metric.tint)
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(text.value)
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(text.unit).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                Text(metric.detail(in: state))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(10)
        .contentShape(Rectangle())
        .modifier(CPUDetailsOnTap(context: context, enabled: metric == .cpu))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metric.name)
        .accessibilityValue(Text(verbatim: "\(text.value) \(text.unit), \(metric.detail(in: state))"))
        .accessibilityIdentifier("system-stat-\(metric.rawValue)")
    }

    private func caption(_ state: AgentState?) -> String {
        guard let pct = metric.percent(in: state) else { return metric.label }
        return "\(metric.label) (\(Int(pct.rounded()))%)"
    }
}

/// Gauge (`gauge`): a ring for one metric, colored by its thresholds.
struct GaugeWidget: View {
    let context: WidgetContext

    private var metric: SystemMetric { SystemMetric.option(context.options["metric"]) }

    var body: some View {
        let state = context.session.state
        let values = context.session.history.scaleValues(metric, last: 90)
        let fraction = metric.fraction(in: state, history: values) ?? 0
        let color = metric.level(in: state, history: values).color(otherwise: metric.tint)
        let text = metric.text(in: state)
        VStack(spacing: 4) {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let line = max(5, side * 0.09)
                ZStack {
                    Circle().stroke(Color(.tertiarySystemFill), lineWidth: line)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(color.gradient, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.4), value: fraction)
                    VStack(spacing: 0) {
                        Text(text.value)
                            .font(.system(size: max(10, side * 0.26), weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(text.unit).font(.system(size: max(8, side * 0.11))).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(line * 1.6)
                }
                .frame(width: side, height: side)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(metric.label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(metric.tint)
                .lineLimit(1)
            Text(metric.detail(in: state))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(8)
        .contentShape(Rectangle())
        .modifier(CPUDetailsOnTap(context: context, enabled: metric == .cpu))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metric.name)
        .accessibilityValue(Text(verbatim: "\(text.value) \(text.unit)"))
        .accessibilityIdentifier("system-gauge-\(metric.rawValue)")
    }
}

/// Chart (`chart`): the last 90 seconds of one or more series.
struct ChartWidget: View {
    let context: WidgetContext

    var body: some View {
        let option = SystemMetric.chartOption(context.options["metrics"])
        let metrics = option.metrics
        let state = context.session.state
        let history = context.session.history
        let single = metrics.count == 1 ? metrics[0] : nil
        let isNetwork = metrics.allSatisfy { $0 == .down || $0 == .up }
        VStack(alignment: .leading, spacing: 4) {
            SystemWidgetHeader(title: title(metrics, single: single, isNetwork: isNetwork),
                               trailing: trailing(state, single: single, isNetwork: isNetwork),
                               tint: metrics[0].tint)
            if let single {
                let text = single.text(in: state)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(text.value)
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(text.unit).font(.caption).foregroundStyle(.secondary)
                    let detail = single.detail(in: state)
                    if !detail.isEmpty {
                        Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            } else {
                legend(metrics, state: state)
            }
            chart(metrics, state: state, history: history)
                .frame(maxHeight: .infinity)
            if !option.unknown.isEmpty {
                Text(L("Not shown: \(option.unknown.joined(separator: ", "))"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .contentShape(Rectangle())
        .modifier(CPUDetailsOnTap(context: context, enabled: metrics.contains(.cpu)))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("system-chart")
    }

    private func title(_ metrics: [SystemMetric], single: SystemMetric?, isNetwork: Bool) -> String {
        if let single { return single.name.uppercased(with: Localization.locale) }
        if isNetwork { return L("NETWORK") }
        return metrics.map(\.label).joined(separator: " · ")
    }

    private func trailing(_ state: AgentState?, single: SystemMetric?, isNetwork: Bool) -> String {
        if let single { return single.title(in: state) ?? "" }
        if isNetwork, let ping = state?.readings.ping {
            return L("Ping \(ping.ms.map { "\(Int($0.rounded())) ms" } ?? "—") · loss \(SystemFormat.whole(ping.lossPct ?? 0))%")
        }
        return ""
    }

    private func legend(_ metrics: [SystemMetric], state: AgentState?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { legendItems(metrics, state: state) }
            VStack(alignment: .leading, spacing: 1) { legendItems(metrics, state: state) }
        }
        .font(.caption.monospacedDigit())
    }

    @ViewBuilder
    private func legendItems(_ metrics: [SystemMetric], state: AgentState?) -> some View {
        ForEach(metrics, id: \.self) { metric in
            let text = metric.text(in: state)
            HStack(spacing: 3) {
                Circle().fill(metric.tint).frame(width: 6, height: 6)
                Text(metric == .down ? "↓" : metric == .up ? "↑" : metric.label).foregroundStyle(.secondary)
                Text(verbatim: "\(text.value) \(text.unit)").fontWeight(.semibold)
            }
            .lineLimit(1)
        }
    }

    /// One series: its own scale. Several: each drawn against its own maximum (0–100 % of it), like the stock panel.
    private func chart(_ metrics: [SystemMetric], state: AgentState?, history: MetricsHistory) -> some View {
        let lines = metrics.map { metric -> ChartLine in
            let series = history.series(metric, last: 90)
            return ChartLine(metric: metric, points: series.map { ChartLine.Point(date: $0.date, value: $0.value) },
                             maximum: metric.maximum(in: state, history: history.scaleValues(metric, last: 90)))
        }
        let single = metrics.count == 1
        return Chart {
            ForEach(lines) { line in
                let metric = line.metric, maximum = line.maximum
                ForEach(line.points) { point in
                    let y = single ? min(max(point.value, 0), maximum) : min(max(point.value / max(maximum, 0.000_1), 0), 1) * 100
                    LineMark(x: .value("Time", point.date), y: .value("Value", y), series: .value("Series", metric.rawValue))
                        .foregroundStyle(metric.tint)
                        .lineStyle(StrokeStyle(lineWidth: 1.8))
                        .interpolationMethod(.monotone)
                    if single {
                        AreaMark(x: .value("Time", point.date), y: .value("Value", y))
                            .foregroundStyle(metric.tint.opacity(0.15))
                            .interpolationMethod(.monotone)
                    }
                }
            }
        }
        .chartYScale(domain: 0...(single ? max(lines[0].maximum, 0.000_1) : 100))
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(Color(.separator).opacity(0.5))
            }
        }
        .chartLegend(.hidden)
        .accessibilityHidden(true)
    }
}

private struct ChartLine: Identifiable {
    struct Point: Identifiable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    let metric: SystemMetric
    let points: [Point]
    let maximum: Double
    var id: SystemMetric { metric }
}

/// A tap on a CPU tile, gauge or chart shows the per-core readings the computer reports.
struct CPUDetailsOnTap: ViewModifier {
    let context: WidgetContext
    let enabled: Bool
    @State private var showing = false

    func body(content: Content) -> some View {
        if enabled {
            content
                .onTapGesture { showing = true }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Shows every core")
                .sheet(isPresented: $showing) {
                    CPUDetailsSheet(connection: context.connection)
                        .presentationDetents([.medium, .large])
                }
        } else {
            content
        }
    }
}

struct CPUDetailsSheet: View {
    let connection: HostConnection
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let state = connection.session.state
        let pc = state?.pc
        NavigationStack {
            List {
                Section {
                    LabeledContent("Load", value: "\(SystemMetric.cpu.text(in: state).value)%")
                    if let t = pc?.cpuTemp { LabeledContent("Temperature", value: "\(SystemFormat.whole(t))°C") }
                    if let p = pc?.cpuPower { LabeledContent("Package power", value: "\(SystemFormat.whole(p)) W") }
                    if let p = pc?.cpuCoresPower { LabeledContent("Cores power", value: "\(SystemFormat.oneDecimal(p)) W") }
                    if let v = pc?.cpuCoreVoltage { LabeledContent("Core voltage", value: String(format: "%.2f V", v)) }
                    if let m = pc?.cpuCoreMaxLoad { LabeledContent("Busiest core", value: "\(SystemFormat.whole(m))%") }
                    if let up = pc?.uptimeSec { LabeledContent("Uptime", value: SystemFormat.uptime(seconds: up)) }
                } header: {
                    Text(pc?.cpuName ?? L("Processor"))
                }
                Section("Cores") {
                    if let cores = pc?.cpuCores, !cores.isEmpty {
                        ForEach(cores) { core in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(L("Core \(core.number)")).font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text([core.load.map { "\(SystemFormat.whole($0))%" },
                                          core.clockMhz.map { "\(SystemFormat.whole($0)) MHz" },
                                          core.temperature.map { "\(SystemFormat.whole($0))°C" }]
                                        .compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                SystemBar(fraction: (core.load ?? 0) / 100, tint: .blue)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } else {
                        Text("This computer does not report per-core readings.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Processor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .accessibilityIdentifier("cpu-details")
    }
}
