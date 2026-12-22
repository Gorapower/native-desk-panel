import DeskPanelKit
import SwiftUI

/// One page of one host, arranged for the space it is given (`PageArrangement`: 12 × 6 or tablet rows in
/// landscape, packed or the page's own layout upright).
struct PageView: View {
    let connection: HostConnection
    let page: PanelPage
    let tabletRows: Bool
    /// Space kept free for a docked page bar on this edge.
    var reserved: EdgeInsets = EdgeInsets()
    /// A long press on an empty spot (the overview).
    var onLongPress: () -> Void = {}
    @Environment(\.panelLook) private var look

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let arrangement = PageArrangement(page: page, width: size.width, height: size.height,
                                              tabletRows: tabletRows, isKnown: WidgetCatalog.isKnown)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.55, perform: onLongPress)
                grid(arrangement, size: size)
            }
        }
    }

    private func grid(_ arrangement: PageArrangement, size: CGSize) -> some View {
        let appearance = look.page(page.id)
        let padding = look.pagePadding(appearance)
        let layout = PanelGridLayout(cols: arrangement.cols, rows: arrangement.rows, spacing: look.spacing(appearance))
        let cell = layout.cell(in: CGSize(width: size.width - padding.leading - padding.trailing - reserved.leading - reserved.trailing,
                                          height: size.height - padding.top - padding.bottom - reserved.top - reserved.bottom))
        return layout {
            ForEach(arrangement.items) { item in
                WidgetView(context: WidgetContext(
                    connection: connection, page: page, widget: item.widget,
                    key: WidgetKey(hostID: connection.id, pageID: page.id, widgetID: item.widget.id),
                    place: item.rect, mode: arrangement.mode))
                .environment(\.widgetSpace, WidgetSpace(size: layout.size(of: item.rect, cell: cell), cell: cell))
                .gridPlace(item.rect)
            }
        }
        .modifier(PageTypeSize(cell: cell))
        .padding(padding)
        .padding(reserved)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("page-\(page.id)")
        .accessibilityValue(Text(verbatim: "\(arrangement.mode.rawValue) \(arrangement.cols)x\(arrangement.rows)"))
    }
}

enum PageMetrics {
    static let spacing: CGFloat = 8
    /// 14 pt each side, 10 pt top, 17 pt bottom: the page padding the grid's aspect rules assume.
    static let padding = EdgeInsets(top: 10, leading: 14, bottom: 17, trailing: 14)
}

private struct GridPlaceKey: LayoutValueKey {
    static let defaultValue = GridRect(x: 0, y: 0, w: 1, h: 1)
}

extension View {
    func gridPlace(_ rect: GridRect) -> some View { layoutValue(key: GridPlaceKey.self, value: rect) }
}

/// Places each subview on its cells of a `cols` × `rows` grid that fills the space offered.
struct PanelGridLayout: Layout {
    let cols: Int
    let rows: Int
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 180))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cell = cell(in: bounds.size)
        for subview in subviews {
            let r = subview[GridPlaceKey.self]
            let origin = CGPoint(x: bounds.minX + CGFloat(r.x) * (cell.width + spacing),
                                 y: bounds.minY + CGFloat(r.y) * (cell.height + spacing))
            subview.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(size(of: r, cell: cell)))
        }
    }

    /// One cell of the grid filling `size`.
    func cell(in size: CGSize) -> CGSize {
        let cols = CGFloat(max(1, cols)), rows = CGFloat(max(1, rows))
        return CGSize(width: max(0, (size.width - spacing * (cols - 1)) / cols),
                      height: max(0, (size.height - spacing * (rows - 1)) / rows))
    }

    /// The size of a widget covering `rect`.
    func size(of rect: GridRect, cell: CGSize) -> CGSize {
        CGSize(width: CGFloat(rect.w) * cell.width + CGFloat(max(0, rect.w - 1)) * spacing,
               height: CGFloat(rect.h) * cell.height + CGFloat(max(0, rect.h - 1)) * spacing)
    }
}
