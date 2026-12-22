import Foundation

enum Format {
    static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    static func gigabytes(_ value: Double) -> String {
        value >= 100 ? String(format: "%.0f GB", value) : String(format: "%.1f GB", value)
    }

    static func temperature(_ celsius: Double) -> String {
        "\(Int(celsius.rounded()))°C"
    }

    /// "61°C · 45 W": what a processor reports beside its load; nil when it reports neither.
    static func facts(temperature: Double?, power: Double?) -> String? {
        let parts = [temperature.map(Self.temperature), power.map { "\(Int($0.rounded())) W" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Bytes per second as a network rate: "1.2 MB/s".
    static func rate(_ bytesPerSecond: Double) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .decimal
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.zeroPadsFractionDigits = false
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: Int64(max(bytesPerSecond, 0))) + "/s"
    }

    static func uptime(_ seconds: Int64) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 86_400 ? [.day, .hour] : [.hour, .minute]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: TimeInterval(seconds)) ?? "\(seconds)s"
    }

    static func age(_ seconds: TimeInterval) -> String {
        let s = max(Int(seconds.rounded()), 0)
        if s < 60 { return "\(s) s" }
        if s < 3600 { return "\(s / 60) min" }
        return "\(s / 3600) h"
    }

    static func osName(_ os: String?) -> String? {
        switch os {
        case "windows": return "Windows"
        case "linux": return "Linux"
        case "macos": return "macOS"
        default: return os
        }
    }
}
