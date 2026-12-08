// Adapted from PhoneBox android/app/src/main/assets/www/main.js (`METRICS`, `metricText`, `gpuMem`).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// One value the Metric tile, Gauge and Chart widgets can show (`options.metric` / `options.metrics`).
public enum SystemMetric: String, CaseIterable, Sendable, Codable {
    case cpu, gpu, ram, swap, vram, net, down, up, ping, gputemp, hotspot, gpupower, gpuclock, cputemp, cpupower

    /// The short caption: "CPU", "GPU TEMP".
    public var label: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .ram: return "RAM"
        case .swap: return L("SWAP")
        case .vram: return "VRAM"
        case .net: return L("NETWORK")
        case .down: return L("DOWNLOAD")
        case .up: return L("UPLOAD")
        case .ping: return L("PING")
        case .gputemp: return L("GPU TEMP")
        case .hotspot: return L("HOT SPOT")
        case .gpupower: return L("GPU POWER")
        case .gpuclock: return L("GPU CLOCK")
        case .cputemp: return L("CPU TEMP")
        case .cpupower: return L("CPU POWER")
        }
    }

    /// The long name: "Processor", "GPU temperature".
    public var name: String {
        switch self {
        case .cpu: return L("Processor")
        case .gpu: return L("Graphics")
        case .ram: return L("Memory")
        case .swap: return L("Swap")
        case .vram: return L("Video memory")
        case .net: return L("Network")
        case .down: return L("Download")
        case .up: return L("Upload")
        case .ping: return L("Ping")
        case .gputemp: return L("GPU temperature")
        case .hotspot: return L("GPU hot spot")
        case .gpupower: return L("GPU power")
        case .gpuclock: return L("GPU clock")
        case .cputemp: return L("CPU temperature")
        case .cpupower: return L("CPU power")
        }
    }

    public var isRate: Bool { self == .net || self == .down || self == .up }

    /// The history series this metric draws: Network draws its download line.
    public var historySeries: SystemMetric { self == .net ? .down : self }

    /// Warning and critical thresholds in the metric's own unit (temperatures); others warn at 85 % and 95 % of the
    /// gauge.
    public var hot: (warn: Double, critical: Double)? {
        switch self {
        case .gputemp, .cputemp: return (75, 85)
        case .hotspot: return (90, 100)
        default: return nil
        }
    }

    /// The metric of a widget's `options.metric`; an unknown or missing one falls back to CPU, as on the stock panel.
    public static func option(_ value: JSONValue?) -> SystemMetric {
        value?.stringValue.flatMap(SystemMetric.init(rawValue:)) ?? .cpu
    }

    /// The Chart widget's `options.metrics`: the known series in order, CPU when none, and the names it does not know.
    public static func chartOption(_ value: JSONValue?) -> (metrics: [SystemMetric], unknown: [String]) {
        let requested = value?.arrayValue?.compactMap(\.stringValue) ?? []
        var metrics: [SystemMetric] = []
        var unknown: [String] = []
        for name in requested {
            if let metric = SystemMetric(rawValue: name) {
                if !metrics.contains(metric) { metrics.append(metric) }
            } else if !unknown.contains(name) {
                unknown.append(name)
            }
        }
        return (metrics.isEmpty ? [.cpu] : metrics, unknown)
    }

    // MARK: - Reading a state

    /// The raw value in its unit, or nil when the computer does not report it.
    public func value(in state: AgentState?) -> Double? {
        let pc = state?.pc
        let gpu = pc?.mainGPU
        switch self {
        case .cpu: return pc?.cpu
        case .gpu: return gpu?.util
        case .ram: return pc?.ramUsedGb
        case .swap: return pc?.swapTotalGb == nil ? nil : pc?.swapUsedGb
        case .vram: return GPUMemory(gpu).map { $0.fraction * 100 }
        case .net, .down: return pc?.netDownBps
        case .up: return pc?.netUpBps
        case .ping: return state?.readings.ping?.ms
        case .gputemp: return gpu?.temp
        case .hotspot: return gpu?.hotSpot
        case .gpupower: return gpu?.power ?? gpu?.powerPct
        case .gpuclock: return gpu?.clock
        case .cputemp: return pc?.cpuTemp
        case .cpupower: return pc?.cpuPower
        }
    }

    /// RAM and swap as a share of their total, percent.
    public func percent(in state: AgentState?) -> Double? {
        guard let pc = state?.pc else { return nil }
        switch self {
        case .ram:
            guard let used = pc.ramUsedGb, let total = pc.ramTotalGb, total > 0 else { return nil }
            return used / total * 100
        case .swap:
            guard let used = pc.swapUsedGb, let total = pc.swapTotalGb, total > 0 else { return nil }
            return used / total * 100
        default:
            return nil
        }
    }

    public func unit(in state: AgentState?) -> String {
        switch self {
        case .cpu, .gpu, .vram: return "%"
        case .ram, .swap: return "GB"
        case .ping: return "ms"
        case .gputemp, .hotspot, .cputemp: return "°C"
        case .gpupower: return state?.pc?.mainGPU?.power != nil ? "W" : "%"
        case .gpuclock: return "MHz"
        case .cpupower: return "W"
        case .net, .down, .up: return SystemFormat.rate(value(in: state)).unit
        }
    }

    /// The value as shown, with its unit: ("8.5", "GB"), ("—", "%").
    public func text(in state: AgentState?) -> (value: String, unit: String) {
        let v = value(in: state)
        if isRate { return SystemFormat.rate(v) }
        let u = unit(in: state)
        switch self {
        case .ram: return (SystemFormat.oneDecimal(v), u)
        case .swap: return (SystemFormat.swapGigabytes(v), u)
        default: return (SystemFormat.whole(v), u)
        }
    }

    /// The top of the scale. `history` are this metric's recent values, for the scales that follow them.
    public func maximum(in state: AgentState?, history: [Double] = []) -> Double {
        let peak = history.max() ?? 0
        switch self {
        case .cpu, .gpu, .vram, .gputemp, .cputemp: return 100
        case .ram: return max(state?.pc?.ramTotalGb ?? 1, 0.001)
        case .swap: return max(state?.pc?.swapTotalGb ?? 1, 0.001)
        case .net, .down, .up:
            let now = max(state?.pc?.netDownBps ?? 0, state?.pc?.netUpBps ?? 0)
            return max(1, peak, now) * 1.15
        case .ping: return max(50, peak) * 1.2
        case .hotspot: return 110
        case .gpupower:
            guard let gpu = state?.pc?.mainGPU, gpu.power != nil else { return 100 }
            return max(gpu.powerLimit ?? 0, peak, 50)
        case .gpuclock: return max(1000, peak) * 1.1
        case .cpupower: return max(peak, 50)
        }
    }

    /// How full the gauge is (0…1), or nil without a value.
    public func fraction(in state: AgentState?, history: [Double] = []) -> Double? {
        if let pct = percent(in: state) { return min(max(pct / 100, 0), 1) }
        guard let v = value(in: state) else { return nil }
        let top = maximum(in: state, history: history)
        return top > 0 ? min(max(v / top, 0), 1) : 0
    }

    public enum Level: Sendable, Equatable { case normal, warning, critical }

    /// Temperatures warn by degrees; the other gauges at 85 % and 95 % full.
    public func level(in state: AgentState?, history: [Double] = []) -> Level {
        if let hot {
            guard let v = value(in: state) else { return .normal }
            return v > hot.critical ? .critical : v > hot.warn ? .warning : .normal
        }
        guard let f = fraction(in: state, history: history) else { return .normal }
        return f >= 0.95 ? .critical : f >= 0.85 ? .warning : .normal
    }

    /// The line under the value: temperatures and power for CPU, used / total for memory, why a reading is missing.
    public func detail(in state: AgentState?) -> String {
        let pc = state?.pc
        let gpu = pc?.mainGPU
        let onWindows = state?.os == "windows"
        switch self {
        case .cpu:
            let parts = [pc?.cpuTemp.map { "\(SystemFormat.whole($0))°C" }, pc?.cpuPower.map { "\(SystemFormat.whole($0)) W" }]
                .compactMap { $0 }
            return parts.isEmpty ? SystemFormat.shortCPU(pc?.cpuName) : parts.joined(separator: " · ")
        case .gpu:
            guard let gpu else { return L("No GPU data") }
            let parts = [gpu.temp.map { "\(SystemFormat.whole($0))°C" }, Self.gpuPowerText(gpu)].compactMap { $0 }
            if !parts.isEmpty { return parts.joined(separator: " · ") }
            if let mem = GPUMemory(gpu) { return L("\(mem.text) memory") } // no sensors (Apple GPU)
            return SystemFormat.shortGPU(gpu.name)
        case .ram:
            guard let used = pc?.ramUsedGb, let total = pc?.ramTotalGb, total > 0 else { return "" }
            return "\(SystemFormat.oneDecimal(used)) / \(SystemFormat.whole(total)) GB"
        case .swap:
            guard let total = pc?.swapTotalGb else { return L("No swap") }
            return "\(SystemFormat.swapGigabytes(pc?.swapUsedGb)) / \(SystemFormat.swapGigabytes(total)) GB"
        case .vram:
            return GPUMemory(gpu)?.text ?? L("No GPU data")
        case .net:
            var text = "↑ " + SystemFormat.rateText(pc?.netUpBps)
            if let ms = state?.readings.ping?.ms { text += " · \(SystemFormat.whole(ms)) ms" }
            return text
        case .down, .up:
            return ""
        case .ping:
            guard let ping = state?.readings.ping else { return L("Not measured on this computer") }
            return L("avg \(ping.avgMs.map(SystemFormat.oneDecimal) ?? SystemFormat.missing) ms · loss \(SystemFormat.whole(ping.lossPct ?? 0))%")
        case .gputemp:
            guard let gpu else { return L("No GPU data") }
            let parts = [gpu.hotSpot.map { L("Hot spot \(SystemFormat.whole($0))°") },
                         gpu.fan.map { L("Fan \(SystemFormat.whole($0))%") } ?? gpu.fanRpm.map { L("Fan \(SystemFormat.whole($0)) rpm") },
                         gpu.clock.map { "\(SystemFormat.whole($0)) MHz" }].compactMap { $0 }
            if !parts.isEmpty { return parts.joined(separator: " · ") }
            return gpu.temp != nil ? L("Temperature") : Self.notReported(onWindows)
        case .hotspot:
            guard let gpu, gpu.hotSpot != nil else { return Self.notReported(onWindows) }
            return [gpu.temp.map { L("Edge \(SystemFormat.whole($0))°") }, gpu.memTemp.map { L("Memory \(SystemFormat.whole($0))°") }]
                .compactMap { $0 }.joined(separator: " · ")
        case .gpupower:
            guard let gpu, gpu.power != nil || gpu.powerPct != nil else { return L("No power data") }
            if gpu.power != nil, let limit = gpu.powerLimit, limit > 0 { return L("of \(SystemFormat.whole(limit)) W limit") }
            return gpu.power != nil ? SystemFormat.shortGPU(gpu.name) : L("of the power limit")
        case .gpuclock:
            if let memClock = gpu?.memClock { return L("Memory \(SystemFormat.whole(memClock)) MHz") }
            return gpu?.clock == nil ? L("No clock data") : ""
        case .cputemp:
            return pc?.cpuTemp == nil ? Self.notReported(onWindows) : SystemFormat.shortCPU(pc?.cpuName)
        case .cpupower:
            return pc?.cpuPower == nil ? (onWindows ? Self.notReported(true) : L("No power data")) : SystemFormat.shortCPU(pc?.cpuName)
        }
    }

    /// The full name of the part, for a chart's header: the CPU's or the GPU's model.
    public func title(in state: AgentState?) -> String? {
        switch self {
        case .cpu, .cputemp, .cpupower: return state?.pc?.cpuName
        case .gpu, .vram, .gputemp, .hotspot, .gpupower, .gpuclock: return state?.pc?.mainGPU?.name
        default: return nil
        }
    }

    /// A Windows computer reads these sensors through LibreHardwareMonitor; elsewhere the sensor is just not there.
    static func notReported(_ onWindows: Bool) -> String {
        onWindows ? L("Needs LibreHardwareMonitor") : L("Not reported by this computer")
    }

    /// Board power: watts when a sensor gives them, otherwise the share of the power limit Windows reports.
    public static func gpuPowerText(_ gpu: GPUInfo) -> String? {
        if let power = gpu.power { return "\(SystemFormat.whole(power)) W" }
        if let pct = gpu.powerPct { return L("\(SystemFormat.whole(pct))% power") }
        return nil
    }

    // MARK: - History

    /// This metric's value in one sample, for the charts (`MetricPoint.readings`).
    public static func readings(of state: AgentState) -> [SystemMetric: Double] {
        var values: [SystemMetric: Double] = [:]
        for metric in allCases where metric != .net {
            if let v = metric.value(in: state), v.isFinite { values[metric] = v }
        }
        return values
    }
}
