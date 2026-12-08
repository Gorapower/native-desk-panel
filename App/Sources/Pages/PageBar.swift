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

    var body: some View {
        stack {
            if pages.count > 1 {
                if expanded {
                    ScrollView(vertical ? .vertical : .horizontal, showsIndicators: false) {
                        stack { ForEach(pages.indices, id: \.self) { barButton($0) } }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    ViewThatFits(in: vertical ? .vertical : .horizontal) {
                        stack { ForEach(pages.indices, id: \.self) { dot($0) } }
                        counter
                    }
                }
            }
            Button(action: openOverview) {
                Image(systemName: "square.grid.2x2")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Overview")
            .accessibilityIdentifier("overview-button")
        }
        .padding(.horizontal, vertical ? 4 : 10)
        .padding(.vertical, vertical ? 10 : 2)
        .background(.ultraThinMaterial, in: Capsule())
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in touched() })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("page-bar")
    }

    @ViewBuilder
    private func stack<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if vertical {
            VStack(spacing: 2, content: content)
        } else {
            HStack(spacing: 2, content: content)
        }
    }

    private func dot(_ index: Int) -> some View {
        Button { select(index) } label: {
            Circle()
                .fill(index == current ? Color.primary : Color.secondary.opacity(0.45))
                .frame(width: index == current ? 8 : 6, height: index == current ? 8 : 6)
                .frame(width: 14, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pageLabel(index))
        .accessibilityAddTraits(index == current ? .isSelected : [])
        .accessibilityIdentifier("page-dot-\(index)")
    }

    /// Used when the dots do not fit: "3 / 33" with previous and next.
    private var counter: some View {
        stack {
            Button { select((current - 1 + pages.count) % pages.count) } label: {
                Image(systemName: vertical ? "chevron.up" : "chevron.left").frame(width: 28, height: 28)
            }
            .accessibilityLabel("Previous Page")
            Text(verbatim: "\(current + 1) / \(pages.count)")
                .font(.footnote.monospacedDigit())
                .fixedSize()
            Button { select((current + 1) % pages.count) } label: {
                Image(systemName: vertical ? "chevron.down" : "chevron.right").frame(width: 28, height: 28)
            }
            .accessibilityLabel("Next Page")
        }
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
                        title.font(.caption2.weight(selected ? .semibold : .regular))
                    }
                    .frame(width: PageBar.verticalTabWidth)
                } else {
                    HStack(spacing: 4) {
                        if !page.icon.isEmpty { Text(page.icon) }
                        title
                    }
                    .padding(.horizontal, 10)
                }
            }
            .font(.footnote.weight(selected ? .semibold : .regular))
            .padding(.vertical, 6)
            .background(selected ? Color.accentColor.opacity(0.2) : .clear, in: Capsule())
            .contentShape(Capsule())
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
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
        .accessibilityIdentifier("page-title-flash")
    }
}
