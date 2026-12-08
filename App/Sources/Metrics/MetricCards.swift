import Charts
import DeskPanelKit
import SwiftUI

/// CPU, GPU, memory, disks and network as native cards. One column on iPhone, two or three on iPad.
struct MetricsGrid: View {
    let pc: PCSnapshot
    let history: MetricsHistory

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16, alignment: .top)], spacing: 16) {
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
    let title: String
    let systemImage: String
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct BigValue: View {
    let value: String
    let detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(value)
                .font(.system(size: 40, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// A 0–100 % line over the recent history.
struct PercentChart: View {
    let points: [MetricPoint]
    let value: KeyPath<MetricPoint, Double?>
    let tint: Color

    var body: some View {
        Chart {
            ForEach(points) { point in
                if let v = point[keyPath: value] {
                    AreaMark(x: .value("Time", point.date), y: .value("Percent", min(max(v, 0), 100)))
                        .foregroundStyle(tint.opacity(0.18))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", point.date), y: .value("Percent", min(max(v, 0), 100)))
                        .foregroundStyle(tint)
                        .interpolationMethod(.monotone)
                }
            }
        }
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { value in
                AxisGridLine()
                AxisValueLabel { if let v = value.as(Int.self) { Text(verbatim: "\(v)%") } }
            }
        }
        .chartXAxis(.hidden)
        .frame(height: 90)
        .accessibilityHidden(true)
    }
}

struct UsageBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule().fill(tint.gradient)
                    .frame(width: max(geo.size.width * fraction, fraction > 0 ? 6 : 0))
            }
        }
        .frame(height: 10)
        .animation(.easeInOut(duration: 0.4), value: fraction)
    }
}

struct CPUCard: View {
    let pc: PCSnapshot
    let points: [MetricPoint]

    var body: some View {
        MetricCard(title: L("CPU"), systemImage: "cpu", tint: .blue) {
            BigValue(value: pc.cpu.map(Format.percent) ?? "–", detail: detail)
            PercentChart(points: points, value: \.cpu, tint: .blue)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("card-cpu")
    }

    private var detail: String? {
        let parts = [pc.cpuTemp.map(Format.temperature), pc.cpuPower.map { "\(Int($0.rounded())) W" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct GPUCard: View {
    let gpu: GPUInfo
    let points: [MetricPoint]

    var body: some View {
        MetricCard(title: L("GPU"), systemImage: "rectangle.3.group", tint: .purple) {
            Text(gpu.name ?? L("Graphics"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            BigValue(value: gpu.util.map(Format.percent) ?? "–", detail: detail)
            if let fraction = gpu.vramFraction, let used = gpu.vramUsed, let total = gpu.vramTotal {
                VStack(alignment: .leading, spacing: 4) {
                    UsageBar(fraction: fraction, tint: .purple)
                    Text(L("VRAM \(Format.gigabytes(used)) of \(Format.gigabytes(total))"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !points.isEmpty {
                PercentChart(points: points, value: \.gpu, tint: .purple)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("card-gpu")
    }

    private var detail: String? {
        let parts = [gpu.temp.map(Format.temperature), gpu.power.map { "\(Int($0.rounded())) W" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct MemoryCard: View {
    let pc: PCSnapshot
    let points: [MetricPoint]

    var body: some View {
        MetricCard(title: L("Memory"), systemImage: "memorychip", tint: .teal) {
            BigValue(value: pc.memoryFraction.map { Format.percent($0 * 100) } ?? "–", detail: usage)
            if let fraction = pc.memoryFraction {
                UsageBar(fraction: fraction, tint: .teal)
            }
            if let used = pc.swapUsedGb, let total = pc.swapTotalGb, total > 0 {
                Text(L("Swap \(Format.gigabytes(used)) of \(Format.gigabytes(total))"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            PercentChart(points: points, value: \.memory, tint: .teal)
        }
        .accessibilityElement(children: .combine)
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
        MetricCard(title: L("Network"), systemImage: "arrow.up.arrow.down", tint: .orange) {
            HStack(spacing: 24) {
                rate(L("Down"), pc.netDownBps, systemImage: "arrow.down", tint: .orange)
                rate(L("Up"), pc.netUpBps, systemImage: "arrow.up", tint: .pink)
            }
            NetworkChart(points: points)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("card-network")
    }

    private func rate(_ title: String, _ value: Double?, systemImage: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(tint)
            Text(value.map(Format.rate) ?? "–")
                .font(.title2.weight(.semibold))
                .monospacedDigit()
        }
    }
}

struct NetworkChart: View {
    let points: [MetricPoint]

    var body: some View {
        Chart {
            ForEach(points) { point in
                if let down = point.netDownBps {
                    LineMark(x: .value("Time", point.date), y: .value("Rate", down), series: .value("Direction", "Down"))
                        .foregroundStyle(.orange)
                        .interpolationMethod(.monotone)
                }
                if let up = point.netUpBps {
                    LineMark(x: .value("Time", point.date), y: .value("Rate", up), series: .value("Direction", "Up"))
                        .foregroundStyle(.pink)
                        .interpolationMethod(.monotone)
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel { if let v = value.as(Double.self) { Text(Format.rate(v)) } }
            }
        }
        .chartXAxis(.hidden)
        .frame(height: 90)
        .accessibilityHidden(true)
    }
}

struct DisksCard: View {
    let disks: [DiskInfo]

    var body: some View {
        MetricCard(title: L("Disks"), systemImage: "internaldrive", tint: .indigo) {
            ForEach(disks) { disk in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(disk.name).font(.subheadline.weight(.medium))
                        Spacer()
                        Text(L("\(Format.gigabytes(disk.usedGb)) of \(Format.gigabytes(disk.totalGb))"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    UsageBar(fraction: disk.fraction, tint: disk.fraction > 0.9 ? .red : .indigo)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("card-disks")
    }
}
