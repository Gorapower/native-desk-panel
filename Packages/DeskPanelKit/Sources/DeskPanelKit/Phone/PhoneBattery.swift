// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (reportBattery), `www/widgets/pc.js`
// (the battery and chargecare widgets) and `agent/PhoneBox.Agent/ChargeGuard.cs`, `Program.cs` (POST /api/phone/battery).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// The phone's battery as iOS reports it. iOS has no battery temperature, charger type or USB data state (EX-11).
public struct BatteryReading: Equatable, Sendable {
    /// 0…100.
    public var level: Int
    /// Charging or full on a charger.
    public var plugged: Bool

    public init(level: Int, plugged: Bool) {
        self.level = min(100, max(0, level))
        self.plugged = plugged
    }

    /// From `UIDevice.batteryLevel` (0…1, or -1 when unknown) and whether the state is charging or full. Nil while the
    /// level is unknown (battery monitoring off, the Simulator): nothing is reported then, like upstream's `level < 0`.
    public init?(fraction: Float, plugged: Bool) {
        guard fraction >= 0, fraction <= 1 else { return nil }
        self.init(level: Int((fraction * 100).rounded()), plugged: plugged)
    }
}

/// The panel's size in points, for the computer's layout editor (`viewWidth`, `viewHeight`).
public struct PanelViewport: Equatable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

public enum BatteryReport {
    /// How often the phone reports: the agent's charge guard switches the power back on after 10 minutes without one.
    public static let interval: TimeInterval = 30
    /// The first report after the host connects.
    public static let firstDelay: TimeInterval = 5
    /// A size change is reported once it settles.
    public static let resizeDelay: TimeInterval = 0.3

    /// `POST /api/phone/battery?level=&plugged=` with the panel size when known. `temp`, `source` and `usb` are left
    /// out: iOS cannot read them, and the agent's charge decision does not use them.
    public static func path(_ reading: BatteryReading, viewport: PanelViewport?) -> String {
        var path = "/api/phone/battery?level=\(reading.level)&plugged=\(reading.plugged)"
        if let viewport { path += "&viewWidth=\(viewport.width)&viewHeight=\(viewport.height)" }
        return path
    }
}

/// `config.charge`: the agent's battery care band (Settings › General › Battery care).
public struct ChargeSettings: Equatable, Sendable {
    /// The agent switches the power itself (smart plug or shortcuts).
    public var enabled: Bool
    /// Show reminders on the phone instead (only while `enabled` is off).
    public var reminders: Bool
    public var reminderAutoDismiss: Bool
    public var min: Int
    public var max: Int

    public init(enabled: Bool = false, reminders: Bool = false, reminderAutoDismiss: Bool = false, min: Int = 50, max: Int = 80) {
        self.enabled = enabled
        self.reminders = reminders
        self.reminderAutoDismiss = reminderAutoDismiss
        self.min = min
        self.max = max
    }

    /// From a config's `charge` object; the agent's defaults (50 and 80) when missing.
    public init(_ value: JSONValue?) {
        self.init(enabled: value?["enabled"]?.boolValue == true,
                  reminders: value?["reminders"]?.boolValue == true,
                  reminderAutoDismiss: value?["reminderAutoDismiss"]?.boolValue == true,
                  min: value?["min"]?.doubleValue.map { Int($0) } ?? 50,
                  max: value?["max"]?.doubleValue.map { Int($0) } ?? 80)
    }
}

/// How the battery widgets color the level.
public enum BatteryTone: Equatable, Sendable {
    case charging, low, warning, fair, normal, over

    /// The Phone battery dial: green while charging, red at 20 % or less, amber to 40 %, else lime.
    public static func dial(_ reading: BatteryReading) -> BatteryTone {
        reading.plugged ? .charging : reading.level <= 20 ? .low : reading.level <= 40 ? .warning : .fair
    }

    /// Battery care: red at 20 % or less, amber above the band while care is on, green while charging, else neutral.
    public static func care(_ reading: BatteryReading, settings: ChargeSettings) -> BatteryTone {
        if reading.level <= 20 { return .low }
        if settings.enabled && reading.level > settings.max { return .over }
        return reading.plugged ? .charging : .normal
    }
}

public enum ChargeCareText {
    /// The line under the Battery care ring.
    public static func line(_ reading: BatteryReading, settings: ChargeSettings) -> String {
        guard settings.enabled else { return L("Battery care is off") }
        if reading.plugged {
            return L("Charges up to \(settings.max)%") + (reading.level >= settings.max ? " · " + L("power off soon") : "")
        }
        return L("Charges again at \(settings.min)%")
    }
}
