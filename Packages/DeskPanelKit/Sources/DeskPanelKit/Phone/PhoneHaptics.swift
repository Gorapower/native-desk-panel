// Behavior reproduced from PhoneBox `android/app/src/main/java/net/oxog/phonebox/deskpanel/MainActivity.kt`
// (haptic: a 14 ms tick; buzz: a wait,vibrate,… pattern) and `www/main.js` (haptic, buzz: quiet at night and with
// `display.vibrate` off). Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// What the device can play. The app's implementation uses `UIImpactFeedbackGenerator` and Core Haptics.
@MainActor
public protocol HapticHardware: AnyObject {
    /// Core Haptics' `supportsHaptics`: false on iPad and in the Simulator.
    var supportsHaptics: Bool { get }
    func playTick()
    func play(_ pattern: VibrationPattern)
}

/// The phone's haptics (PH-4): the tap tick of the panel's buttons and notification vibration patterns. Every call
/// is a no-op where the hardware has no vibration motor (iPad, EX-13), so callers never check the device.
@MainActor
public final class PhoneHaptics {
    private let hardware: any HapticHardware

    public init(hardware: any HapticHardware) {
        self.hardware = hardware
    }

    public var isAvailable: Bool { hardware.supportsHaptics }

    /// A button tick.
    public func tap() {
        guard hardware.supportsHaptics else { return }
        hardware.playTick()
    }

    /// A notification pattern (`buzz`), kept quiet on the night screen and when the computer's `display.vibrate` is
    /// off.
    public func buzz(_ pattern: VibrationPattern, night: Bool = false, vibrate: Bool = true) {
        guard hardware.supportsHaptics, vibrate, !night else { return }
        hardware.play(pattern)
    }

    /// A pattern written as Android does ("0,70,110,70"); ignored when it holds no pulse.
    public func buzz(_ pattern: String, night: Bool = false, vibrate: Bool = true) {
        guard let parsed = VibrationPattern(pattern) else { return }
        buzz(parsed, night: night, vibrate: vibrate)
    }
}
