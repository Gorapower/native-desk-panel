import DeskPanelKit
import SwiftUI

/// One level in a list of them (`MeterRow`).
struct SystemMeter: Identifiable {
    let id: String
    let title: String
    /// The name where the row is one line.
    var shortTitle: String?
    var value = ""
    /// Nil for a plain fact ("Core 800 MHz").
    var fraction: Double?
    var tint: Color = .gray
}

/// Levels one under the other, always whole rows; the rest by scrolling.
struct SystemMeterList: View {
    let meters: [SystemMeter]
    @Environment(\.widgetSpace) private var space

    var body: some View {
        // One line each when they would not all fit with the bar under the name (three rows on an iPhone).
        let oneLine = space.isCompact || space.isWide && space.size.height < 52 + CGFloat(meters.count) * 36
        WidgetRows(data: meters, spacing: oneLine ? 6 : 12, scrolls: true) { meter in
            MeterRow(title: oneLine ? meter.shortTitle ?? meter.title : meter.title, value: meter.value,
                     fraction: meter.fraction, tint: meter.tint, oneLine: oneLine)
        }
    }
}

/// Memory & disks (`meters`): RAM, swap, the chosen GPU's memory and every disk, with the computer's uptime.
struct MetersWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let pc = context.session.state?.pc
        VStack(alignment: .leading, spacing: space.isCompact ? 6 : 12) {
            WidgetHeader(title: L("Memory"), symbol: SystemMetric.ram.symbol, tint: SystemMetric.ram.tint,
                         note: pc?.uptimeSec.map { SystemFormat.uptime(seconds: $0) } ?? "") { gpuPicker(pc) }
            if let pc {
                SystemMeterList(meters: meters(pc))
            } else {
                WidgetMessage(text: L("Waiting for the computer's first sample…"), isLoading: true)
            }
        }
        .widgetInsets()
        .accessibilityIdentifier("system-meters")
    }

    private func meters(_ pc: PCSnapshot) -> [SystemMeter] {
        var all: [SystemMeter] = []
        if let used = pc.ramUsedGb, let total = pc.ramTotalGb, total > 0 {
            all.append(SystemMeter(id: "ram", title: "RAM", value: "\(SystemFormat.oneDecimal(used)) / \(SystemFormat.whole(total)) GB",
                                   fraction: used / total, tint: SystemMetric.ram.tint))
        }
        if let total = pc.swapTotalGb, total > 0 {
            let used = pc.swapUsedGb ?? 0
            all.append(SystemMeter(id: "swap", title: L("Swap"),
                                   value: "\(SystemFormat.swapGigabytes(used)) / \(SystemFormat.swapGigabytes(total)) GB",
                                   fraction: used / total, tint: SystemMetric.swap.tint))
        }
        let gpus = pc.allGPUs
        if let index = selectedGPU(gpus), let mem = GPUMemory(gpus[index]) {
            // One line has no room for the card's name; with several cards the picker above names them.
            let kind = mem.kind == .vram ? "VRAM" : "GPU"
            all.append(SystemMeter(id: "gpu", title: "\(kind) · \(SystemFormat.shortGPU(gpus[index].name))", shortTitle: kind,
                                   value: mem.text, fraction: mem.fraction, tint: SystemMetric.vram.tint))
        }
        for disk in pc.disks ?? [] {
            all.append(SystemMeter(id: "disk-\(disk.id)", title: disk.name == "/" ? L("Disk") : disk.name,
                                   value: "\(Int((disk.fraction * 100).rounded()))%", fraction: disk.fraction, tint: .gray))
        }
        return all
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
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                    .padding(8)
                    .contentShape(Rectangle())
            }
            .padding(-8)
            .accessibilityLabel("GPU memory card")
        }
    }
}

/// GPU details (`gpu`): one graphics card in depth. Only the readings the computer sends are shown.
struct GPUDetailsWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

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
                VStack(alignment: .leading, spacing: 6) {
                    WidgetHeader(title: "GPU", symbol: SystemMetric.gpu.symbol, tint: SystemMetric.gpu.tint)
                    if state == nil {
                        WidgetMessage(text: L("Waiting…"), isLoading: true)
                    } else {
                        WidgetMessage(text: adapter > 0 ? L("No second GPU") : L("No GPU data"), symbol: SystemMetric.gpu.symbol)
                    }
                }
            }
        }
        .widgetInsets()
        .accessibilityIdentifier("system-gpu")
    }

    private func details(_ g: GPUInfo) -> some View {
        VStack(alignment: .leading, spacing: space.isCompact ? 2 : 10) {
            WidgetHeader(title: SystemFormat.gpuVendor(g.vendor) + (g.integrated == true ? " · iGPU" : ""),
                         symbol: SystemMetric.gpu.symbol, tint: SystemMetric.gpu.tint, note: SystemFormat.shortGPU(g.name))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                WidgetValue(value: g.util.map { SystemFormat.whole($0) } ?? SystemFormat.missing, unit: L("% load"),
                            style: space.isCompact ? .title3 : .title)
                Spacer(minLength: 0)
                temperatures(g).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            // Room for the clocks and the fan under the levels, else they follow in the list.
            let showsFacts = space.size.height > 220
            SystemMeterList(meters: meters(g) + (showsFacts ? [] : facts(g).map { SystemMeter(id: $0, title: $0) }))
            if showsFacts {
                Text(facts(g).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Every temperature where they fit, else the main one; the list has the others (`facts`).
    private func temperatures(_ g: GPUInfo) -> some View {
        let main = g.temp.map { "\(SystemFormat.whole($0))°C" }
        return ViewThatFits(in: .horizontal) {
            Text(([main].compactMap { $0 } + sensors(g)).joined(separator: " · "))
            Text(main ?? "")
        }
    }

    private func sensors(_ g: GPUInfo) -> [String] {
        [g.hotSpot.map { L("hot spot \(SystemFormat.whole($0))°") },
         g.memTemp.map { L("memory \(SystemFormat.whole($0))°") }].compactMap { $0 }
    }

    private func meters(_ g: GPUInfo) -> [SystemMeter] {
        var all: [SystemMeter] = []
        if let mem = GPUMemory(g) {
            all.append(SystemMeter(id: "memory", title: mem.label, value: mem.text, fraction: mem.fraction, tint: SystemMetric.vram.tint))
        }
        if g.integrated != true, let total = g.sharedTotal, total > 0, let used = g.sharedUsed {
            all.append(SystemMeter(id: "shared", title: L("Shared memory"), value: "\(SystemFormat.oneDecimal(used)) GB",
                                   fraction: used / total, tint: .gray))
        }
        if let power = g.power {
            let limit = g.powerLimit ?? 0
            all.append(SystemMeter(id: "power", title: L("Power"),
                                   value: limit > 0 ? "\(SystemFormat.whole(power)) / \(SystemFormat.whole(limit)) W" : "\(SystemFormat.whole(power)) W",
                                   fraction: limit > 0 ? power / limit : (g.powerPct ?? 0) / 100, tint: SystemMetric.gpupower.tint))
        } else if let pct = g.powerPct {
            all.append(SystemMeter(id: "power", title: L("Power"), value: L("\(SystemFormat.whole(pct))% of limit"),
                                   fraction: pct / 100, tint: SystemMetric.gpupower.tint))
        }
        let hottest = max(g.temp ?? -1, g.hotSpot ?? -1)
        if hottest >= 0 {
            let top = g.tempMax ?? (g.hotSpot != nil ? 110 : 100)
            // Green until it is close to the limit: a red bar on a cool card reads as an alarm.
            all.append(SystemMeter(id: "temperature", title: L("Temperature"),
                                   value: "\(SystemFormat.whole(hottest)) / \(SystemFormat.whole(top))°C", fraction: hottest / top,
                                   tint: hottest >= top - 5 ? .red : hottest >= top - 15 ? .orange : .green))
        }
        return all
    }

    private func facts(_ g: GPUInfo) -> [String] {
        let fan: String? = {
            if let f = g.fan { return L("Fan \(SystemFormat.whole(f))%") + (g.fanRpm.map { " · \(SystemFormat.whole($0)) rpm" } ?? "") }
            return g.fanRpm.map { L("Fan \(SystemFormat.whole($0)) rpm") }
        }()
        return (space.isCompact ? sensors(g) : [])
            + [g.clock.map { L("Core \(SystemFormat.whole($0)) MHz") }, g.memClock.map { L("Memory \(SystemFormat.whole($0)) MHz") },
               fan, g.driver.map { L("Driver \($0)") }, SystemFormat.gpuSource(g.source)].compactMap { $0 }
    }
}
