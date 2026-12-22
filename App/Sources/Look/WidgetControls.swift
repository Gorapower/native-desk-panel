import DeskPanelKit
import SwiftUI

// Controls and small helpers inside a widget card (AGENTS.md › Look). They are drawn flat, never as glass: glass is for
// what floats above the pages.

/// A round button in a card: play, pause, plus, minus, the microphone. `prominent` fills it with the tint; the touch
/// target stays 44 points where the button is smaller.
struct RoundControl: View {
    let symbol: String
    let label: String
    var prominent = false
    /// The panel's accent when nil.
    var tint: Color?
    var size: CGFloat = 44
    let action: () -> Void

    @Environment(\.panelLook) private var look
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let color = tint ?? look.accentColor
        Button(action: action) {
            Image(systemName: symbol)
                .resizable()
                .scaledToFit()
                .fontWeight(.semibold)
                .frame(width: size * 0.4, height: size * 0.4)
                .frame(width: size, height: size)
                .foregroundStyle(prominent ? (tint?.readableLabel ?? look.onAccent) : color)
                .background(prominent ? color : Color(.tertiarySystemFill), in: Circle())
                .contentShape(Circle().inset(by: min(0, (size - 44) / 2)))
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(label)
    }
}

/// A capsule button in a card with a short text ("+250 ml", "5 min"), as wide as it is given.
struct CapsuleControlStyle: ButtonStyle {
    let tint: Color
    var minHeight: CGFloat = 32

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity)
            .background(tint.opacity(configuration.isPressed ? 0.35 : 0.18), in: Capsule())
            .contentShape(Capsule().inset(by: min(0, (minHeight - 44) / 2)))
    }
}

extension View {
    /// A slider drawn as a plain bar without its thumb, like the system's media controls (iOS 26 and later; the
    /// standard slider before).
    @ViewBuilder
    func barSlider() -> some View {
        if #available(iOS 26.0, *) {
            sliderThumbVisibility(.hidden)
        } else {
            self
        }
    }
}

extension Color {
    /// Text or a symbol on this color: white while it keeps a contrast of 3:1, else black (as `PanelLook.onAccent`).
    var readableLabel: Color {
        let fill = UIColor(self)
        return Color(uiColor: UIColor { traits in
            var (r, g, b, a) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
            fill.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
            let linear = [r, g, b].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            let luminance = 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
            return luminance > (traits.accessibilityContrast == .high ? 0.179 : 0.3) ? .black : .white
        })
    }
}

/// A text in the largest of `styles` that shows all of it in the room it gets.
struct FittedText: View {
    let text: String
    var styles: [Font.TextStyle] = [.largeTitle, .title, .title2, .title3, .headline, .subheadline, .footnote]
    var weight: Font.Weight = .semibold
    /// One line only: the width decides as well.
    var singleLine = false

    var body: some View {
        // One short word is never broken over two lines.
        let singleLine = singleLine || (text.count <= 14 && !text.contains(where: \.isWhitespace))
        ViewThatFits(in: singleLine ? [.horizontal, .vertical] : .vertical) {
            ForEach(styles, id: \.self) { style in
                Text(text).font(.system(style, weight: weight)).lineLimit(singleLine ? 1 : nil)
            }
            Text(text).font(.system(styles.last ?? .footnote, weight: weight)).lineLimit(singleLine ? 1 : nil)
                .minimumScaleFactor(0.6)
        }
    }
}

/// An element with its place in a list, for `WidgetRows` over values that have no identity of their own.
struct IndexedRow<Value>: Identifiable {
    let id: Int
    let value: Value

    static func rows(_ values: some Sequence<Value>) -> [IndexedRow] {
        values.enumerated().map { IndexedRow(id: $0.offset, value: $0.element) }
    }
}

/// A widget without a card (a clock, a heading) in the panel's text color and the font the computer picked, which the
/// card sets for every other widget.
struct BareWidgetText: ViewModifier {
    @Environment(\.panelLook) private var look
    @Environment(\.widgetAppearance) private var appearance

    func body(content: Content) -> some View {
        let font = look.fontStyle(appearance)
        content
            .fontDesign(font.design)
            .fontWidth(font.width)
            .foregroundStyle(appearance.textColor.map(Color.init) ?? look.text)
    }
}
