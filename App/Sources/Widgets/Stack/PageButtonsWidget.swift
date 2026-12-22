import DeskPanelKit
import SwiftUI

/// Page buttons (`pagebuttons`): a button per listed page (`options.ids`, or every page), the page shown
/// highlighted. A tap moves the panel to that page like a tap on the page bar.
struct PageButtonsWidget: View {
    let context: WidgetContext
    @Environment(\.panelNavigation) private var navigation
    @Environment(\.panelLook) private var look

    var body: some View {
        let layout = context.session.layout
        let indices = layout.map { PageButtons.pages($0, options: context.options) } ?? []
        VStack(alignment: .leading, spacing: 6) {
            if let title = context.options["title"]?.stringValue, !title.isEmpty {
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).padding(.leading, 6)
            }
            GeometryReader { proxy in
                let columns = PageButtons.columns(count: indices.count, width: proxy.size.width, height: proxy.size.height)
                let rows = max(1, (indices.count + columns - 1) / columns)
                let spacing: CGFloat = 6
                let width = (proxy.size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
                let height = max(0, (proxy.size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns), spacing: spacing) {
                    ForEach(indices, id: \.self) { index in
                        if let page = layout?.pages[index] {
                            button(page, index: index, numberOnly: width < 40).frame(height: height)
                        }
                    }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pagebuttons-\(context.widget.id)")
    }

    private func button(_ page: PanelPage, index: Int, numberOnly: Bool) -> some View {
        let selected = index == navigation.current
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            navigation.go(index)
        } label: {
            let title = Text(verbatim: page.title.isEmpty ? "\(index + 1)" : page.title)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    if !page.icon.isEmpty { Text(page.icon) }
                    title
                }
                // Where both do not fit, the title alone: two pages may have the same icon.
                if numberOnly { // no room for a title
                    Text(verbatim: "\(index + 1)").font(.caption.weight(.semibold)).minimumScaleFactor(0.5)
                } else {
                    title.minimumScaleFactor(0.8)
                }
            }
            .font(.subheadline.weight(selected ? .semibold : .medium))
            .lineLimit(1)
            .padding(.horizontal, numberOnly ? 0 : 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(selected ? AnyShapeStyle(look.onAccent) : AnyShapeStyle(.primary))
            .background(selected ? look.accentColor : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(index + 1) · \(page.title)"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("pagebutton-\(page.id)")
    }
}
