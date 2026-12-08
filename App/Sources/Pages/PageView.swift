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
                grid(arrangement)
            }
        }
    }

    private func grid(_ arrangement: PageArrangement) -> some View {
        let appearance = look.page(page.id)
        return PanelGridLayout(cols: arrangement.cols, rows: arrangement.rows, spacing: look.spacing(appearance)) {
            ForEach(arrangement.items) { item in
                WidgetView(context: WidgetContext(
                    connection: connection, page: page, widget: item.widget,
                    key: WidgetKey(hostID: connection.id, pageID: page.id, widgetID: item.widget.id),
                    place: item.rect, mode: arrangement.mode))
                .gridPlace(item.rect)
            }
        }
        .padding(look.pagePadding(appearance))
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
        let cols = max(1, self.cols), rows = max(1, self.rows)
        let cellW = max(0, (bounds.width - spacing * CGFloat(cols - 1)) / CGFloat(cols))
        let cellH = max(0, (bounds.height - spacing * CGFloat(rows - 1)) / CGFloat(rows))
        for subview in subviews {
            let r = subview[GridPlaceKey.self]
            let width = CGFloat(r.w) * cellW + CGFloat(max(0, r.w - 1)) * spacing
            let height = CGFloat(r.h) * cellH + CGFloat(max(0, r.h - 1)) * spacing
            let origin = CGPoint(x: bounds.minX + CGFloat(r.x) * (cellW + spacing),
                                 y: bounds.minY + CGFloat(r.y) * (cellH + spacing))
            subview.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(width: width, height: height))
        }
    }
}
