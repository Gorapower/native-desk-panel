import DeskPanelKit
import SwiftUI

/// Memory & disks (`meters`): RAM, swap, the chosen GPU's memory and every disk, with the computer's uptime.
struct MetersWidget: View {
    let context: WidgetContext

    var body: some View {
        let pc = context.session.state?.pc
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SystemWidgetHeader(title: L("MEMORY"), trailing: pc?.uptimeSec.map { SystemFormat.uptime(seconds: $0) } ?? "",
                                   tint: SystemMetric.ram.tint)
                gpuPicker(pc)
            }
            if let pc {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 7) { rows(pc) }
                }
            } else {
                SystemWidgetNote(text: L("Waiting for the computer's first sample…"))
            }
        }
        .padding(10)
        .accessibilityIdentifier("system-meters")
    }

    @ViewBuilder
    private func rows(_ pc: PCSnapshot) -> some View {
        if let used = pc.ramUsedGb, let total = pc.ramTotalGb, total > 0 {
            SystemMeterRow(title: "RAM", value: "\(SystemFormat.oneDecimal(used)) / \(SystemFormat.whole(total)) GB",
                           fraction: used / total, tint: SystemMetric.ram.tint)
        }
        if let total = pc.swapTotalGb, total > 0 {
            let used = pc.swapUsedGb ?? 0
            SystemMeterRow(title: L("Swap"),
                           value: "\(SystemFormat.swapGigabytes(used)) / \(SystemFormat.swapGigabytes(total)) GB",
                           fraction: used / total, tint: SystemMetric.swap.tint)
        }
        let gpus = pc.allGPUs
        if let index = selectedGPU(gpus), let mem = GPUMemory(gpus[index]) {
            SystemMeterRow(title: "\(mem.kind == .vram ? "VRAM" : "GPU") · \(SystemFormat.shortGPU(gpus[index].name))",
                           value: mem.text, fraction: mem.fraction, tint: SystemMetric.vram.tint)
        }
        ForEach(pc.disks ?? []) { disk in
            SystemMeterRow(title: disk.name == "/" ? L("Disk") : disk.name, value: "\(Int((disk.fraction * 100).rounded()))%",
                           fraction: disk.fraction, tint: Color(.systemGray))
        }
    }

    // The GPU whose memory is shown: the one picked on this phone (by name, for this host only), else the first
    // dedicated card, else the first.
    private var pickKey: String { "system.meters.gpu.\(context.key.agentReference)" }

    private func selectedGPU(_ gpus: [GPUInfo]) -> Int? {
        guard !gpus.isEmpty else { return nil }
        if let name = context.localStore.value(String.self, for: pickKey), let i = gpus.firstIndex(where: { $0.name == name }) {
            return i
        }
        return gpus.firstIndex { $0.integrated != true } ?? 0
    }

    @ViewBuilder
    private func gpuPicker(_ pc: PCSnapshot?) -> some View {
        let gpus = pc?.allGPUs ?? []
        if gpus.count > 1 {
            Menu {
                ForEach(Array(gpus.enumerated()), id: \.offset) { index, gpu in
                    Button(SystemFormat.shortGPU(gpu.name)) { context.localStore.set(gpu.name, for: pickKey) }
                }
            } label: {
                Image(systemName: "rectangle.3.group").font(.caption)
            }
            .accessibilityLabel("GPU memory card")
        }
    }
}

/// GPU details (`gpu`): one graphics card in depth. Only the readings the computer sends are shown.
struct GPUDetailsWidget: View {
    let context: WidgetContext

    private var adapter: Int {
        let raw = context.options["adapter"]?.stringValue.flatMap(Int.init) ?? context.options["adapter"]?.doubleValue.map { Int($0) } ?? 0
        return min(max(raw, 0), 3)
    }

    var body: some View {
        let state = context.session.state
        let gpus = state?.pc?.allGPUs ?? []
        Group {
            if adapter < gpus.count {
                details(gpus[adapter])
            } else {
                VStack(alignment: .leading) {
                    SystemWidgetHeader(title: "GPU", tint: SystemMetric.gpu.tint)
                    SystemWidgetNote(text: state == nil ? L("Waiting…") : adapter > 0 ? L("No second GPU") : L("No GPU data"),
                                     symbol: "rectangle.3.group")
                }
            }
        }
        .padding(10)
        .accessibilityIdentifier("system-gpu")
    }

    private func details(_ g: GPUInfo) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SystemWidgetHeader(title: SystemFormat.gpuVendor(g.vendor) + (g.integrated == true ? " · iGPU" : ""),
                               trailing: SystemFormat.shortGPU(g.name), tint: SystemMetric.gpu.tint)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(g.util.map { SystemFormat.whole($0) } ?? SystemFormat.missing)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("% load").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(temperatures(g)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    meters(g)
                    chips(g)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func temperatures(_ g: GPUInfo) -> String {
        [g.temp.map { "\(SystemFormat.whole($0))°C" }, g.hotSpot.map { L("hot spot \(SystemFormat.whole($0))°") },
         g.memTemp.map { L("memory \(SystemFormat.whole($0))°") }].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private func meters(_ g: GPUInfo) -> some View {
        if let mem = GPUMemory(g) {
            SystemMeterRow(title: mem.label, value: mem.text, fraction: mem.fraction, tint: SystemMetric.vram.tint)
        }
        if g.integrated != true, let total = g.sharedTotal, total > 0, let used = g.sharedUsed {
            SystemMeterRow(title: L("Shared memory"), value: "\(SystemFormat.oneDecimal(used)) GB", fraction: used / total,
                           tint: Color(.systemGray))
        }
        if let power = g.power {
            let limit = g.powerLimit ?? 0
            SystemMeterRow(title: L("Power"),
                           value: limit > 0 ? "\(SystemFormat.whole(power)) / \(SystemFormat.whole(limit)) W" : "\(SystemFormat.whole(power)) W",
                           fraction: limit > 0 ? power / limit : (g.powerPct ?? 0) / 100, tint: SystemMetric.gpupower.tint)
        } else if let pct = g.powerPct {
            SystemMeterRow(title: L("Power"), value: L("\(SystemFormat.whole(pct))% of limit"), fraction: pct / 100,
                           tint: SystemMetric.gpupower.tint)
        }
        let hottest = max(g.temp ?? -1, g.hotSpot ?? -1)
        if hottest >= 0 {
            let top = g.tempMax ?? (g.hotSpot != nil ? 110 : 100)
            SystemMeterRow(title: L("Temperature"), value: "\(SystemFormat.whole(hottest)) / \(SystemFormat.whole(top))°C",
                           fraction: hottest / top,
                           tint: hottest >= top - 5 ? .red : hottest >= top - 15 ? .orange : SystemMetric.gputemp.tint.opacity(0.8))
        }
    }

    private func chips(_ g: GPUInfo) -> some View {
        let fan: String? = {
            if let f = g.fan { return L("Fan \(SystemFormat.whole(f))%") + (g.fanRpm.map { " · \(SystemFormat.whole($0)) rpm" } ?? "") }
            return g.fanRpm.map { L("Fan \(SystemFormat.whole($0)) rpm") }
        }()
        let items = [g.clock.map { L("Core \(SystemFormat.whole($0)) MHz") }, g.memClock.map { L("Memory \(SystemFormat.whole($0)) MHz") },
                     fan, g.driver.map { L("Driver \($0)") }, SystemFormat.gpuSource(g.source)].compactMap { $0 }
        return SystemChipFlow(items: items)
    }
}

/// Small rounded labels that wrap onto more lines.
struct SystemChipFlow: View {
    let items: [String]

    var body: some View {
        SystemFlowLayout(spacing: 4) {
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(.tertiarySystemFill), in: Capsule())
                    .lineLimit(1)
            }
        }
    }
}

/// Lays its children out left to right, wrapping when a row is full.
struct SystemFlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(widest, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
