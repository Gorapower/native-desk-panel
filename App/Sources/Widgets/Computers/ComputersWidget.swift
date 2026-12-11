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

    var body: some View {
        let options = ComputerSwitchOptions(context.options)
        // the stock minimum is 2 × 1: in small cells a single menu button takes the list's place
        Group {
            if ComputerSwitchOptions.isCompact(context.place) { compact(options) } else { full(options) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(8)
        .accessibilityIdentifier("computers-widget")
    }

    @ViewBuilder
    private func full(_ options: ComputerSwitchOptions) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch options.title {
            case .standard: Text("Computers").font(.caption.weight(.semibold))
            case .none: EmptyView()
            case let .custom(title): Text(verbatim: title).font(.caption.weight(.semibold))
            }
            if let computerSwitch {
                TimelineView(.periodic(from: .now, by: 2)) { timeline in
                    content(computerSwitch, at: timeline.date)
                }
            }
        }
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
                    VStack(spacing: 1) {
                        if case let .custom(title) = options.title {
                            Text(verbatim: title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        Label { Text(verbatim: choices.first(where: \.isShown)?.name ?? "") } icon: { Image(systemName: "desktopcomputer") }
                            .font(.subheadline.weight(.semibold))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .accessibilityIdentifier("computers-menu")
            } else {
                Button(action: computerSwitch.pair) {
                    VStack(spacing: 1) {
                        if case let .custom(title) = options.title {
                            Text(verbatim: title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        Label("Pair Another Computer", systemImage: "plus")
                            .font(.caption)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ computerSwitch: ComputerSwitch, at now: Date) -> some View {
        let choices = computerSwitch.picker.choices(in: computerSwitch.registry, at: now)
        if ComputerSwitchOptions.offersSwitching(choices) {
            ScrollView {
                FlowButtons(choices: choices, accent: look.accentColor) { computerSwitch.picker.select($0) }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if let only = choices.first {
                    Label { Text(verbatim: only.name) } icon: { Image(systemName: "desktopcomputer") }
                        .font(.subheadline)
                        .lineLimit(1)
                }
                Button(action: computerSwitch.pair) {
                    Label("Pair Another Computer", systemImage: "plus")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

/// One button per paired computer, the one shown in this window highlighted.
private struct FlowButtons: View {
    let choices: [HostPicker.Choice]
    let accent: Color
    let select: (HostID) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 6)], spacing: 6) {
            ForEach(choices) { choice in
                Button {
                    select(choice.id)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label { Text(verbatim: choice.name).lineLimit(1) } icon: { Image(systemName: "desktopcomputer") }
                            .font(.subheadline.weight(choice.isShown ? .semibold : .regular))
                        Text(choice.phase.title)
                            .font(.caption2)
                            .foregroundStyle(choice.isShown ? Color.white.opacity(0.85) : Color.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(choice.isShown ? Color.white : Color.primary)
                    .background(choice.isShown ? accent : Color.secondary.opacity(0.15),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(choice.isShown ? .isSelected : [])
                .accessibilityIdentifier("computers-\(choice.name)")
            }
        }
    }
}
