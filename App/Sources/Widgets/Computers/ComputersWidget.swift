import DeskPanelKit
import SwiftUI

/// What the Computers widget (`pcswitch`) may do in its window: the paired computers and the window's own
/// `HostPicker` (navigation state only), plus the pairing sheet. Set by `RootView` and handed to each page by
/// `HostPanelView`, since every page is its own hosting controller.
struct ComputerSwitch {
    let registry: HostRegistry
    let picker: HostPicker
    let pair: () -> Void
}

private struct ComputerSwitchKey: EnvironmentKey {
    static let defaultValue: ComputerSwitch? = nil
}

extension EnvironmentValues {
    var computerSwitch: ComputerSwitch? {
        get { self[ComputerSwitchKey.self] }
        set { self[ComputerSwitchKey.self] = newValue }
    }
}

/// Computers (`pcswitch`): the computers this phone is paired with; a tap shows that computer in this window, as
/// the computer menu in the title does (MC-2). It sends nothing to any computer. With one computer it offers to pair
/// another, as upstream asks for a second one before it switches.
struct ComputersWidget: View {
    let context: WidgetContext
    @Environment(\.computerSwitch) private var computerSwitch
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let options = ComputerSwitchOptions(context.options)
        // the stock minimum is 2 × 1: in small cells a single menu button takes the list's place
        Group {
            if ComputerSwitchOptions.isCompact(context.place) { compact(options) } else { full(options) }
        }
        .widgetInsets(compact: true)
        .accessibilityIdentifier("computers-widget")
    }

    @ViewBuilder
    private func full(_ options: ComputerSwitchOptions) -> some View {
        VStack(alignment: .leading, spacing: space.isCompact ? 6 : 10) {
            switch options.title {
            case .standard: header(L("Computers"))
            case .none: EmptyView()
            case let .custom(title): header(title)
            }
            if let computerSwitch {
                TimelineView(.periodic(from: .now, by: 2)) { timeline in
                    content(computerSwitch, at: timeline.date)
                }
            }
        }
    }

    private func header(_ title: String) -> some View {
        WidgetHeader(title: title, symbol: "desktopcomputer", tint: look.accentColor).padding(.horizontal, 2)
    }

    /// One button: a menu of the computers (the shown one checked), or Pair with a single computer. A title the
    /// computer's editor set stays above the shown computer's name; the standard "Computers" is left out for room.
    @ViewBuilder
    private func compact(_ options: ComputerSwitchOptions) -> some View {
        if let computerSwitch {
            let choices = computerSwitch.picker.choices(in: computerSwitch.registry, at: .now)
            if ComputerSwitchOptions.offersSwitching(choices) {
                Menu {
                    ForEach(choices) { choice in
                        Button {
                            computerSwitch.picker.select(choice.id)
                        } label: {
                            Text(verbatim: choice.name)
                            Text(choice.phase.title)
                            Image(systemName: choice.isShown ? "checkmark" : "desktopcomputer")
                        }
                    }
                } label: {
                    compactLabel(options, text: choices.first(where: \.isShown)?.name ?? "", symbol: "desktopcomputer", opens: true)
                }
                .accessibilityIdentifier("computers-menu")
            } else {
                Button(action: computerSwitch.pair) {
                    compactLabel(options, text: L("Pair Another Computer"), symbol: "plus", opens: false)
                }
            }
        }
    }

    /// The compact widget's one button, with the chevrons of a menu when it `opens` one.
    private func compactLabel(_ options: ComputerSwitchOptions, text: String, symbol: String, opens: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if case let .custom(title) = options.title, space.size.height >= 60 {
                Text(verbatim: title).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(look.accentColor)
                Text(verbatim: text).fontWeight(.semibold)
                if opens {
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }
            }
            .font(.footnote)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(look.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func content(_ computerSwitch: ComputerSwitch, at now: Date) -> some View {
        let choices = computerSwitch.picker.choices(in: computerSwitch.registry, at: now)
        if ComputerSwitchOptions.offersSwitching(choices) {
            ComputerTiles(choices: choices) { computerSwitch.picker.select($0) }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let only = choices.first {
                    Text(verbatim: only.name).font(.headline).lineLimit(1).padding(.horizontal, 2)
                }
                Spacer(minLength: 0)
                Button(action: computerSwitch.pair) {
                    Label("Pair Another Computer", systemImage: "plus").foregroundStyle(look.accentColor).minimumScaleFactor(0.7)
                }
                .font(.subheadline)
                .buttonStyle(CapsuleControlStyle(tint: look.accentColor))
                .frame(maxHeight: 40)
            }
        }
    }
}

/// One button per paired computer, the one shown in this window filled with the accent. Whole rows only; the others
/// by scrolling.
private struct ComputerTiles: View {
    let choices: [HostPicker.Choice]
    let select: (HostID) -> Void
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space
    @ScaledMetric(relativeTo: .subheadline) private var tileWidth: CGFloat = 118

    var body: some View {
        // As many side by side as have room, else one below the other.
        let columns = max(1, min(choices.count, Int((space.size.width - 14) / (tileWidth + 6))))
        let rows = stride(from: 0, to: choices.count, by: columns).map { Array(choices[$0..<min($0 + columns, choices.count)]) }
        // Name and state on one line where two rows of taller tiles have no room.
        let oneLine = rows.count > 1 && space.size.height < 120
        WidgetRows(data: IndexedRow.rows(rows), spacing: 6, scrolls: true) { row in
            HStack(spacing: 6) {
                ForEach(row.value) { tile($0, oneLine: oneLine) }
                ForEach(row.value.count..<columns, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
        }
    }

    private func tile(_ choice: HostPicker.Choice, oneLine: Bool) -> some View {
        let layout = oneLine ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
        return Button { select(choice.id) } label: {
            layout {
                Text(verbatim: choice.name).font(.subheadline.weight(.semibold))
                if oneLine { Spacer(minLength: 0) }
                HStack(spacing: 4) {
                    Image(systemName: "circle.fill").imageScale(.small).font(.caption)
                        .foregroundStyle(choice.isShown ? AnyShapeStyle(look.onAccent) : choice.phase == .online ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                        .accessibilityHidden(true)
                    Text(choice.phase.title).font(.caption).opacity(0.8)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, oneLine ? 10 : 7)
            .foregroundStyle(choice.isShown ? AnyShapeStyle(look.onAccent) : AnyShapeStyle(.primary))
            .background(choice.isShown ? look.accentColor : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(choice.isShown ? .isSelected : [])
        .accessibilityIdentifier("computers-\(choice.name)")
    }
}
