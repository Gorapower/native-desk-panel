import DeskPanelKit
import SwiftUI

/// Metric tile (`stat`): one live value with its recent history, beside the value in a short card and under it in a
/// tall one.
struct StatWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    private var metric: SystemMetric { SystemMetric.option(context.options["metric"]) }

    var body: some View {
        let state = context.session.state
        let text = metric.text(in: state)
        VStack(alignment: .leading, spacing: 4) {
            // The share goes before the name is cut.
            ViewThatFits(in: .horizontal) {
                WidgetHeader(title: metric.title, symbol: metric.symbol, tint: metric.tint, note: share(state))
                WidgetHeader(title: metric.title, symbol: metric.symbol, tint: metric.tint)
            }
            if space.isCompact, space.isWide {
                HStack(alignment: .bottom, spacing: 10) {
                    reading(state, text: text).layoutPriority(1)
                    chart(state).padding(.top, 4)
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            } else {
                ViewThatFits(in: .vertical) {
                    VStack(alignment: .leading, spacing: 6) {
                        reading(state, text: text)
                        chart(state).frame(minHeight: 16, idealHeight: 16)
                    }
                    // The smallest tile: the detail moves beside the value, or goes where it does not fit.
                    VStack(alignment: .leading, spacing: 4) {
                        let value = WidgetValue(value: text.value, unit: text.unit, style: .title3)
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                value
                                Text(metric.detail(in: state)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            value
                        }
                        chart(state).frame(minHeight: 16, idealHeight: 16)
                    }
                    reading(state, text: text).frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .widgetInsets()
        .contentShape(Rectangle())
        .modifier(CPUDetailsOnTap(context: context, enabled: metric == .cpu))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metric.name)
        .accessibilityValue(Text(verbatim: "\(text.value) \(text.unit), \(metric.detail(in: state))"))
        .accessibilityIdentifier("system-stat-\(metric.rawValue)")
    }

    private func reading(_ state: AgentState?, text: (value: String, unit: String)) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetValue(value: text.value, unit: text.unit)
            let detail = metric.detail(in: state)
            if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
    }

    private func chart(_ state: AgentState?) -> some View {
        TrendChart(lines: [metric.trendLine(in: state, history: context.session.history)], showsGrid: !space.isCompact)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// RAM and swap also as a share of their total.
    private func share(_ state: AgentState?) -> String {
        metric.percent(in: state).map { "\(Int($0.rounded()))%" } ?? ""
    }
}

/// Gauge (`gauge`): a ring for one metric, colored by its thresholds. A wide card puts the reading beside the ring.
struct GaugeWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    private var metric: SystemMetric { SystemMetric.option(context.options["metric"]) }

    var body: some View {
        let state = context.session.state
        let values = context.session.history.scaleValues(metric, last: 90)
        let fraction = metric.fraction(in: state, history: values) ?? 0
        let color = metric.level(in: state, history: values).color(otherwise: metric.tint)
        let text = metric.text(in: state)
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(title: space.size.width < 240 ? metric.shortTitle : metric.title, symbol: metric.symbol, tint: metric.tint)
            if space.isWide {
                HStack(alignment: .bottom, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        WidgetValue(value: text.value, unit: text.unit)
                        detail(state)
                    }
                    .layoutPriority(1)
                    ring(fraction, color: color) {
                        // Not the number beside the ring a second time.
                        if text.unit != "%" {
                            ViewThatFits(in: .horizontal) {
                                Text(verbatim: "\(SystemFormat.whole(fraction * 100))%").font(.footnote.weight(.semibold))
                                Color.clear
                            }
                        }
                    }
                    .frame(minWidth: 48, maxWidth: .infinity, alignment: .trailing)
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            } else {
                ring(fraction, color: color) {
                    // A ring too small for "11.3 GB" shows the percentage; the line under it has the amount.
                    ViewThatFits(in: .horizontal) {
                        WidgetValue(value: text.value, unit: text.unit, style: space.isCompact ? .footnote : .title)
                        WidgetValue(value: text.value, unit: text.unit, style: .footnote)
                        WidgetValue(value: SystemFormat.whole(fraction * 100), unit: "%", style: .footnote)
                    }
                }
                .frame(maxWidth: .infinity)
                detail(state).frame(maxWidth: .infinity)
            }
        }
        .widgetInsets()
        .contentShape(Rectangle())
        .modifier(CPUDetailsOnTap(context: context, enabled: metric == .cpu))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metric.name)
        .accessibilityValue(Text(verbatim: "\(text.value) \(text.unit)"))
        .accessibilityIdentifier("system-gauge-\(metric.rawValue)")
    }

    private func ring(_ fraction: Double, color: Color, @ViewBuilder value: () -> some View) -> some View {
        Gauge(value: fraction) { EmptyView() } currentValueLabel: {
            value().monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
        }
        .gaugeStyle(RingGaugeStyle(tint: color))
        .frame(maxWidth: 190, maxHeight: 190)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func detail(_ state: AgentState?) -> some View {
        let detail = metric.detail(in: state)
        if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
    }
}

/// Chart (`chart`): the last 90 seconds of one or more series. Several series share the header line as their legend.
struct ChartWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let option = SystemMetric.chartOption(context.options["metrics"])
        let metrics = option.metrics
        let state = context.session.state
        let single = metrics.count == 1 ? metrics[0] : nil
        VStack(alignment: .leading, spacing: space.isCompact ? 4 : 8) {
            if let single {
                singleHeader(single, state: state)
            } else {
                legend(metrics, state: state)
            }
            chart(metrics, state: state).frame(maxHeight: .infinity)
            if !option.unknown.isEmpty {
                Text(L("Not shown: \(option.unknown.joined(separator: ", "))"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .widgetInsets()
        .contentShape(Rectangle())
        .modifier(CPUDetailsOnTap(context: context, enabled: metrics.contains(.cpu)))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("system-chart")
    }

    @ViewBuilder
    private func singleHeader(_ metric: SystemMetric, state: AgentState?) -> some View {
        let text = metric.text(in: state)
        WidgetHeader(title: metric.name, symbol: metric.symbol, tint: metric.tint, note: metric.title(in: state) ?? "")
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            WidgetValue(value: text.value, unit: text.unit, style: space.isCompact ? .title3 : .title)
            let detail = metric.detail(in: state)
            if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
        }
    }

    /// Several series: what they are, each with its value and color. Download with upload is "Network", with the last ping.
    @ViewBuilder
    private func legend(_ metrics: [SystemMetric], state: AgentState?) -> some View {
        if metrics.allSatisfy({ $0 == .down || $0 == .up }) {
            WidgetHeader(title: SystemMetric.net.title, symbol: SystemMetric.net.symbol, tint: SystemMetric.net.tint, note: ping(state))
            HStack(spacing: 14) {
                ForEach(metrics, id: \.self) { metric in
                    let text = metric.text(in: state)
                    HStack(spacing: 4) {
                        Image(systemName: metric == .down ? "arrow.down" : "arrow.up")
                            .fontWeight(.bold)
                            .foregroundStyle(metric.tint)
                            .accessibilityLabel(metric.name)
                        Text(verbatim: "\(text.value) \(text.unit)").fontWeight(.semibold).monospacedDigit()
                    }
                }
            }
            .font(space.isCompact ? .footnote : .subheadline)
            .lineLimit(1)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { legendItems(metrics, state: state) }
                if space.isCompact {
                    // The chart needs the height: names without their values.
                    HStack(spacing: 14) { legendItems(metrics, state: nil) }
                } else {
                    VStack(alignment: .leading, spacing: 1) { legendItems(metrics, state: state) }
                }
            }
            .font(.footnote)
        }
    }

    private func ping(_ state: AgentState?) -> String {
        guard let ping = state?.readings.ping else { return "" }
        return L("Ping \(ping.ms.map { "\(Int($0.rounded())) ms" } ?? "—") · loss \(SystemFormat.whole(ping.lossPct ?? 0))%")
    }

    @ViewBuilder
    private func legendItems(_ metrics: [SystemMetric], state: AgentState?) -> some View {
        ForEach(metrics, id: \.self) { metric in
            let text = metric.text(in: state)
            HStack(spacing: 5) {
                Circle().fill(metric.tint).frame(width: 8, height: 8)
                Text(metric.title).fontWeight(.semibold)
                if state != nil {
                    Text(verbatim: text.unit == "%" ? "\(text.value)%" : "\(text.value) \(text.unit)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
        }
    }

    /// One series: its own scale. Several: each drawn against its own maximum (0–100 % of it), like the stock panel.
    private func chart(_ metrics: [SystemMetric], state: AgentState?) -> some View {
        let history = context.session.history
        let single = metrics.count == 1 ? metrics[0] : nil
        return TrendChart(lines: metrics.map { $0.trendLine(in: state, history: history) },
                          axisLabel: single.map { metric in { metric.axisLabel($0, in: state) } })
    }
}

extension SystemMetric {
    /// The last 90 samples of this metric, for a `TrendChart`.
    func trendLine(in state: AgentState?, history: MetricsHistory) -> TrendLine {
        TrendLine(id: rawValue,
                  points: history.series(self, last: 90).map { TrendLine.Point(date: $0.date, value: $0.value) },
                  maximum: maximum(in: state, history: history.scaleValues(self, last: 90)), tint: tint)
    }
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
                                MeterBar(fraction: (core.load ?? 0) / 100, tint: SystemMetric.cpu.tint)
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
