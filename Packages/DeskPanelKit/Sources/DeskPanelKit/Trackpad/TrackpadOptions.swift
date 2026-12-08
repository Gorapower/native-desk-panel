import Foundation

/// A Trackpad widget's options as the computer saved them (`widgets[].options`, the stock settings page's fields),
/// with the stock web panel's defaults and limits (`W.trackpad` in `widgets/controls.js`, agent 0.10.19).
public struct TrackpadOptions: Equatable, Sendable {
    public enum ScrollBar: String, Sendable { case right, left, none }
    public enum Haptics: String, Sendable { case off, light, normal, strong }

    public var title: String?
    /// "Allow mouse control": without it the agent refuses `/api/trackpad` (403) and the pad shows how to turn it on.
    public var control: Bool
    /// Pointer speed multiplier (default 1).
    public var sensitivity: Double
    /// The pointer speeds up with a faster finger (default on).
    public var acceleration: Bool
    /// Scroll speed multiplier (default 1).
    public var scrollSpeed: Double
    /// Content follows the fingers (default off).
    public var naturalScroll: Bool
    /// A two-finger scroll coasts after the fingers lift (default on).
    public var inertialScroll: Bool
    /// Tap, then touch again and move to drag, instead of touching and holding (default off).
    public var doubleTapDrag: Bool
    /// The touch-and-hold time that starts a drag, and the double-tap window (ms, at least 100, default 350).
    public var holdDuration: Double
    /// Where the one-finger scroll bar is (default right).
    public var scrollBar: ScrollBar
    /// The bar's width in points (at least 16, default 36).
    public var scrollBarWidth: Double
    /// How strong the vibrations are (default normal).
    public var haptics: Haptics
    /// A light tick for every wheel notch while scrolling (default off).
    public var scrollHaptics: Bool

    public init(_ raw: JSONValue) {
        func number(_ key: String) -> Double? {
            if let n = raw[key]?.doubleValue, n.isFinite { return n }
            if let s = raw[key]?.stringValue, let n = Double(s.trimmingCharacters(in: .whitespaces)), n.isFinite { return n }
            return nil
        }
        // `Number(x) || default`: zero, an empty value or text that is not a number takes the default.
        func positive(_ key: String, _ fallback: Double) -> Double {
            guard let n = number(key), n != 0 else { return fallback }
            return n
        }
        let text = raw["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        title = (text?.isEmpty ?? true) ? nil : text
        control = Self.truthy(raw["control"])
        sensitivity = positive("sensitivity", 1)
        acceleration = raw["acceleration"]?.boolValue != false
        scrollSpeed = positive("scrollSpeed", 1)
        naturalScroll = Self.truthy(raw["naturalScroll"])
        inertialScroll = raw["inertialScroll"]?.boolValue != false
        doubleTapDrag = Self.truthy(raw["doubleTapDrag"])
        holdDuration = max(100, positive("holdDuration", 350))
        scrollBar = raw["scrollBar"]?.stringValue.flatMap(ScrollBar.init(rawValue:)) ?? .right
        scrollBarWidth = max(16, positive("scrollBarWidth", 36))
        haptics = raw["haptics"]?.stringValue.flatMap(Haptics.init(rawValue:)) ?? .normal
        scrollHaptics = raw["scrollHaptics"]?.boolValue == true
    }

    /// `Boolean(x)` in the web panel: true, a non-zero number or a non-empty string.
    static func truthy(_ value: JSONValue?) -> Bool {
        switch value {
        case let .bool(b)?: return b
        case let .number(n)?: return n != 0 && !n.isNaN
        case let .string(s)?: return !s.isEmpty
        case .array?, .object?: return true
        default: return false
        }
    }

    /// The vibration strength factor (0 = off), as the web panel scales its patterns.
    public var hapticStrength: Double {
        switch haptics {
        case .off: return 0
        case .light: return 0.6
        case .normal: return 1
        case .strong: return 1.8
        }
    }

    /// The hint under the pad's icon (the stock panel's four wordings).
    public var hint: String {
        guard control else { return L("Turn on control for this trackpad in the computer's widget settings") }
        switch (doubleTapDrag, scrollBar == .none) {
        case (true, false): return L("Drag to move · Tap to click · Double-tap to drag · Bar or 2 fingers to scroll")
        case (true, true): return L("Drag to move · Tap to click · Double-tap to drag · Two fingers to scroll")
        case (false, false): return L("Drag to move · Tap to click · Hold to drag · Bar or 2 fingers to scroll")
        case (false, true): return L("Drag to move · Tap to click · Hold to drag · Two fingers to scroll")
        }
    }
}
