import SwiftUI

// What the app's own screens add to the widget parts (AGENTS.md › Look): the computer list, All Computers, the
// connection screen and the sheets. Everything else on them is a system List, Form, Menu or sheet.

/// Columns of one width and rows of one height: as many columns as fit at `minimum`, never more than there are
/// items, and every item in a row as tall as the tallest one, so their edges line up.
struct EvenGrid: Layout {
    let minimum: CGFloat
    var spacing: CGFloat = 16
    /// The last item takes the rest of a row that is not full.
    var fillsLastRow = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = resolved(proposal.width, count: subviews.count)
        let rows = rows(subviews, width: width)
        return CGSize(width: width, height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            for (index, width) in row.items {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: width, height: row.height))
                x += width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [(index: Int, width: CGFloat)]
        var height: CGFloat
    }

    private func resolved(_ width: CGFloat?, count: Int) -> CGFloat {
        if let width, width.isFinite { return max(width, 0) }
        return minimum * CGFloat(max(count, 1)) + spacing * CGFloat(max(count - 1, 0))
    }

    private func rows(_ subviews: Subviews, width: CGFloat) -> [Row] {
        guard !subviews.isEmpty else { return [] }
        let columns = min(max(Int((width + spacing) / (minimum + spacing)), 1), subviews.count)
        let column = max((width - spacing * CGFloat(columns - 1)) / CGFloat(columns), 0)
        return stride(from: 0, to: subviews.count, by: columns).map { start in
            let end = min(start + columns, subviews.count)
            var items = (start..<end).map { (index: $0, width: column) }
            if fillsLastRow, end == subviews.count, items.count < columns {
                items[items.count - 1].width = width - (column + spacing) * CGFloat(items.count - 1)
            }
            let height = items.map { subviews[$0.index].sizeThatFits(ProposedViewSize(width: $0.width, height: nil)).height }.max() ?? 0
            return Row(items: items, height: height)
        }
    }
}

/// Supporting text and symbols in a list row: secondary, and as strong as the title on a selected row, whose fill
/// leaves secondary text hard to read.
private struct RowDetail: ViewModifier {
    @Environment(\.backgroundProminence) private var prominence

    func body(content: Content) -> some View {
        content.foregroundStyle(prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
    }
}

/// Builds a list again when the reading direction changes: UIKit's cells keep the old one, so their text would stay
/// mirrored after a live switch from Arabic.
private struct FollowsDirection: ViewModifier {
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View { content.id(direction) }
}

extension View {
    func rowDetail() -> some View { modifier(RowDetail()) }

    /// For a List or Form that can be on screen while the language changes.
    func followsDirection() -> some View { modifier(FollowsDirection()) }

    /// The one full-width button of a sheet, standing free under the sections of its Form.
    func formAction() -> some View {
        prominentButton()
            .controlSize(.large)
            .buttonBorderShape(.capsule)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
