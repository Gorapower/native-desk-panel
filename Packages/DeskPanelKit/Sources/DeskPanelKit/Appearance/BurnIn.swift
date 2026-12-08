// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (OLED burn-in protection: SHIFT,
// NIGHT_SHIFT, applyBurnIn, undim, wakeFromDim).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// Pixel shift (DS-11): every 2 minutes the panel steps along a small loop, at most 2 points from its place, and the
/// night clock, the most static thing on screen, drifts further (a share of the screen's shorter side).
public enum PixelShift {
    public static let period: TimeInterval = 120
    /// Points.
    public static let panelSteps: [(x: Double, y: Double)] = [
        (0, 0), (1, 0), (2, 1), (1, 2), (0, 2), (-1, 1), (-2, 0), (-1, -1), (0, -2), (1, -1),
    ]
    /// Hundredths of the screen's shorter side.
    public static let nightSteps: [(x: Double, y: Double)] = [
        (0, 0), (4, -3), (-4, 3), (3, 4), (-4, -2), (2, -4), (-2, 2), (4, 1), (-3, -4), (1, 3),
    ]

    /// The step at `date`, or nil when pixel shift is off. The same wall clock gives the same step on every panel.
    public static func step(enabled: Bool, at date: Date) -> Int? {
        guard enabled else { return nil }
        let n = Int((date.timeIntervalSince1970 / period).rounded(.down))
        let count = panelSteps.count
        return ((n % count) + count) % count
    }

    /// The panel's offset in points.
    public static func panelOffset(enabled: Bool, at date: Date) -> (x: Double, y: Double) {
        step(enabled: enabled, at: date).map { panelSteps[$0] } ?? (0, 0)
    }

    /// The night clock's offset in points on a screen whose shorter side is `shortSide` points.
    public static func nightOffset(enabled: Bool, shortSide: Double, at date: Date) -> (x: Double, y: Double) {
        guard let s = step(enabled: enabled, at: date) else { return (0, 0) }
        return (nightSteps[s].x * shortSide / 100, nightSteps[s].y * shortSide / 100)
    }
}

/// Idle dim (DS-11): after `display.idleDimMin` minutes without a touch, page switch, notification or prompt, a dark
/// layer covers the panel. The touch that lifts it does nothing else. Never while the night screen or a prompt shows.
public struct IdleDim: Equatable, Sendable {
    /// How dark the layer is.
    public static let shade: Double = 0.7

    public private(set) var isDimmed = false
    /// The last thing the user should see (a notification, a prompt, the panel coming to the front).
    public private(set) var lastWake: Date

    public init(now: Date = Date()) {
        lastWake = now
    }

    /// Something happened that the user should see: brighten the panel and start its idle time again.
    public mutating func wake(at now: Date) {
        lastWake = now
        isDimmed = false
    }

    /// One look. `lastTouch` and `lastPageChange` are the panel's; returns whether `isDimmed` changed.
    @discardableResult
    public mutating func update(minutes: Int, nightOn: Bool, promptShown: Bool, lastTouch: Date, lastPageChange: Date,
                                at now: Date) -> Bool {
        let after = TimeInterval(max(0, minutes) * 60)
        let latest = max(lastTouch, lastPageChange, lastWake)
        let dim = after > 0 && !nightOn && !promptShown && now.timeIntervalSince(latest) > after
        guard dim != isDimmed else { return false }
        isDimmed = dim
        return true
    }
}
