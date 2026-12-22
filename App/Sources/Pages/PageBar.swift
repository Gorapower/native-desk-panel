import DeskPanelKit
import SwiftUI

/// The page indicator: dots, or the page bar with each page's icon and name, along the bottom or down the left or
/// right edge (Settings › Display › Page navigation on the computer). Tapping a page goes there; the grid button
/// opens the overview.
struct PageBar: View {
    let pages: [PanelPage]
    let current: Int
    /// Dots or the full bar.
    let expanded: Bool
    let edge: PanelEdge
    let select: (Int) -> Void
    let openOverview: () -> Void
    /// Touching the dots in `auto` mode opens the bar.
    let touched: () -> Void

    private var vertical: Bool { edge != .bottom }

    /// Width of a page tab in a bar down the left or right edge.
    static let verticalTabWidth: CGFloat = 58
    /// The height of the floating controls. Their touch targets reach further, to `hitSize`.
    private static let height: CGFloat = 32
    private static let hitSize: CGFloat = 44

    var body: some View {
        FloatingGroup {
            stack(spacing: 8) {
                if pages.count > 1 { pageControl }
                Button(action: openOverview) {
                    Image(systemName: "square.grid.2x2")
                        .font(.footnote.weight(.semibold))
                        .frame(width: Self.height, height: Self.height)
                        .floatingSurface(in: Circle(), interactive: true)
                        .padding(hitInsets(1))
                        .contentShape(Rectangle())
                        .padding(hitInsets(-1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Overview")
                .accessibilityIdentifier("overview-button")
            }
        }
        // The floating controls keep their size; larger text would cover the cards.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in touched() })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("page-bar")
    }

    @ViewBuilder
    private var pageControl: some View {
        if expanded {
            let tabs = stack(spacing: 2) { ForEach(pages.indices, id: \.self) { barButton($0) } }
                .padding(vertical ? .vertical : .horizontal, 3)
            ViewThatFits(in: vertical ? .vertical : .horizontal) {
                tabs
                ScrollView(vertical ? .vertical : .horizontal, showsIndicators: false) { tabs }
            }
            .frame(width: vertical ? Self.verticalTabWidth : nil, height: vertical ? nil : Self.hitSize)
            .clipShape(barShape)
            .floatingSurface(in: barShape)
            .padding(.bottom, -barShape.overhang)
        } else {
            ViewThatFits(in: vertical ? .vertical : .horizontal) {
                stack(spacing: 0) { ForEach(pages.indices, id: \.self) { dot($0) } }
                    .padding(vertical ? .vertical : .horizontal, 6)
                counter
            }
            .frame(width: vertical ? Self.height : nil, height: vertical ? nil : Self.height)
            .floatingSurface(interactive: true)
        }
    }

    /// How far a round control's touch target reaches past it, times `sign`; along the bottom, toward the screen's edge.
    private func hitInsets(_ sign: CGFloat) -> EdgeInsets {
        let side = sign * (Self.hitSize - Self.height) / 2
        return EdgeInsets(top: vertical ? side : 0, leading: side, bottom: vertical ? side : side * 2, trailing: side)
    }

    /// Along the bottom the tabs are touchable below the bar that is drawn, toward the screen's edge: the cards may
    /// begin right above it.
    private var barShape: TabBarShape { TabBarShape(overhang: vertical ? 0 : Self.hitSize - Self.height) }

    @ViewBuilder
    private func stack<Content: View>(spacing: CGFloat, @ViewBuilder _ content: () -> Content) -> some View {
        if vertical {
            VStack(spacing: spacing, content: content)
        } else {
            HStack(spacing: spacing, content: content)
        }
    }

    /// A dot's or a chevron's share of the bar: `length` along it, touchable a little beyond its sides.
    private func target(_ content: some View, length: CGFloat) -> some View {
        content
            .frame(width: vertical ? Self.hitSize : length, height: vertical ? length : Self.hitSize)
            .contentShape(Rectangle())
            .padding(vertical ? .horizontal : .vertical, -(Self.hitSize - Self.height) / 2)
    }

    private func dot(_ index: Int) -> some View {
        Button { select(index) } label: {
            target(Circle()
                .fill(Color.primary.opacity(index == current ? 0.9 : 0.25))
                .frame(width: 8, height: 8), length: 18)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pageLabel(index))
        .accessibilityAddTraits(index == current ? .isSelected : [])
        .accessibilityIdentifier("page-dot-\(index)")
    }

    /// Used when the dots do not fit: "3 / 33" with previous and next.
    private var counter: some View {
        stack(spacing: 0) {
            Button { select((current - 1 + pages.count) % pages.count) } label: {
                target(Image(systemName: vertical ? "chevron.up" : "chevron.backward"), length: Self.hitSize)
            }
            .accessibilityLabel("Previous Page")
            Text(verbatim: "\(current + 1) / \(pages.count)")
                .monospacedDigit()
                .fixedSize()
            Button { select((current + 1) % pages.count) } label: {
                target(Image(systemName: vertical ? "chevron.down" : "chevron.forward"), length: Self.hitSize)
            }
            .accessibilityLabel("Next Page")
        }
        .font(.footnote.weight(.semibold))
        .buttonStyle(.plain)
        .accessibilityIdentifier("page-counter")
    }

    private func barButton(_ index: Int) -> some View {
        let page = pages[index]
        let selected = index == current
        return Button { select(index) } label: {
            let title = Text(page.title.isEmpty ? "\(index + 1)" : PanelLayout.shownTitle(page)).lineLimit(1)
            Group {
                if vertical {
                    // Down an edge: the icon above a short name, like the upstream side bar.
                    VStack(spacing: 2) {
                        if !page.icon.isEmpty { Text(page.icon) }
                        title.font(.caption.weight(selected ? .semibold : .regular))
                    }
                    .padding(.vertical, 6)
                    .frame(width: PageBar.verticalTabWidth - 6)
                    .frame(minHeight: Self.hitSize)
                } else {
                    HStack(spacing: 4) {
                        if !page.icon.isEmpty { Text(page.icon) }
                        title
                    }
                    .padding(.horizontal, 12)
                    .frame(minWidth: Self.hitSize, minHeight: Self.height - 6)
                }
            }
            .font(.footnote.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .background(selected ? AnyShapeStyle(.primary.opacity(0.1)) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: vertical ? 19 : 13, style: .continuous))
            .frame(minHeight: vertical ? Self.hitSize : Self.height)
            .padding(.bottom, barShape.overhang)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pageLabel(index))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("page-tab-\(index)")
    }

    private func pageLabel(_ index: Int) -> String {
        let page = pages[index]
        return L("Page \(index + 1), \(PanelLayout.shownTitle(page))")
    }
}

/// The page bar's outline: the touchable area without the `overhang` at its bottom.
private struct TabBarShape: InsettableShape {
    let overhang: CGFloat
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let bar = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(0, rect.height - overhang))
            .insetBy(dx: inset, dy: inset)
        return RoundedRectangle(cornerRadius: min(22, bar.height / 2, bar.width / 2), style: .continuous).path(in: bar)
    }

    func inset(by amount: CGFloat) -> TabBarShape { TabBarShape(overhang: overhang, inset: inset + amount) }
}

/// The page's number, icon and title, shown for a moment after the page changes.
struct PageTitleFlash: View {
    let index: Int
    let page: PanelPage

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: "\(index + 1)").foregroundStyle(.secondary).monospacedDigit()
            if !page.icon.isEmpty { Text(page.icon) }
            Text(PanelLayout.shownTitle(page))
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .floatingSurface()
        .accessibilityIdentifier("page-title-flash")
    }
}
