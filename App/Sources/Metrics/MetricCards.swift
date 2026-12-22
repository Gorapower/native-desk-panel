import DeskPanelKit
import SwiftUI

/// CPU, GPU, memory, network and disks as cards, built from the widget parts. One column on iPhone, two or three on
/// iPad; cards beside each other are equally tall.
struct MetricsGrid: View {
    let pc: PCSnapshot
    let history: MetricsHistory

    var body: some View {
        EvenGrid(minimum: 290, fillsLastRow: true) {
            CPUCard(pc: pc, points: history.points)
            ForEach(Array(pc.allGPUs.enumerated()), id: \.offset) { index, gpu in
                GPUCard(gpu: gpu, points: index == 0 ? history.points : [])
            }
            MemoryCard(pc: pc, points: history.points)
            NetworkCard(pc: pc, points: history.points)
            if let disks = pc.disks, !disks.isEmpty {
                DisksCard(disks: disks)
            }
        }
    }
}

struct MetricCard<Content: View>: View {
    let metric: OverviewMetric
    var title: String?
    /// What the numbers belong to: the processor or graphics card.
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(title: title ?? metric.title, symbol: metric.systemImage, tint: metric.tint, note: note ?? "")
            content
        }
        .widgetInsets()
        .widgetCard()
        .accessibilityElement(children: .combine)
    }
}

/// The main number with what belongs to it beside it, or under it where the line is too short.
private struct Reading: View {
    let value: String
    var detail: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) { parts }
            VStack(alignment: .leading, spacing: 0) { parts }
        }
    }

    @ViewBuilder private var parts: some View {
        WidgetValue(value: value, style: .title)
        if let detail {
            Text(verbatim: detail).font(.subheadline).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// The recent history with its scale; takes the height the cards beside this one need.
private struct HistoryChart: View {
    let lines: [TrendLine]
    let label: (Double) -> String

    var body: some View {
        TrendChart(lines: lines, axisLabel: label).frame(minHeight: 88, idealHeight: 88, maxHeight: .infinity)
    }
}

struct CPUCard: View {
    let pc: PCSnapshot
    let points: [MetricPoint]

    var body: some View {
        MetricCard(metric: .cpu, note: pc.cpuName) {
            Reading(value: pc.cpu.map(Format.percent) ?? "–", detail: Format.facts(temperature: pc.cpuTemp, power: pc.cpuPower))
            HistoryChart(lines: [.percent(\.cpu, in: points, tint: OverviewMetric.cpu.tint)], label: Format.percent)
        }
        .accessibilityIdentifier("card-cpu")
    }
}

struct GPUCard: View {
    let gpu: GPUInfo
    let points: [MetricPoint]

    var body: some View {
        MetricCard(metric: .gpu, note: gpu.name) {
            Reading(value: gpu.util.map(Format.percent) ?? "–", detail: Format.facts(temperature: gpu.temp, power: gpu.power))
            if !points.isEmpty {
                HistoryChart(lines: [.percent(\.gpu, in: points, tint: OverviewMetric.gpu.tint)], label: Format.percent)
            }
            if let fraction = gpu.vramFraction, let used = gpu.vramUsed, let total = gpu.vramTotal {
                MeterRow(title: "VRAM", value: L("\(Format.gigabytes(used)) of \(Format.gigabytes(total))"),
                         fraction: fraction, tint: OverviewMetric.gpu.tint, oneLine: false)
                    .padding(.top, 4)
            }
        }
        .accessibilityIdentifier("card-gpu")
    }
}

struct MemoryCard: View {
    let pc: PCSnapshot
    let points: [MetricPoint]

    var body: some View {
        MetricCard(metric: .memory) {
            Reading(value: pc.memoryFraction.map { Format.percent($0 * 100) } ?? "–", detail: usage)
            HistoryChart(lines: [.percent(\.memory, in: points, tint: OverviewMetric.memory.tint)], label: Format.percent)
            if let used = pc.swapUsedGb, let total = pc.swapTotalGb, total > 0 {
                MeterRow(title: L("Swap"), value: L("\(Format.gigabytes(used)) of \(Format.gigabytes(total))"),
                         fraction: used / total, tint: .mint, oneLine: false)
            }
        }
        .accessibilityIdentifier("card-memory")
    }

    private var usage: String? {
        guard let used = pc.ramUsedGb, let total = pc.ramTotalGb else { return nil }
        return L("\(Format.gigabytes(used)) of \(Format.gigabytes(total))")
    }
}

struct NetworkCard: View {
    let pc: PCSnapshot
    let points: [MetricPoint]

    var body: some View {
        let lines = TrendLine.network(points)
        MetricCard(metric: .network) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) { rates }
                VStack(alignment: .leading, spacing: 8) { rates }
            }
            // Both lines share one scale, so its top belongs to either.
            HistoryChart(lines: lines) { Format.rate($0 * (lines.first?.maximum ?? 0)) }
        }
        .accessibilityIdentifier("card-network")
    }

    @ViewBuilder private var rates: some View {
        rate(L("Down"), pc.netDownBps, symbol: "arrow.down", tint: .green)
        rate(L("Up"), pc.netUpBps, symbol: "arrow.up", tint: .orange)
    }

    private func rate(_ title: String, _ value: Double?, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetValue(value: value.map(Format.rate) ?? "–", style: .title3)
            HStack(spacing: 4) {
                Image(systemName: symbol).foregroundStyle(tint)
                Text(title).foregroundStyle(.secondary)
            }
            .font(.footnote)
        }
    }
}

struct DisksCard: View {
    let disks: [DiskInfo]

    var body: some View {
        MetricCard(metric: .disk, title: L("Disks")) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(disks) { disk in
                    MeterRow(title: disk.name, value: L("\(Format.gigabytes(disk.usedGb)) of \(Format.gigabytes(disk.totalGb))"),
                             fraction: disk.fraction, tint: disk.fraction > 0.9 ? .red : OverviewMetric.disk.tint, oneLine: false)
                }
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("card-disks")
    }
}
