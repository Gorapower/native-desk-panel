import Charts
import DeskPanelKit
import SwiftUI

// What the inside of a widget card is built from (AGENTS.md › Look). A card is an opaque system surface: no glass and
// no gradient fills. Text uses text styles, so it follows Dynamic Type and the font the computer's config picks.

// MARK: - Room

/// The room a widget has on this screen, set by `PageView`. Choose a layout from it instead of shrinking text.
struct WidgetSpace: Equatable {
    /// The card, in points.
    var size: CGSize
    /// One grid cell, in points.
    var cell: CGSize

    /// A short or narrow card (two rows on an iPhone): one-line rows, a chart beside the value instead of under it.
    var isCompact: Bool { size.height < 150 || size.width < 150 }
    /// Clearly wider than tall.
    var isWide: Bool { size.width > size.height * 1.3 }
    /// Between a card's edge and its content.
    var insets: EdgeInsets {
        isCompact ? EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
            : EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
    }
}

private struct WidgetSpaceKey: EnvironmentKey {
    static let defaultValue = WidgetSpace(size: CGSize(width: 320, height: 180), cell: CGSize(width: 56, height: 48))
}

extension EnvironmentValues {
    var widgetSpace: WidgetSpace {
        get { self[WidgetSpaceKey.self] }
        set { self[WidgetSpaceKey.self] = newValue }
    }
}

/// Text on a page's cards: two Dynamic Type steps larger where the cells are large (iPad), and no larger than the
/// cells can hold. Applied once per page; a computer's own `fontScale` replaces it on the card.
struct PageTypeSize: ViewModifier {
    let cell: CGSize
    @Environment(\.dynamicTypeSize) private var user

    func body(content: Content) -> some View {
        content.dynamicTypeSize(Self.size(user: user, cell: cell))
    }

    static func size(user: DynamicTypeSize, cell: CGSize) -> DynamicTypeSize {
        let all = DynamicTypeSize.allCases
        let roomy = min(cell.width, cell.height) >= 70
        let index = (all.firstIndex(of: user) ?? 3) + (roomy ? 2 : 0)
        return min(all[min(index, all.count - 1)], roomy ? .accessibility2 : .xxxLarge)
    }
}

/// A widget's content inside its card: the standard insets, or 10 points inside the computer's own `padding`, which
/// the card has applied already (a `padding` of 0 still keeps text clear of the corners).
private struct WidgetInsets: ViewModifier {
    let compact: Bool
    @Environment(\.widgetSpace) private var space
    @Environment(\.widgetAppearance) private var appearance

    func body(content: Content) -> some View {
        content
            .padding(appearance.padding == nil && !compact ? space.insets : EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension View {
    /// Insets a widget's content in its card and lets it fill the card from the top. `compact` keeps the narrow insets
    /// in a larger card too, for a widget that needs every point (a month, a trackpad).
    func widgetInsets(compact: Bool = false) -> some View { modifier(WidgetInsets(compact: compact)) }
}

// MARK: - Text

/// The first line of a widget: a tinted symbol, the name in sentence case, and a quiet note at the end.
struct WidgetHeader<Accessory: View>: View {
    let title: String
    let symbol: String
    var tint: Color = .secondary
    var note: String = ""
    /// A narrow card may show the title a little smaller rather than cut it.
    var shrinks = false
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(title).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(shrinks ? 0.85 : 1).layoutPriority(1)
            Spacer(minLength: shrinks ? 0 : 4)
            if !note.isEmpty {
                Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            accessory()
        }
        .font(.footnote)
    }
}

extension WidgetHeader where Accessory == EmptyView {
    init(title: String, symbol: String, tint: Color = .secondary, note: String = "", shrinks: Bool = false) {
        self.init(title: title, symbol: symbol, tint: tint, note: note, shrinks: shrinks) { EmptyView() }
    }
}

/// A widget's main number with its unit: "62%", "13.2 GB". Where it does not fit it takes a smaller text style, then
/// leaves the unit's word out.
struct WidgetValue: View {
    let value: String
    var unit: String = ""
    var style: Font.TextStyle = .title

    var body: some View {
        // A percent or degree sign belongs to the number; a word follows it, smaller ("62% load").
        let sign = unit.hasPrefix("°") ? unit : unit.hasPrefix("%") ? "%" : ""
        let word = unit.dropFirst(sign.count).trimmingCharacters(in: .whitespaces)
        let smaller: Font.TextStyle = style == .title ? .title3 : style == .title3 ? .headline : style
        ViewThatFits(in: .horizontal) {
            line(value + sign, word: word, style: style)
            line(value + sign, word: word, style: smaller)
            line(value + sign, word: "", style: smaller)
        }
    }

    private func line(_ number: String, word: String, style: Font.TextStyle) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(number)
                .font(.system(style, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
            if !word.isEmpty {
                Text(word).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        // Large text in a short card.
        .minimumScaleFactor(0.6)
    }
}

/// Fills a widget that has nothing to show: loading, empty or an error. `symbol` is left out where it does not fit.
struct WidgetMessage: View {
    let text: String
    var symbol: String?
    var isLoading = false

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 6) {
                if isLoading {
                    ProgressView()
                } else if let symbol {
                    Image(systemName: symbol).font(.title2).symbolRenderingMode(.hierarchical).foregroundStyle(.secondary)
                }
                label
            }
            label
            label.font(.caption).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var label: some View {
        Text(text).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
    }
}

// MARK: - Meters

/// A level from 0 to 1 as a bar.
struct MeterBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        ProgressView(value: min(max(fraction.isFinite ? fraction : 0, 0), 1))
            .progressViewStyle(.linear)
            .tint(tint)
    }
}

/// A named level: the name and the value over a bar, or all on one line (`oneLine`, by default in a compact card). No
/// bar without a fraction.
struct MeterRow: View {
    let title: String
    let value: String
    let fraction: Double?
    let tint: Color
    var symbol: String?
    var oneLine: Bool?
    @Environment(\.widgetSpace) private var space
    /// Lines the bars of one-line rows up where the card is wide enough.
    @ScaledMetric(relativeTo: .caption) private var nameWidth: CGFloat = 44
    @ScaledMetric(relativeTo: .caption) private var numberWidth: CGFloat = 72

    var body: some View {
        let columns = space.size.width >= 240 && fraction != nil
        Group {
            if oneLine ?? space.isCompact {
                HStack(spacing: 8) {
                    name.frame(minWidth: columns ? nameWidth : nil, alignment: .leading).layoutPriority(1)
                    if let fraction {
                        MeterBar(fraction: fraction, tint: tint).frame(minWidth: 24, maxWidth: .infinity)
                    } else {
                        Spacer(minLength: 0)
                    }
                    number.frame(minWidth: columns ? numberWidth : nil, alignment: .trailing)
                }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        name
                        Spacer(minLength: 0)
                        number
                    }
                    if let fraction { MeterBar(fraction: fraction, tint: tint) }
                }
            }
        }
        .font(space.isCompact ? .caption : .footnote)
        .accessibilityElement(children: .combine)
    }

    private var name: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true) }
            // A row that is only a fact (no value, no bar) is supporting text and may wrap.
            let isFact = value.isEmpty && fraction == nil
            Text(title).lineLimit(isFact ? nil : 1).foregroundStyle(isFact ? .secondary : .primary)
        }
    }

    private var number: some View {
        Text(value).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).fixedSize()
    }
}

/// A `Gauge` drawn as a ring that fills the space it gets, with the current value in the middle.
struct RingGaugeStyle: GaugeStyle {
    let tint: Color
    /// Off for a value that already changes continuously (a countdown).
    var animates = true
    /// A part of the scale (0…1) marked on the ring, such as the levels a battery is kept between.
    var range: ClosedRange<Double>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let line = max(4, side * 0.11)
            ZStack {
                Circle().stroke(tint.opacity(0.2), lineWidth: line)
                Circle()
                    .trim(from: 0, to: configuration.value)
                    .stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(animates && !reduceMotion ? .easeInOut(duration: 0.4) : nil, value: configuration.value)
                if let range {
                    ForEach([range.lowerBound, range.upperBound], id: \.self) { end in
                        Capsule().frame(width: max(2, line * 0.22), height: line * 1.5)
                            .offset(y: -(side - line) / 2)
                            .rotationEffect(.degrees(end * 360))
                    }
                }
                configuration.currentValueLabel
                    .padding(line * 1.4)
            }
            .padding(line / 2)
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }
}

// MARK: - Rows

/// Rows of one height that always end on a whole row: as many as fit, and the others by scrolling when `scrolls`. A
/// card too short for one row scrolls freely, so all of it can be reached.
struct WidgetRows<Data: RandomAccessCollection, Row: View>: View where Data.Element: Identifiable {
    let data: Data
    var spacing: CGFloat = 8
    var scrolls = false
    /// Off when a row may be taller than the others: it could not be read to its end.
    var snaps = true
    @ViewBuilder let row: (Data.Element) -> Row
    @State private var rowHeight: CGFloat = 0
    /// The scroll indicator runs in the card's inset, beside the rows.
    private static var gutter: CGFloat { 10 }

    var body: some View {
        GeometryReader { geo in
            let fit = rowHeight > 0 ? max(1, Int((geo.size.height + spacing + 0.5) / (rowHeight + spacing))) : 1
            // More rows than fit: those shown share the height, so the last one ends at the card's inset.
            let gap = fit > 1 && data.count > fit ? (geo.size.height - CGFloat(fit) * rowHeight) / CGFloat(fit - 1) : spacing
            let whole = rowHeight <= geo.size.height
            if scrolls {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: gap) { rows(data[...]) }
                        .scrollTargetLayout()
                        .padding(.trailing, Self.gutter)
                }
                .scrollTargetBehavior(RowAligned(isEnabled: whole && snaps))
                .scrollIndicatorsFlash(onAppear: true)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: rowHeight > 0 && data.count > fit && whole ? CGFloat(fit) * (rowHeight + gap) - gap : nil)
                .padding(.trailing, -Self.gutter)
            } else {
                VStack(alignment: .leading, spacing: gap) { rows(data.prefix(fit)) }
            }
        }
    }

    private func rows(_ shown: Data.SubSequence) -> some View {
        ForEach(shown) { element in
            row(element)
                .frame(maxWidth: .infinity, minHeight: element.id == data.first?.id ? nil : rowHeight, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    // The first row measures for all of them.
                    if element.id == data.first?.id { rowHeight = height }
                }
        }
    }
}

/// Stops scrolling at the top of a row.
private struct RowAligned: ScrollTargetBehavior {
    let isEnabled: Bool

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        if isEnabled { ViewAlignedScrollTargetBehavior().updateTarget(&target, context: context) }
    }
}

// MARK: - Charts

/// One series of a `TrendChart`.
struct TrendLine: Identifiable {
    struct Point: Identifiable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    let id: String
    let points: [Point]
    /// The top of this series' scale.
    let maximum: Double
    let tint: Color
}

/// Recent history: one series on its own scale over a soft area, or several, each against its own maximum.
/// `axisLabel` adds a scale at the trailing edge where the card has room for it.
struct TrendChart: View {
    let lines: [TrendLine]
    var showsGrid = true
    var axisLabel: ((Double) -> String)?
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let single = lines.count == 1
        let top = single ? max(lines[0].maximum, 0.000_1) : 1
        Chart {
            ForEach(lines) { line in
                ForEach(line.points) { point in
                    let share = min(max(point.value / max(line.maximum, 0.000_1), 0), 1)
                    if single {
                        AreaMark(x: .value("Time", point.date), y: .value("Value", share * top))
                            .foregroundStyle(LinearGradient(colors: [line.tint.opacity(0.3), line.tint.opacity(0.03)],
                                                            startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                    }
                    LineMark(x: .value("Time", point.date), y: .value("Value", share * top), series: .value("Series", line.id))
                        .foregroundStyle(line.tint)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
            }
        }
        .chartYScale(domain: 0...top)
        .chartXScale(range: .plotDimension(padding: 0))
        .chartXAxis(.hidden)
        .chartYAxis {
            if showsGrid {
                AxisMarks(position: .trailing, values: [0, top / 2, top]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color(.separator))
                    if let axisLabel, !space.isCompact, let number = value.as(Double.self) {
                        AxisValueLabel { Text(verbatim: axisLabel(number)).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .accessibilityHidden(true)
    }
}
