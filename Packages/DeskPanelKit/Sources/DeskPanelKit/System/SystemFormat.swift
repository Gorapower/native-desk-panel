// Adapted from PhoneBox android/app/src/main/assets/www/main.js (`fmtRate`, `r1`, `swapGb`, `fmtMem`, `shortCpu`, `shortGpu`, `gpuMem`).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// Number formats shared by the system widgets. Values come in the agent's units: percent, GB, °C, W, MHz, ms and
/// bytes per second.
public enum SystemFormat {
    public static let missing = "—"

    /// One decimal, without a trailing ".0": 8.5, 12, 0.3.
    public static func oneDecimal(_ value: Double?) -> String {
        guard let value, value.isFinite else { return missing }
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }

    /// Swap keeps hundredths below 1 GB, so 8 MiB of 32 MiB does not read "0 / 0 GB".
    public static func swapGigabytes(_ value: Double?) -> String {
        guard let value, value.isFinite else { return missing }
        if value < 1 {
            let rounded = (value * 100).rounded() / 100
            return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%g", rounded)
        }
        return oneDecimal(value)
    }

    public static func whole(_ value: Double?) -> String {
        guard let value, value.isFinite else { return missing }
        return String(Int(value.rounded()))
    }

    /// A network rate as value and unit: ("1.2", "MB/s"), ("640", "KB/s").
    public static func rate(_ bytesPerSecond: Double?) -> (value: String, unit: String) {
        guard let bps = bytesPerSecond, bps.isFinite else { return (missing, "") }
        if bps >= 1e9 { return (String(format: "%.1f", bps / 1e9), "GB/s") }
        if bps >= 1e6 { return (String(format: bps >= 1e8 ? "%.0f" : "%.1f", bps / 1e6), "MB/s") }
        if bps >= 1e3 { return (String(format: "%.0f", bps / 1e3), "KB/s") }
        return (String(Int(bps.rounded())), "B/s")
    }

    public static func rateText(_ bytesPerSecond: Double?) -> String {
        let r = rate(bytesPerSecond)
        return r.unit.isEmpty ? r.value : "\(r.value) \(r.unit)"
    }

    /// Process memory: "512 MB", "1.4 GB".
    public static func memory(megabytes: Double) -> String {
        megabytes >= 1024 ? String(format: "%.1f GB", megabytes / 1024) : "\(Int(megabytes.rounded())) MB"
    }

    /// "Up 3 d 5 h", "Up 4 h 12 min", "Up 9 min".
    public static func uptime(seconds: Int64) -> String {
        let s = max(seconds, 0)
        let days = s / 86_400, hours = (s % 86_400) / 3600, minutes = (s % 3600) / 60
        if days > 0 { return L("Up \(days) d \(hours) h") }
        if hours > 0 { return L("Up \(hours) h \(minutes) min") }
        return L("Up \(minutes) min")
    }

    /// The CPU's name without the maker and past its fourth word: "Ryzen 5 3600 6-Core".
    public static func shortCPU(_ name: String?) -> String {
        var n = name ?? ""
        for prefix in ["AMD ", "Intel(R) "] where n.hasPrefix(prefix) { n.removeFirst(prefix.count) }
        return n.split(separator: " ").prefix(4).joined(separator: " ")
    }

    /// The GPU's name without the maker and trademark marks: "GeForce RTX 4070".
    public static func shortGPU(_ name: String?) -> String {
        var n = name ?? "GPU"
        for prefix in ["NVIDIA ", "AMD ", "Intel(R) "] where n.uppercased().hasPrefix(prefix.uppercased()) {
            n.removeFirst(prefix.count)
        }
        n = n.replacingOccurrences(of: "(TM)", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "(R)", with: "", options: .caseInsensitive)
        return n.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public static func gpuVendor(_ vendor: String?) -> String {
        switch vendor {
        case "nvidia": return "NVIDIA"
        case "amd": return "AMD"
        case "intel": return "Intel"
        case "apple": return "Apple"
        case "qualcomm": return "Qualcomm"
        default: return "GPU"
        }
    }

    public static func gpuSource(_ source: String?) -> String? {
        guard let source, !source.isEmpty else { return nil }
        let names = ["nvidia-smi": "nvidia-smi", "lhm": "LibreHardwareMonitor", "windows": "Windows", "sysfs": "sysfs",
                     "ioreg": "ioreg"]
        return source.split(separator: "+").map { names[String($0)] ?? String($0) }.joined(separator: " + ")
    }
}

/// The memory a GPU works with. A graphics card: its own VRAM. An integrated GPU has only a small carve-out and lives on
/// shared system memory, so dedicated + shared is what counts.
public struct GPUMemory: Equatable, Sendable {
    public enum Kind: Sendable { case vram, shared }
    public var kind: Kind
    public var used: Double
    public var total: Double

    public var label: String { kind == .vram ? "VRAM" : L("GPU memory") }
    public var fraction: Double { total > 0 ? min(max(used / total, 0), 1) : 0 }
    public var text: String { "\(SystemFormat.oneDecimal(used)) / \(SystemFormat.whole(total)) GB" }

    public init?(_ gpu: GPUInfo?) {
        guard let gpu else { return nil }
        if gpu.integrated == true, let sharedTotal = gpu.sharedTotal, sharedTotal > 0 {
            kind = .shared
            used = (gpu.vramUsed ?? 0) + (gpu.sharedUsed ?? 0)
            total = (gpu.vramTotal ?? 0) + sharedTotal
            return
        }
        guard let vramTotal = gpu.vramTotal, vramTotal > 0 else { return nil }
        kind = .vram
        used = gpu.vramUsed ?? 0
        total = vramTotal
    }
}

extension PCSnapshot {
    /// The main GPU: `gpu` (the agent's pick), else the first of `gpus`.
    public var mainGPU: GPUInfo? { gpu ?? gpus?.first }
}
