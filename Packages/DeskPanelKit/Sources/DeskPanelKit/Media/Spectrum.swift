// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/spectrum.js` (band merging, fall and peak caps).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

/// `GET /api/spectrum`: `shown` is false when no enabled page has the widget (the agent then does not capture),
/// `active` false when it cannot capture (macOS; Linux without the levels switch), `b` the latest bands (48, 0…100).
public struct SpectrumAnswer: Decodable, Equatable, Sendable {
    public var shown: Bool
    public var active: Bool
    public var fps: Int?
    public var bands: [Double]?

    public init(shown: Bool = true, active: Bool = true, fps: Int? = nil, bands: [Double]? = nil) {
        self.shown = shown
        self.active = active
        self.fps = fps
        self.bands = bands
    }

    enum CodingKeys: String, CodingKey { case shown, active, fps, b }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shown = ((try? c.decodeIfPresent(Bool.self, forKey: .shown)) ?? nil) ?? true
        active = ((try? c.decodeIfPresent(Bool.self, forKey: .active)) ?? nil) ?? true
        fps = (try? c.decodeIfPresent(Int.self, forKey: .fps)) ?? nil
        bands = ((try? c.decodeIfPresent([JSONValue].self, forKey: .b)) ?? nil)?.compactMap(\.doubleValue)
    }

    /// The hint shown while no bands arrive.
    public var waitingNote: String {
        if !shown { return L("Save this page on the computer to start the analyzer") }
        if !active { return L("This computer cannot read its audio levels") }
        return L("Waiting for sound…")
    }
}

/// The Spectrum bars widget's options.
public struct SpectrumOptions: Equatable, Sendable {
    public enum Style: String, Sendable, CaseIterable {
        case classic, fire, ice, single, album
    }

    public enum Falloff: String, Sendable {
        case slow, normal, fast

        /// Fall speed, percent of the height per second.
        public var rate: Double {
            switch self {
            case .slow: return 55
            case .normal: return 110
            case .fast: return 200
            }
        }
    }

    public var title: String?
    /// 4…48.
    public var bars: Int
    public var style: Style
    /// `#rrggbb` for the single style.
    public var color: RGBColor
    public var segments: Bool
    public var peaks: Bool
    public var falloff: Falloff

    public init(_ options: JSONValue) {
        title = options["title"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
        let count = options["bars"]?.doubleValue ?? Double(options["bars"]?.stringValue ?? "") ?? 24
        bars = Int(max(4, min(48, count.isFinite ? count.rounded() : 24)))
        style = options["style"]?.stringValue.flatMap(Style.init(rawValue:)) ?? .classic
        color = options["color"]?.stringValue.flatMap(RGBColor.init(hex:)) ?? RGBColor(0x2dd4bf)
        segments = options["segments"]?.boolValue != false
        peaks = options["peaks"]?.boolValue != false
        falloff = options["falloff"]?.stringValue.flatMap(Falloff.init(rawValue:)) ?? .normal
    }
}

/// The bars of one Spectrum widget: the agent's bands merged into its own number of bars, rising at once, falling at
/// the widget's speed, with a peak cap that waits and then drops. Advanced by the view's clock; seconds.
public struct SpectrumMeter: Equatable, Sendable {
    public private(set) var levels: [Double]
    public private(set) var peaks: [Double]
    private var targets: [Double]
    private var peakAt: [TimeInterval]
    private var peakSpeed: [Double]
    public let fall: Double

    public static let peakHold: TimeInterval = 0.45
    public static let peakGravity = 260.0

    public init(bars: Int, fall: Double) {
        let n = max(1, bars)
        levels = Array(repeating: 0, count: n)
        peaks = levels
        targets = levels
        peakAt = Array(repeating: 0, count: n)
        peakSpeed = levels
        self.fall = fall
    }

    /// The loudest band in each bar's share of the bands.
    public static func merge(_ bands: [Double], into bars: Int) -> [Double] {
        guard !bands.isEmpty, bars > 0 else { return Array(repeating: 0, count: max(0, bars)) }
        return (0..<bars).map { i in
            let a = i * bands.count / bars
            let b = max(a + 1, (i + 1) * bands.count / bars)
            return bands[a..<min(b, bands.count)].map { max(0, min(100, $0.isFinite ? $0 : 0)) }.max() ?? 0
        }
    }

    public mutating func setBands(_ bands: [Double]) {
        targets = Self.merge(bands, into: levels.count)
    }

    /// No frames any more: everything falls.
    public mutating func silence() {
        targets = Array(repeating: 0, count: levels.count)
    }

    /// Advances by `dt` seconds to `now`. Returns whether anything still moves.
    @discardableResult
    public mutating func step(dt: TimeInterval, now: TimeInterval) -> Bool {
        let dt = max(0, min(0.1, dt))
        var moving = false
        for i in levels.indices {
            levels[i] = targets[i] >= levels[i] ? targets[i] : max(targets[i], levels[i] - fall * dt)
            if levels[i] >= peaks[i] {
                peaks[i] = levels[i]
                peakAt[i] = now
                peakSpeed[i] = 0
            } else if now - peakAt[i] > Self.peakHold {
                peakSpeed[i] += Self.peakGravity * dt
                peaks[i] = max(levels[i], peaks[i] - peakSpeed[i] * dt)
            }
            if levels[i] > 0.1 || peaks[i] > 0.5 || targets[i] > 0 { moving = true }
        }
        return moving
    }

    /// Shown without animation (e-ink): the bars jump to the bands.
    public mutating func snap() {
        levels = targets
        peaks = targets
    }
}

/// Colour stops (0 = bottom, 1 = top) for the spectrum styles. Original palettes for this app.
public enum SpectrumPalette {
    public static func stops(_ style: SpectrumOptions.Style, single: RGBColor, album: RGBColor?) -> [(Double, RGBColor)] {
        switch style {
        case .classic:
            return [(0, RGBColor(0x22c55e)), (0.6, RGBColor(0xa3e635)),
                    (0.78, RGBColor(0xfacc15)), (1, RGBColor(0xef4444))]
        case .fire:
            return [(0, RGBColor(0x781414)), (0.45, RGBColor(0xe6391e)),
                    (0.75, RGBColor(0xfb923c)), (1, RGBColor(0xfef08a))]
        case .ice:
            return [(0, RGBColor(0x1e3a8a)), (0.5, RGBColor(0x3b82f6)),
                    (0.8, RGBColor(0x67e8f9)), (1, RGBColor(0xecfeff))]
        case .single:
            return [(0, single), (1, single)]
        case .album:
            let c = album ?? RGBColor(0x2dd4bf)
            func scaled(_ f: (Double) -> Double) -> RGBColor {
                RGBColor(red: max(0, min(1, f(c.red))), green: max(0, min(1, f(c.green))), blue: max(0, min(1, f(c.blue))))
            }
            return [(0, scaled { $0 * 0.45 }), (0.6, c), (1, scaled { $0 + (1 - $0) * 0.6 })]
        }
    }

    /// The colour at `f` (0…1) between the stops.
    public static func color(_ stops: [(Double, RGBColor)], at f: Double) -> RGBColor {
        guard let first = stops.first else { return RGBColor(0xffffff) }
        guard stops.count > 1 else { return first.1 }
        var i = 1
        while i < stops.count - 1 && stops[i].0 < f { i += 1 }
        let (f0, c0) = stops[i - 1], (f1, c1) = stops[i]
        let t = max(0, min(1, (f - f0) / (f1 - f0 == 0 ? 1 : f1 - f0)))
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        return RGBColor(red: mix(c0.red, c1.red), green: mix(c0.green, c1.green), blue: mix(c0.blue, c1.blue))
    }
}
