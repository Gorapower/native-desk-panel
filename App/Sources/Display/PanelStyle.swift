import DeskPanelKit
import SwiftUI

/// How one host's panel looks, handed down the view tree: the theme and accent (DS-14) and e-ink (DS-12). Widget
/// views read it with `@Environment(\.panelLook)` and draw with `look.text`, `look.accentColor` and `look.font`; the
/// card itself is drawn by `widgetCard()`.
private struct PanelLookKey: EnvironmentKey {
    static let defaultValue = PanelLook(config: nil)
}

/// The appearance resolved for the widget being drawn (global, page and widget layers).
private struct WidgetAppearanceKey: EnvironmentKey {
    static let defaultValue = ResolvedAppearance()
}

/// The card fill of the widget being drawn, 0…1.
private struct WidgetFillKey: EnvironmentKey {
    static let defaultValue: Double = 1
}

extension EnvironmentValues {
    var panelLook: PanelLook {
        get { self[PanelLookKey.self] }
        set { self[PanelLookKey.self] = newValue }
    }

    var widgetAppearance: ResolvedAppearance {
        get { self[WidgetAppearanceKey.self] }
        set { self[WidgetAppearanceKey.self] = newValue }
    }

    var widgetFill: Double {
        get { self[WidgetFillKey.self] }
        set { self[WidgetFillKey.self] = newValue }
    }
}

extension Color {
    init(_ rgb: RGBColor) {
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1)
    }
}

extension PanelLook {
    var background: Color { theme.background.map(Color.init) ?? Color(.systemGroupedBackground) }
    var surface: Color { theme.surface.map(Color.init) ?? Color(.secondarySystemGroupedBackground) }
    var text: Color { theme.text.map(Color.init) ?? Color(.label) }

    /// The computer's accent. While it is left at the agent's default on the system theme, the app's own accent
    /// stands in for it: the same teal, adapted to light, dark and increased contrast.
    var accentColor: Color { usesAppAccent ? Color("AccentColor") : Color(accent) }

    /// Text and symbols on the accent: white while it keeps a contrast of 3:1, as on the system's own colors, else black.
    /// With Increase Contrast, whichever of the two stands out more.
    var onAccent: Color {
        if usesAppAccent { return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .black : .white }) }
        let linear = [accent.red, accent.green, accent.blue].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        return Color(uiColor: UIColor { luminance > ($0.accessibilityContrast == .high ? 0.179 : 0.3) ? .black : .white })
    }

    private var usesAppAccent: Bool {
        theme.name == .default && accent == RGBColor(hex: Self.defaultAccentHex)
    }

    /// The color scheme the theme forces, or nil to follow the system.
    var colorScheme: ColorScheme? {
        switch theme.scheme {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    /// Seconds between two refreshes of a widget that changes on its own (a clock): 5 on an e-ink display.
    var refreshInterval: TimeInterval { eInk ? 5 : 1 }

    /// The font design and width a resolved appearance asks for, falling back to the theme's.
    func fontStyle(_ appearance: ResolvedAppearance) -> (design: Font.Design, width: Font.Width) {
        switch appearance.font ?? theme.font ?? .default {
        case .default, .sans: return (.default, .standard)
        case .rounded: return (.rounded, .standard)
        case .condensed: return (.default, .condensed)
        case .serif: return (.serif, .standard)
        case .mono: return (.monospaced, .standard)
        }
    }

    func cornerRadius(_ appearance: ResolvedAppearance) -> CGFloat {
        CGFloat(appearance.radius ?? theme.cornerRadius.map(Int.init) ?? Int(WidgetMetrics.cornerRadius))
    }

    func spacing(_ appearance: ResolvedAppearance) -> CGFloat {
        CGFloat(appearance.gap ?? theme.spacing.map(Int.init) ?? Int(PageMetrics.spacing))
    }

    func pagePadding(_ appearance: ResolvedAppearance) -> EdgeInsets {
        guard let p = appearance.pagePadding else { return PageMetrics.padding }
        let v = CGFloat(p)
        return EdgeInsets(top: v, leading: v, bottom: v, trailing: v)
    }
}

/// The standard widget card in the panel's theme and the widget's appearance.
struct ThemedCard: ViewModifier {
    @Environment(\.panelLook) private var look
    @Environment(\.widgetAppearance) private var appearance
    @Environment(\.widgetFill) private var fill
    @Environment(\.colorSchemeContrast) private var contrast
    /// Fills the card with a color that means something (On Air); nil draws the theme's surface.
    var signal: Color?

    func body(content: Content) -> some View {
        let radius = look.cornerRadius(appearance)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let fontStyle = look.fontStyle(appearance)
        content
            .padding(CGFloat(appearance.padding ?? 0))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .fontDesign(fontStyle.design)
            .fontWidth(fontStyle.width)
            .modifier(FontScale(percent: appearance.fontScale))
            .foregroundStyle(appearance.textColor.map(Color.init) ?? look.text)
            .background { surface(shape) }
            .clipShape(shape)
            .overlay {
                if look.border(appearance) || (contrast == .increased && appearance.border == nil) {
                    shape.strokeBorder(borderColor, lineWidth: look.theme.relief == .outlined ? 1 : 0.75)
                }
            }
            .background {
                if look.shadow(appearance) { shadowLayer(shape) }
            }
    }

    @ViewBuilder
    private func surface(_ shape: RoundedRectangle) -> some View {
        if let signal {
            shape.fill(signal)
        } else {
            switch appearance.style {
            case .borderless?: Color.clear
            case .glass?: shape.fill(.ultraThinMaterial.opacity(0.9 * fill))
            default: shape.fill(look.surface.opacity(fill))
            }
        }
    }

    private var borderColor: Color {
        if look.theme.relief == .outlined { return look.accentColor.opacity(0.7) }
        if appearance.style == .glass { return .white.opacity(0.35) }
        return look.text.opacity(contrast == .increased ? 0.5 : 0.18)
    }

    @ViewBuilder
    private func shadowLayer(_ shape: RoundedRectangle) -> some View {
        if look.theme.relief == .soft {
            // One light at the top left: a highlight there, a shadow at the bottom right.
            shape.fill(look.surface)
                .shadow(color: .white.opacity(0.07), radius: 6, x: -5, y: -5)
                .shadow(color: .black.opacity(0.45), radius: 7, x: 6, y: 6)
        } else {
            shape.fill(look.surface).shadow(color: .black.opacity(0.35), radius: 8, x: 0, y: 4)
        }
    }
}

/// Faint lines over the panel in the terminal theme.
struct Scanlines: View {
    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 0
            while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(0.22)))
                y += 3
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// `appearance.fontScale` as a Dynamic Type size around the default; nil keeps the user's own size.
private struct FontScale: ViewModifier {
    let percent: Int?

    func body(content: Content) -> some View {
        if let percent, percent != 100 {
            content.dynamicTypeSize(Self.size(percent))
        } else {
            content
        }
    }

    static func size(_ percent: Int) -> DynamicTypeSize {
        switch percent {
        case ..<70: return .xSmall
        case ..<85: return .small
        case ..<95: return .medium
        case ..<110: return .large
        case ..<125: return .xLarge
        case ..<150: return .xxLarge
        case ..<175: return .xxxLarge
        default: return .accessibility1
        }
    }
}
