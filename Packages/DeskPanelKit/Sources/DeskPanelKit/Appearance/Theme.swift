// The appearance resolution is adapted from PhoneBox `android/app/src/main/assets/www/appearance.js` (presets,
// resolve) and `agent/PhoneBox.Agent/AppearanceConfig.cs` (bounds). The theme palettes are this app's own.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// An sRGB color, 0…1 per channel.
public struct RGBColor: Equatable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// `#rrggbb` (the only form the agent keeps); nil for anything else.
    public init?(hex: String) {
        let s = hex.trimmingCharacters(in: .whitespaces)
        guard s.count == 7, s.first == "#", let value = UInt32(s.dropFirst(), radix: 16),
              s.dropFirst().allSatisfy(\.isHexDigit) else { return nil }
        red = Double((value >> 16) & 0xff) / 255
        green = Double((value >> 8) & 0xff) / 255
        blue = Double(value & 0xff) / 255
    }

    init(_ hex: UInt32) {
        red = Double((hex >> 16) & 0xff) / 255
        green = Double((hex >> 8) & 0xff) / 255
        blue = Double(hex & 0xff) / 255
    }
}

/// `display.theme`: the nine themes the computer offers. Each is drawn natively with this app's own palette; only
/// the idea of each theme follows the upstream panel.
public enum PanelThemeName: String, CaseIterable, Equatable, Sendable {
    case `default`
    case amoled
    case midnight
    case warm
    case graphite
    case white
    case instrument
    case terminal
    case neumorphism
}

/// The colors and character of one theme.
public struct PanelTheme: Equatable, Sendable {
    public enum Scheme: Equatable, Sendable {
        /// Follow the system's light or dark appearance.
        case system
        case dark
        case light
    }

    /// How cards stand out from the page.
    public enum Relief: Equatable, Sendable {
        /// A filled card.
        case plain
        /// A raised soft card lit from the top left, the same color as the page.
        case soft
        /// Square cards with a thin glowing outline (the terminal theme).
        case outlined
    }

    public var name: PanelThemeName
    public var scheme: Scheme
    /// Page background; nil follows the system's grouped background.
    public var background: RGBColor?
    /// Card fill; nil follows the system's secondary grouped background.
    public var surface: RGBColor?
    /// Text on cards; nil follows the system's label color.
    public var text: RGBColor?
    /// Used when the accent is left at the default teal.
    public var accentWhenDefault: RGBColor?
    public var relief: Relief
    /// Every text in this theme uses this font, unless the appearance picks one.
    public var font: AppearanceFont?
    /// Card corners when the appearance does not set them.
    public var cornerRadius: Double?
    /// Grid spacing when the appearance does not set it.
    public var spacing: Double?
    /// Faint horizontal lines over the panel (left out with e-ink).
    public var scanlines: Bool

    public static func named(_ name: PanelThemeName) -> PanelTheme {
        switch name {
        case .default:
            return PanelTheme(name: name, scheme: .system, background: nil, surface: nil, text: nil,
                              accentWhenDefault: nil, relief: .plain, font: nil, cornerRadius: nil, spacing: nil,
                              scanlines: false)
        case .amoled:
            return PanelTheme(name: name, scheme: .dark, background: RGBColor(0x000000), surface: RGBColor(0x0c0c0e),
                              text: RGBColor(0xf2f2f2), accentWhenDefault: nil, relief: .plain, font: nil,
                              cornerRadius: nil, spacing: nil, scanlines: false)
        case .midnight:
            return PanelTheme(name: name, scheme: .dark, background: RGBColor(0x070b1d), surface: RGBColor(0x121a36),
                              text: RGBColor(0xdfe6ff), accentWhenDefault: RGBColor(0x7aa2ff), relief: .plain, font: nil,
                              cornerRadius: nil, spacing: nil, scanlines: false)
        case .warm:
            return PanelTheme(name: name, scheme: .dark, background: RGBColor(0x1a120d), surface: RGBColor(0x2b1e16),
                              text: RGBColor(0xf6e7d4), accentWhenDefault: RGBColor(0xf0a35a), relief: .plain, font: nil,
                              cornerRadius: nil, spacing: nil, scanlines: false)
        case .graphite:
            return PanelTheme(name: name, scheme: .dark, background: RGBColor(0x1b1c1f), surface: RGBColor(0x2a2c30),
                              text: RGBColor(0xe8e9eb), accentWhenDefault: RGBColor(0x9fb4c8), relief: .plain, font: nil,
                              cornerRadius: nil, spacing: nil, scanlines: false)
        case .white:
            return PanelTheme(name: name, scheme: .light, background: RGBColor(0xeef0f3), surface: RGBColor(0xffffff),
                              text: RGBColor(0x15171a), accentWhenDefault: RGBColor(0x0f8f80), relief: .plain, font: nil,
                              cornerRadius: nil, spacing: nil, scanlines: false)
        case .instrument:
            return PanelTheme(name: name, scheme: .dark, background: RGBColor(0x0d0d0b), surface: RGBColor(0x1a1916),
                              text: RGBColor(0xf1e6c9), accentWhenDefault: RGBColor(0xff9a1f), relief: .plain,
                              font: .condensed, cornerRadius: 6, spacing: nil, scanlines: false)
        case .terminal:
            return PanelTheme(name: name, scheme: .dark, background: RGBColor(0x020603), surface: RGBColor(0x04140a),
                              text: RGBColor(0x45f57a), accentWhenDefault: RGBColor(0x45f57a), relief: .outlined,
                              font: .mono, cornerRadius: 0, spacing: nil, scanlines: true)
        case .neumorphism:
            return PanelTheme(name: name, scheme: .dark, background: RGBColor(0x2b2e33), surface: RGBColor(0x2b2e33),
                              text: RGBColor(0xdfe3e8), accentWhenDefault: nil, relief: .soft, font: nil,
                              cornerRadius: nil, spacing: 16, scanlines: false)
        }
    }
}

/// `appearance.font`.
public enum AppearanceFont: String, Equatable, Sendable {
    case `default`
    case sans
    case rounded
    case condensed
    case serif
    case mono
}

/// `appearance.style`: a surface preset.
public enum AppearanceStyle: String, Equatable, Sendable {
    case `default`
    /// Rounded cards.
    case cards
    /// Solid surfaces.
    case flat
    /// Content only: no surface.
    case borderless
    /// Square, touching tiles.
    case seamless
    /// Translucent cards with a rim and a soft shadow.
    case glass
}

/// The appearance settings in effect at one scope (global, page or widget), after presets and inheritance. A nil
/// value keeps this app's own default.
public struct ResolvedAppearance: Equatable, Sendable {
    public var style: AppearanceStyle?
    public var font: AppearanceFont?
    /// Percent, 50…200.
    public var fontScale: Int?
    /// Points, 0…32.
    public var radius: Int?
    /// Grid spacing, 0…24.
    public var gap: Int?
    /// Inside a card, 0…24.
    public var padding: Int?
    /// Around the page, 0…32.
    public var pagePadding: Int?
    public var border: Bool?
    public var shadow: Bool?
    public var textColor: RGBColor?
    public var elementColor: RGBColor?
    public var controlColor: RGBColor?
    public var sliderColor: RGBColor?
    /// Percent, 0…100.
    public var controlFill: Int?
    public var sliderFill: Int?

    public init() {}

    static let presets: [AppearanceStyle: ResolvedAppearance] = {
        func make(_ radius: Int, _ gap: Int, _ padding: Int, _ border: Bool?, _ shadow: Bool?) -> ResolvedAppearance {
            var a = ResolvedAppearance()
            a.radius = radius
            a.gap = gap
            a.padding = padding
            a.border = border
            a.shadow = shadow
            return a
        }
        return [
            .cards: make(18, 12, 12, true, false),
            .flat: make(12, 12, 12, false, false),
            .borderless: make(0, 12, 12, false, false),
            .seamless: make(0, 0, 12, true, false),
            // Glass draws its own rim and depth: a border or shadow inherited from an earlier layer is dropped.
            .glass: make(20, 10, 12, nil, nil),
        ]
    }()

    /// Resolves the layers in order (global `display.appearance`, then `pages[].appearance`, then
    /// `widgets[].appearance`); a later layer wins. A preset replaces what came before it; `default` restores the
    /// original look at that scope.
    public static func resolve(_ layers: JSONValue?...) -> ResolvedAppearance {
        var r = ResolvedAppearance()
        var palette = ResolvedAppearance()
        for layer in layers {
            guard let layer, case .object = layer else { continue }
            if let style = layer["style"]?.stringValue.flatMap(AppearanceStyle.init(rawValue:)) {
                if style == .default {
                    r = ResolvedAppearance()
                    r.style = .default
                } else {
                    let p = presets[style]!
                    r.style = style
                    r.radius = p.radius
                    r.gap = p.gap
                    r.padding = p.padding
                    if style == .glass {
                        r.border = nil
                        r.shadow = nil
                    } else {
                        r.border = p.border
                        r.shadow = p.shadow
                    }
                }
            }
            if let font = layer["font"]?.stringValue.flatMap(AppearanceFont.init(rawValue:)) { r.font = font }
            if let scale = layer["fontScale"]?.doubleValue, scale.isFinite {
                r.fontScale = Int(min(200, max(50, scale.rounded())))
            }
            func bounded(_ key: String, _ maxValue: Int) -> Int? {
                guard let v = layer[key]?.doubleValue, v.isFinite else { return nil }
                return Int(min(Double(maxValue), max(0, v.rounded())))
            }
            if let v = bounded("radius", 32) { r.radius = v }
            if let v = bounded("gap", 24) { r.gap = v }
            if let v = bounded("padding", 24) { r.padding = v }
            if let v = bounded("pagePadding", 32) { r.pagePadding = v }
            if let v = layer["border"]?.boolValue { r.border = v }
            if let v = layer["shadow"]?.boolValue { r.shadow = v }
            if let c = layer["textColor"]?.stringValue.flatMap(RGBColor.init(hex:)) { palette.textColor = c }
            if let c = layer["elementColor"]?.stringValue.flatMap(RGBColor.init(hex:)) { palette.elementColor = c }
            if let c = layer["controlColor"]?.stringValue.flatMap(RGBColor.init(hex:)) { palette.controlColor = c }
            if let c = layer["sliderColor"]?.stringValue.flatMap(RGBColor.init(hex:)) { palette.sliderColor = c }
            if let v = bounded("controlFill", 100) { palette.controlFill = v }
            if let v = bounded("sliderFill", 100) { palette.sliderFill = v }
        }
        r.textColor = palette.textColor
        r.elementColor = palette.elementColor
        r.controlColor = palette.controlColor
        r.sliderColor = palette.sliderColor
        r.controlFill = palette.controlFill
        r.sliderFill = palette.sliderFill
        return r
    }
}

/// Everything about how one host's panel looks (DS-14): the theme, the accent, the global appearance and fill, and
/// each page's appearance and photo background. Widgets resolve their own layer with `widget(_:on:)`.
public struct PanelLook: Equatable, Sendable {
    /// The teal every agent starts with; "left at the default" lets a theme use its own accent.
    public static let defaultAccentHex = "#2dd4bf"

    public var theme: PanelTheme
    public var accent: RGBColor
    /// Tint the background with the album art's colour while music plays (drawn by the media slice).
    public var artTint: Bool
    /// `display.noShadows`.
    public var noShadows: Bool
    /// `display.widgetFill`: card fill, percent of the theme's own, 0…100.
    public var widgetFill: Int
    public var eInk: Bool
    /// `display.appearance`.
    public var global: JSONValue?
    /// `pages[].appearance` by page id.
    public var pageAppearance: [String: JSONValue]
    /// Photo backgrounds by page id.
    public var pagePhotos: [String: PagePhotoBackground]

    public init(config: JSONValue?) {
        let c = config ?? .null
        let d = c["display"] ?? .null
        theme = PanelTheme.named(d["theme"]?.stringValue.flatMap(PanelThemeName.init(rawValue:)) ?? .default)
        let accentHex = d["accent"]?.stringValue ?? Self.defaultAccentHex
        let chosen = RGBColor(hex: accentHex) ?? RGBColor(hex: Self.defaultAccentHex)!
        if accentHex.lowercased() == Self.defaultAccentHex, let own = theme.accentWhenDefault {
            accent = own
        } else {
            accent = chosen
        }
        artTint = d["artTint"]?.boolValue != false
        noShadows = d["noShadows"]?.boolValue == true
        widgetFill = min(100, max(0, d["widgetFill"]?.lenientInt ?? 100))
        eInk = d["eInk"]?.boolValue == true
        global = d["appearance"].flatMap { $0 == .null ? nil : $0 }
        var pages: [String: JSONValue] = [:]
        var photos: [String: PagePhotoBackground] = [:]
        for page in c["pages"]?.arrayValue ?? [] {
            guard let id = page["id"]?.stringValue else { continue }
            if let a = page["appearance"], case .object = a { pages[id] = a }
            if let bg = PagePhotoBackground(page: page) { photos[id] = bg }
        }
        pageAppearance = pages
        pagePhotos = photos
    }

    public init(_ config: AgentConfig?) {
        self.init(config: config?.config)
    }

    /// The appearance of a page (grid spacing and page padding).
    public func page(_ pageID: String) -> ResolvedAppearance {
        ResolvedAppearance.resolve(global, pageAppearance[pageID])
    }

    /// The appearance of one widget on a page.
    public func widget(_ widget: PanelWidget, on pageID: String) -> ResolvedAppearance {
        ResolvedAppearance.resolve(global, pageAppearance[pageID], widget.appearance)
    }

    /// The card fill of one widget, 0…1: its own fill when it opts out of the global one.
    public func fill(of widget: PanelWidget) -> Double {
        if widget.appearance?["useGlobalFill"]?.boolValue == false {
            return Double(min(100, max(0, widget.appearance?["widgetFill"]?.lenientInt ?? 100))) / 100
        }
        return Double(widgetFill) / 100
    }

    /// Whether a card draws a shadow: an explicit choice wins, then `noShadows`, then the theme (soft relief).
    public func shadow(_ resolved: ResolvedAppearance) -> Bool {
        if eInk { return false }
        if let s = resolved.shadow { return s }
        if noShadows { return false }
        return theme.relief == .soft || resolved.style == .glass
    }

    /// Whether a card draws a border.
    public func border(_ resolved: ResolvedAppearance) -> Bool {
        if let b = resolved.border { return b }
        if eInk && theme.relief == .soft { return true }
        return theme.relief == .outlined || resolved.style == .glass
    }
}
