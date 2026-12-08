import DeskPanelKit
import SwiftUI

/// Page buttons (`pagebuttons`): a button per listed page (`options.ids`, or every page), the page shown
/// highlighted. A tap moves the panel to that page like a tap on the page bar.
struct PageButtonsWidget: View {
    let context: WidgetContext
    @Environment(\.panelNavigation) private var navigation

    var body: some View {
        let layout = context.session.layout
        let indices = layout.map { PageButtons.pages($0, options: context.options) } ?? []
        VStack(alignment: .leading, spacing: 6) {
            if let title = context.options["title"]?.stringValue, !title.isEmpty {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            }
            GeometryReader { proxy in
                let columns = PageButtons.columns(count: indices.count, width: proxy.size.width, height: proxy.size.height)
                let rows = max(1, (indices.count + columns - 1) / columns)
                let spacing: CGFloat = 6
                let height = max(0, (proxy.size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns), spacing: spacing) {
                    ForEach(indices, id: \.self) { index in
                        if let page = layout?.pages[index] {
                            button(page, index: index).frame(height: height)
                        }
                    }
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pagebuttons-\(context.widget.id)")
    }

    private func button(_ page: PanelPage, index: Int) -> some View {
        let selected = index == navigation.current
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            navigation.go(index)
        } label: {
            HStack(spacing: 6) {
                if !page.icon.isEmpty { Text(page.icon) }
                Text(page.title.isEmpty ? "\(index + 1)" : page.title).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.subheadline.weight(selected ? .semibold : .regular))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(selected ? Color.accentColor.opacity(0.25) : Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(index + 1) · \(page.title)"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("pagebutton-\(page.id)")
    }
}
