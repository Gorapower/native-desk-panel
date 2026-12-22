import DeskPanelKit
import SwiftUI

// Everything that floats above the pages (AGENTS.md › Look): Liquid Glass on iOS 26 and later, a system material
// before, a solid surface on an e-ink panel. Glass is one layer: controls inside a floating surface use
// `neutralButton()` and `prominentButton()`, never a glass style.

private struct FloatingSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool
    @Environment(\.panelLook) private var look

    func body(content: Content) -> some View {
        if look.eInk {
            content
                .background(look.surface, in: shape)
                .overlay { shape.strokeBorder(look.text, lineWidth: 1) }
        } else if #available(iOS 26.0, *) {
            // A control is clear glass; a surface with text to read is tinted with the card color, and its shadow keeps
            // it apart from the cards under it.
            if interactive {
                content.glassEffect(.regular.interactive(), in: shape)
            } else {
                content
                    .glassEffect(.regular.tint(look.surface.opacity(0.8)), in: shape)
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
            }
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay { shape.strokeBorder(Color(.separator), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}

extension View {
    /// Floats this view above the pages. `interactive` when the surface itself is the control.
    func floatingSurface(in shape: some InsettableShape = Capsule(), interactive: Bool = false) -> some View {
        modifier(FloatingSurface(shape: shape, interactive: interactive))
    }

    /// The one action a floating surface suggests: filled with the panel's accent (or `tint`), its label readable on it.
    func prominentButton(tint: Color? = nil) -> some View { modifier(ProminentButton(tint: tint)) }

    /// Any other action on a floating surface: a neutral fill with a primary label.
    func neutralButton() -> some View {
        buttonStyle(.bordered).tint(.secondary).foregroundStyle(Color.primary)
    }

    /// Slides in from `edge` with a fade; only fades with Reduce Motion.
    func floatingTransition(from edge: Edge) -> some View { modifier(FloatingTransition(edge: edge)) }
}

private struct ProminentButton: ViewModifier {
    let tint: Color?
    @Environment(\.panelLook) private var look
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .buttonStyle(.borderedProminent)
            .tint(tint ?? look.accentColor)
            .foregroundStyle(!isEnabled ? .secondary : tint == nil ? look.onAccent : .white)
    }
}

private struct FloatingTransition: ViewModifier {
    let edge: Edge
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity))
    }
}

/// Neighbouring floating controls, drawn as one group of glass.
struct FloatingGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}

/// A message above the pages: a toast, a banner, a reminder. A symbol, a title, a line of detail and up to two
/// buttons, which move under the text when they do not fit beside it.
struct FloatingBanner<Actions: View>: View {
    let symbol: String
    var tint: Color = .secondary
    let title: String
    var message: String = ""
    var footnote: String = ""
    /// The title's accessibility identifier, when something looks for it.
    var titleID: String = ""
    @ViewBuilder var actions: () -> Actions

    static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 24, style: .continuous) }

    var body: some View {
        Group {
            if Actions.self == EmptyView.self {
                text
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        text
                        buttons
                    }
                    VStack(alignment: .trailing, spacing: 10) {
                        text
                        buttons
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 520)
        .floatingSurface(in: Self.shape)
        .contentShape(Self.shape)
    }

    private var buttons: some View {
        HStack(spacing: 8, content: actions).neutralButton().buttonBorderShape(.capsule).fixedSize()
    }

    private var text: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if !title.isEmpty {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(2).accessibilityIdentifier(titleID)
                }
                if !message.isEmpty { Text(message).font(.subheadline).foregroundStyle(.secondary).lineLimit(3) }
                if !footnote.isEmpty { Text(footnote).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 32)
    }
}

extension FloatingBanner where Actions == EmptyView {
    init(symbol: String, tint: Color = .secondary, title: String, message: String = "", footnote: String = "") {
        self.init(symbol: symbol, tint: tint, title: title, message: message, footnote: footnote) { EmptyView() }
    }
}
