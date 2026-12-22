import DeskPanelKit
import SwiftUI

// Controls and small helpers inside a widget card (AGENTS.md › Look). They are drawn flat, never as glass: glass is for
// what floats above the pages. A state never relies on color alone: it also changes the fill, the symbol or a word.

enum ControlState: Equatable {
    /// Does one thing when tapped; it has no state to show.
    case action
    case off, on
    /// Asks for a second tap.
    case armed
}

/// A control as a tile, like a Home accessory: a symbol, a name and a state. It fills its frame and picks its layout from it,
/// down to the symbol alone; give callers' buttons an accessibility label where that can happen.
struct ControlTile: View {
    let title: String
    var detail = ""
    var symbol: String?
    /// The symbol's color, and the fill while on; nil is the panel's accent.
    var tint: Color?
    var state: ControlState = .action
    var isBusy = false
    /// How far a hold has come, 0…1, drawn as a fill from the leading edge.
    var progress: Double = 0
    @Environment(\.panelLook) private var look
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1

    static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }

    var body: some View {
        let color = tint ?? look.accentColor
        let filled = state == .on || progress > 0.5
        GeometryReader { geo in
            layout(geo.size, glyph: glyph(color, filled: filled), filled: filled)
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .foregroundStyle(filled ? AnyShapeStyle(tint == nil ? look.onAccent : .white) : AnyShapeStyle(.primary))
        .background {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    switch state {
                    case .on: color
                    case .armed: color.opacity(0.18)
                    case .action, .off: Color(.tertiarySystemFill)
                    }
                    if progress > 0 { color.frame(width: geo.size.width * min(progress, 1)) }
                }
            }
        }
        .clipShape(Self.shape)
        .overlay {
            if state == .armed {
                Self.shape.strokeBorder(color, lineWidth: 2)
            } else if contrast == .increased, state != .on {
                Self.shape.strokeBorder(.secondary, lineWidth: 1)
            }
        }
        // Reaches into the gap to the next tile, for a 44 point target.
        .contentShape(Self.shape.inset(by: -4))
        .opacity(isEnabled || isBusy ? 1 : 0.45)
    }

    @ViewBuilder private func glyph(_ color: Color, filled: Bool) -> some View {
        if isBusy {
            ProgressView().controlSize(.small).tint(filled ? .white : nil)
        } else if let symbol {
            Image(systemName: symbol)
                .symbolRenderingMode(filled ? .monochrome : .hierarchical)
                .foregroundStyle(filled ? AnyShapeStyle(.primary) : state == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(color))
        }
    }

    @ViewBuilder private func layout(_ size: CGSize, glyph: some View, filled: Bool) -> some View {
        let hasGlyph = symbol != nil || isBusy
        let isWide = size.width >= 108 * unit
        if hasGlyph, size.width < 58 * unit {
            glyph.font(.title3)
        } else if hasGlyph, size.height >= (isWide ? 76 : 84) * unit, size.width >= 80 * unit {
            VStack(alignment: .leading, spacing: 1) {
                glyph.font(size.height < 84 * unit ? .title3 : .title2)
                Spacer(minLength: 2)
                text(size.width >= 150 * unit ? .headline : isWide ? .subheadline.weight(.semibold) : .footnote.weight(.semibold),
                     lines: size.height >= (detail.isEmpty ? 74 : 92) * unit ? 2 : 1, filled: filled)
            }
            .padding(isWide ? 12 : 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if hasGlyph, !isWide, size.height >= 42 * unit {
            let hasDetail = !detail.isEmpty && size.height >= 58 * unit
            VStack(spacing: hasDetail ? 1 : 3) {
                glyph.font(.body).padding(.bottom, hasDetail ? 2 : 0)
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(!hasDetail && size.height >= 62 * unit ? 2 : 1)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
                if hasDetail { Text(detail).font(.caption).monospacedDigit().lineLimit(1).opacity(filled ? 0.85 : 0.6) }
            }
            .padding(.horizontal, 6)
        } else if !isWide {
            // One short line: a running time says more than the name.
            HStack(spacing: 4) {
                if hasGlyph { glyph.font(.caption) }
                Text(state == .on && !detail.isEmpty ? detail : title).font(.caption.weight(.medium)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 6)
        } else {
            HStack(spacing: 10) {
                if hasGlyph { glyph.font(.title3).frame(minWidth: 24 * unit) }
                VStack(alignment: .leading, spacing: 1) {
                    text(size.width >= 150 * unit ? .subheadline.weight(.medium) : .footnote.weight(.medium), lines: size.height >= (detail.isEmpty ? 38 : 56) * unit ? 2 : 1, filled: filled)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, isWide && size.width < 150 * unit ? 10 : 12)
        }
    }

    @ViewBuilder private func text(_ font: Font, lines: Int, filled: Bool) -> some View {
        Text(title).font(font).lineLimit(lines).multilineTextAlignment(.leading).minimumScaleFactor(0.8)
        if !detail.isEmpty {
            Text(detail).font(.caption).monospacedDigit().lineLimit(1)
                .foregroundStyle(filled ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)).opacity(filled ? 0.85 : 1)
        }
    }
}

/// A `ControlTile` that runs `action` when tapped; it cannot be tapped again while `isBusy`.
struct ControlButton: View {
    let title: String
    var detail = ""
    var symbol: String?
    var tint: Color?
    var state: ControlState = .action
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ControlTile(title: title, detail: detail, symbol: symbol, tint: tint, state: state, isBusy: isBusy)
        }
        .buttonStyle(PressedStyle())
        .disabled(isBusy)
        .accessibilityLabel(detail.isEmpty ? title : "\(title), \(detail)")
    }
}

/// A word that acts, at the end of a card's header ("Clear"). Its touch area reaches beyond the line.
struct HeaderButton: View {
    let title: String
    /// Stands for the word in a narrow card, where it would cut the title.
    var symbol: String?
    let action: () -> Void
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    var body: some View {
        Button(action: action) {
            Group {
                if let symbol, space.size.width < 150 { Image(systemName: symbol).fontWeight(.semibold) } else { Text(title).lineLimit(1) }
            }
            .font(.footnote)
            .foregroundStyle(look.accentColor)
            .contentShape(Rectangle().inset(by: -13))
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(title)
    }
}

/// Dips while pressed; the label draws the rest.
struct PressedStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// A round button with only a symbol (mute, stop, play). Its touch area is at least 44 points.
struct SymbolButton: View {
    enum Size { case small, regular, large }

    let symbol: String
    /// Read by VoiceOver.
    let label: String
    var tint: Color?
    var state: ControlState = .action
    var isBusy = false
    var size: Size = .regular
    /// Off draws the symbol alone, like the skip buttons around a play button.
    var hasFill = true
    let action: () -> Void
    @Environment(\.panelLook) private var look
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 1

    var body: some View {
        let color = tint ?? look.accentColor
        let side: CGFloat = (size == .small ? 30 : size == .regular ? 38 : 48) * min(unit, 1.6)
        Button(action: action) {
            Group {
                if isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: symbol).font(size == .small ? .footnote : size == .regular ? .body : .title2)
                }
            }
            .fontWeight(.semibold)
            .foregroundStyle(state == .on ? AnyShapeStyle(tint == nil ? look.onAccent : .white) : AnyShapeStyle(.primary))
            .frame(width: side, height: side)
            .background(state == .on ? color : hasFill ? Color(.tertiarySystemFill) : .clear, in: Circle())
            .contentShape(Rectangle().inset(by: min(0, (side - 44) / 2)))
        }
        .buttonStyle(PressedStyle())
        .disabled(isBusy)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel(label)
    }
}

/// Tiles of one size that fill the card. While all fit it picks the columns that give the tiles the best shape;
/// otherwise it scrolls and rests on whole rows.
struct ControlGrid<Item: Identifiable, Cell: View>: View {
    let items: [Item]
    var minWidth: CGFloat = 104
    var maxHeight: CGFloat = 120
    /// Higher for tiles whose second line must stay in sight.
    var minHeight: CGFloat = 38
    @ViewBuilder let cell: (Item) -> Cell
    @ScaledMetric(relativeTo: .subheadline) private var unit: CGFloat = 1

    private struct Line: Identifiable {
        let id: Int
        let items: [Item]
    }

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 8
            // Tiles are 38 points high or more (46 with the gap they answer in), a little less where that keeps all in sight.
            let low = (minHeight == 38 && fits(34 * unit, geo.size, gap) && !fits(38 * unit, geo.size, gap) ? 34 : minHeight) * unit
            let most = most(geo.size, gap)
            let fitting = (1...most).filter { CGFloat(lines($0)) * (low + gap) - gap <= geo.size.height + 0.5 }
            let columns = fitting.min { shape($0, geo.size, gap) < shape($1, geo.size, gap) } ?? most
            let shown = fitting.isEmpty ? max(1, Int((geo.size.height + gap) / (low + gap))) : lines(columns)
            let height = max(0, min(maxHeight * unit, (geo.size.height - gap * CGFloat(shown - 1)) / CGFloat(shown)))
            WidgetRows(data: (0..<lines(columns)).map { line in
                Line(id: line, items: Array(items[(line * columns)..<min((line + 1) * columns, items.count)]))
            }, spacing: gap, scrolls: fitting.isEmpty) { line in
                HStack(spacing: gap) {
                    ForEach(line.items) { cell($0).frame(maxWidth: .infinity) }
                    // The last row keeps the columns of the others.
                    ForEach(line.items.count..<columns, id: \.self) { _ in Color.clear }
                }
                .frame(height: height)
            }
        }
    }

    private func most(_ size: CGSize, _ gap: CGFloat) -> Int {
        max(1, min(items.count, Int((size.width + gap) / (minWidth * unit + gap))))
    }

    /// All tiles fit at this height, in as many columns as there is width for.
    private func fits(_ height: CGFloat, _ size: CGSize, _ gap: CGFloat) -> Bool {
        CGFloat(lines(most(size, gap))) * (height + gap) - gap <= size.height + 0.5
    }

    private func lines(_ columns: Int) -> Int { (items.count + columns - 1) / columns }

    /// How far a tile is from about twice as wide as high; a last row with gaps counts against it.
    private func shape(_ columns: Int, _ size: CGSize, _ gap: CGFloat) -> CGFloat {
        let width = (size.width + gap) / CGFloat(columns) - gap
        let height = min(maxHeight * unit, (size.height + gap) / CGFloat(lines(columns)) - gap)
        return abs(log(max(width, 1) / max(height, 1) / 2)) + (items.count % columns == 0 ? 0 : 0.5)
    }
}

/// A tile of a `ControlGrid` whose tiles differ. `id` is also its accessibility identifier.
struct ControlItem: Identifiable {
    let id: String
    let title: String
    var detail = ""
    var symbol: String?
    var tint: Color?
    var state: ControlState = .action
    var isBusy = false
    var isEnabled = true
    let action: () -> Void
}

struct ControlItemButton: View {
    let item: ControlItem

    var body: some View {
        ControlButton(title: item.title, detail: item.detail, symbol: item.symbol, tint: item.tint, state: item.state,
                      isBusy: item.isBusy, action: item.action)
            .disabled(!item.isEnabled)
            .accessibilityIdentifier(item.id)
    }
}

extension ControlGrid where Item == ControlItem, Cell == ControlItemButton {
    /// `minWidth` is small on purpose: a few different controls stay in sight, by their symbols where names do not fit.
    init(_ items: [ControlItem], minWidth: CGFloat = 38, maxHeight: CGFloat = 120) {
        self.init(items: items, minWidth: minWidth, maxHeight: maxHeight) { ControlItemButton(item: $0) }
    }
}

/// One choice in a list: a checkmark marks the current one.
struct ChoiceRow: View {
    let title: String
    let isSelected: Bool
    var isBusy = false
    let action: () -> Void
    @Environment(\.panelLook) private var look
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 38

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.subheadline.weight(isSelected ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 4)
                if isBusy {
                    ProgressView().controlSize(.small)
                } else if isSelected {
                    Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(look.accentColor)
                }
            }
            .frame(minHeight: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressedStyle())
        .disabled(isBusy)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A slider that shows the finger's value while dragging and sends once the finger lifts; otherwise it follows the
/// computer.
struct ValueSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let label: String
    var disabled = false
    var vertical = false
    let commit: (Double) async -> Void

    @Environment(\.panelLook) private var look
    @State private var editing: Double?
    @State private var sending: Double?

    private var shown: Double { editing ?? sending ?? value }

    var body: some View {
        // `Slider` traps on an empty range and on a step longer than its range (a player without a length yet).
        let range = range.lowerBound...max(range.upperBound, range.lowerBound + step)
        let slider = Slider(value: Binding(get: { shown }, set: { editing = $0 }), in: range, step: step) { began in
            guard !began, let final = editing else { return }
            editing = nil
            sending = final
            Task {
                await commit(final)
                sending = nil
            }
        }
        // one write at a time: a second drag waits for the first answer, so the newest value lands last
        .disabled(disabled || sending != nil)
        .tint(look.accentColor)
        .accessibilityLabel(label)
        .accessibilityValue(String(Int(shown.rounded())))

        if vertical {
            GeometryReader { proxy in
                slider
                    .frame(width: proxy.size.height)
                    .rotationEffect(.degrees(-90))
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
        } else {
            slider
        }
    }
}

/// A named slider: the name and value over the slider, with a button or symbol at either end. All on one line in a wide,
/// short card, so more rows fit.
struct SliderRow<Leading: View, Control: View, Trailing: View>: View {
    let title: String
    let value: String
    /// The value is a warning ("Muted").
    var isAlert = false
    /// Off when there is nothing to set and `value` says why; on one line it takes the slider's place.
    var hasSlider = true
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var control: () -> Control
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.widgetSpace) private var space
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1

    var body: some View {
        Group {
            if space.size.width >= 260 * unit, space.size.height < 210 {
                HStack(spacing: 10) {
                    name.frame(width: space.size.width * 0.26, alignment: .leading)
                    if hasSlider {
                        slider
                        number.fixedSize().frame(minWidth: 40 * unit, alignment: .trailing)
                    } else {
                        slider.hidden().overlay(alignment: .trailing) { number.minimumScaleFactor(0.8) }
                    }
                    trailing()
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        name
                        Spacer(minLength: 0)
                        number.layoutPriority(1)
                    }
                    HStack(spacing: 10) {
                        slider
                        trailing()
                    }
                }
            }
        }
        .font(.footnote)
    }

    private var name: some View { Text(title).fontWeight(.medium).lineLimit(1) }

    private var number: some View {
        Text(value).monospacedDigit().lineLimit(1).foregroundStyle(isAlert ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
    }

    private var slider: some View {
        HStack(spacing: 10) {
            leading()
            control()
        }
        .foregroundStyle(.secondary)
    }
}

/// A line under a widget's controls: a hint, or (`isWarning`) why they do not work.
struct ControlNote: View {
    let text: String
    var isWarning = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if isWarning {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            }
            Text(text).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .accessibilityElement(children: .combine)
    }
}

/// A small label inside a row: a plan, "Bot", a count. Tinted, it also carries a state its text names.
struct Tag: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(tint.opacity(0.15), in: Capsule())
            .fixedSize()
    }
}

// MARK: - Frame

/// The frame of a widget with controls: header, content, and the answer to the last command floating over the bottom.
struct ControlCard<Accessory: View, Content: View>: View {
    let title: String
    let symbol: String
    var tint: Color = .secondary
    var note = ""
    /// The content names itself (its tiles say what they do), so the smallest card leaves the header out.
    var namesItself = false
    /// The accessory is an action (Clear, Refresh): where the card has no header it stands beside the content.
    var keepsAccessory = false
    /// Why the content shown is not current (the last read failed); it is dimmed and marked.
    var staleReason: String?
    var status: ControlStatus?
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder let content: () -> Content
    @Environment(\.widgetSpace) private var space
    @ScaledMetric(relativeTo: .footnote) private var line: CGFloat = 18

    var body: some View {
        let small = space.size.width < 140 && space.size.height < 140
        let hasHeader = space.size.height >= 72 && !(small && namesItself) && !title.isEmpty
        VStack(alignment: .leading, spacing: space.isCompact ? 6 : 10) {
            if hasHeader {
                ViewThatFits(in: .horizontal) {
                    WidgetHeader(title: title, symbol: symbol, tint: tint, note: note) { trailing }
                    // The tiles say what they are: a note that explains them is worth more than the title.
                    if namesItself, !note.isEmpty { WidgetHeader(title: note, symbol: symbol, tint: tint) { trailing } }
                    WidgetHeader(title: title, symbol: symbol, tint: tint) { trailing }
                    HStack(spacing: 4) {
                        Text(title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        trailing.font(.footnote)
                    }
                }
            }
            HStack(spacing: 10) {
                // In an overlay, so that content too high for the card cannot make the card higher.
                Color.clear
                    .overlay(alignment: .top) { content() }
                    .opacity(staleReason == nil ? 1 : 0.55)
                if !hasHeader, keepsAccessory { accessory().frame(height: line) }
            }
        }
        .widgetInsets()
        .overlay(alignment: .bottom) { ControlStatusBanner(status: status) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private var trailing: some View {
        HStack(spacing: 8) {
            if let staleReason {
                Image(systemName: "wifi.exclamationmark").foregroundStyle(.secondary).accessibilityLabel(staleReason)
            }
            accessory()
        }
        // Buttons here are higher than the line; they reach into the card's inset.
        .frame(height: line)
    }
}

extension ControlCard where Accessory == EmptyView {
    init(title: String, symbol: String, tint: Color = .secondary, note: String = "", namesItself: Bool = false,
         staleReason: String? = nil, status: ControlStatus? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, symbol: symbol, tint: tint, note: note, namesItself: namesItself, staleReason: staleReason,
                  status: status, accessory: { EmptyView() }, content: content)
    }
}

/// What the computer answered to a widget's last command.
struct ControlStatus: Equatable {
    let text: String
    let isError: Bool
    /// The banner's accessibility identifier.
    let id: String
}

/// Shows a `ControlStatus` over the bottom of a widget; touches go through to the controls under it.
struct ControlStatusBanner: View {
    let status: ControlStatus?

    var body: some View {
        ZStack {
            if let status {
                SystemActionBanner(text: status.text, isError: status.isError, id: status.id)
                    .padding(6)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.2), value: status)
    }
}

// MARK: - Plain buttons and text helpers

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
