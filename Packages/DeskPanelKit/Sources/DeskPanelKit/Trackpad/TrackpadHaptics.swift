// Adapted from PhoneBox (https://github.com/ersinkoc/phonebox), android/app/src/main/assets/www/widgets/controls.js
// (`W.trackpad`: `patterns`, `feel`) and www/main.js (`buzz`: quiet at night and with `display.vibrate` off), agent
// 0.10.19. Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

extension TrackpadFeel {
    /// The stock panel's vibration for this feel (Android's wait,vibrate,… milliseconds): a tick for a click, two for
    /// a right click, a firmer press for a drag, a longer one for a gesture, a light tick per scroll notch. Only the
    /// vibrations get weaker or stronger with `strength`, not the pauses; nil when the pad's haptics are off.
    public func vibration(strength: Double) -> VibrationPattern? {
        guard strength > 0, strength.isFinite else { return nil }
        let stock: [Double]
        switch self {
        case .click: stock = [0, 14]
        case .rightClick: stock = [0, 14, 70, 14]
        case .drag: stock = [0, 30]
        case .swipe: stock = [0, 20, 45, 20]
        case .spread, .pinch: stock = [0, 45]
        case .scroll: stock = [0, 8]
        }
        let scaled = stock.enumerated().map { i, ms in i % 2 == 1 ? max(4, (ms * strength).rounded()) : ms }
        return VibrationPattern(scaled.map { String(Int($0)) }.joined(separator: ","))
    }
}

@MainActor
extension PhoneHaptics {
    /// A trackpad feel, played like every other vibration of the panel: quiet on the night screen and when the
    /// computer's `display.vibrate` is off (`settings`), and nothing where the device has no vibration motor.
    public func feel(_ kind: TrackpadFeel, strength: Double, settings: FeedbackSettings, night: Bool) {
        guard let pattern = kind.vibration(strength: strength) else { return }
        buzz(pattern, night: night, vibrate: settings.vibrate)
    }
}
