import DeskPanelKit
import SwiftUI

/// The paired computers (MC-1) and the window's own choice among them (MC-2): tap to show one, swipe or long-press to
/// forget one or open its connection settings. With two or more, All Computers (P2) shows them all at once.
struct HostListView: View {
    let registry: HostRegistry
    let picker: HostPicker
    /// The list is the whole window (iPhone): with no computer paired it welcomes the user itself.
    var fillsWindow = false
    @Binding var selection: SidebarItem?
    let pair: () -> Void
    let settings: (HostID) -> Void
    let forget: (HostID) -> Void
    @State private var confirmForget: HostConnection?

    var body: some View {
        List(selection: $selection) {
            if registry.connections.count >= 2 {
                Section {
                    NavigationLink(value: SidebarItem.allComputers) {
                        AllComputersRow(registry: registry)
                    }
                    .accessibilityIdentifier("all-computers-row")
                }
            }
            ForEach(registry.connections) { connection in
                NavigationLink(value: SidebarItem.computer(connection.id)) {
                    HostRow(connection: connection, note: note(for: connection))
                }
                .accessibilityIdentifier("host-row-\(connection.credentials.name)")
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        confirmForget = connection
                    } label: {
                        Label("Forget", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button {
                        settings(connection.id)
                    } label: {
                        Label("Connection Settings", systemImage: "network")
                    }
                    Button(role: .destructive) {
                        confirmForget = connection
                    } label: {
                        Label("Forget This Computer", systemImage: "trash")
                    }
                }
            }
        }
        .followsDirection()
        .overlay {
            if registry.connections.isEmpty, fillsWindow {
                WelcomeView(pair: pair)
            } else if registry.connections.isEmpty {
                ContentUnavailableView("No Computers", systemImage: "desktopcomputer",
                                       description: Text("Tap + to pair one."))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: pair) {
                    Label("Pair a Computer", systemImage: "plus")
                }
                .accessibilityIdentifier("pair-button")
            }
        }
        .confirmationDialog(L("Forget \(confirmForget?.credentials.name ?? "")?"),
                            isPresented: Binding(get: { confirmForget != nil }, set: { if !$0 { confirmForget = nil } }),
                            titleVisibility: .visible, presenting: confirmForget) { connection in
            Button("Forget", role: .destructive) { forget(connection.id) }
        } message: { _ in
            Text("Its key, addresses and this device's widget data for it are deleted. You can pair it again from the computer's settings.")
        }
    }

    /// Why a row is not simply "shown": the window shows another computer in place of the user's pick.
    private func note(for connection: HostConnection) -> String? {
        guard picker.isFailedOver else { return nil }
        if connection.id == picker.pick { return L("Your pick · back when it answers") }
        if connection.id == picker.shown { return L("Shown while your pick is not answering") }
        return nil
    }
}

/// The All Computers entry: how many computers answer and how many things wait.
struct AllComputersRow: View {
    let registry: HostRegistry

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { context in
            let overviews = registry.connections.map { $0.overview(at: context.date) }
            let online = overviews.filter { $0.phase == .online }.count
            let waiting = overviews.reduce(0) { $0 + $1.attentionCount }
            SidebarRow(symbol: "square.split.2x1", title: L("All Computers"), attention: waiting) {
                Text(waiting > 0 ? L("\(online) of \(overviews.count) online · \(waiting) waiting")
                                 : L("\(online) of \(overviews.count) online"))
            }
        }
    }
}

/// A row of the computer list: a symbol, a name and a line of status. Its colors follow the selection's fill.
private struct SidebarRow<Status: View>: View {
    let symbol: String
    let title: String
    var attention = 0
    @ViewBuilder let status: () -> Status
    @Environment(\.backgroundProminence) private var prominence
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var symbolWidth: CGFloat = 34

    var body: some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: symbol)
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
                    .frame(width: symbolWidth)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                status().font(.subheadline).rowDetail()
            }
            if attention > 0, !typeSize.isAccessibilitySize {
                Spacer(minLength: 4)
                AttentionCount(count: attention).font(.title3).accessibilityHidden(true)
            }
        }
        // The selection is filled with the accent, which is light in dark mode: white text does not read on it.
        .foregroundStyle(selected && colorScheme == .dark ? Color.black : selected ? .white : .primary)
        .padding(.vertical, 6)
    }

    private var selected: Bool { prominence == .increased }
}

struct HostRow: View {
    let connection: HostConnection
    var note: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let phase = connection.phase(at: context.date)
            SidebarRow(symbol: icon, title: connection.credentials.name) {
                // The load moves under the state at accessibility text sizes.
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    HStack(spacing: 6) {
                        StatusDot(phase: phase)
                        Text(phase.title)
                    }
                    if phase == .online || phase == .stale, let cpu = connection.state?.pc?.cpu {
                        if !typeSize.isAccessibilitySize { Text(verbatim: "·") }
                        Text(verbatim: "\(L("CPU")) \(Format.percent(cpu))").monospacedDigit()
                    }
                }
                .lineLimit(1)
                if let note {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "arrow.triangle.swap").accessibilityHidden(true)
                        Text(note).lineLimit(2)
                    }
                    .font(.footnote)
                }
            }
        }
    }

    private var icon: String {
        switch connection.state?.os {
        case "macos": return "desktopcomputer"
        case "windows", "linux": return "pc"
        default: return "desktopcomputer"
        }
    }
}

struct StatusDot: View {
    let phase: HostPhase
    /// On a selected row's fill a ring keeps the color apart from it.
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        Circle()
            .fill(phase.color)
            .frame(width: 8, height: 8)
            .overlay { if prominence == .increased { Circle().inset(by: -1.5).stroke(.primary, lineWidth: 1.5) } }
            .accessibilityHidden(true)
    }
}

extension HostPhase {
    var title: String {
        switch self {
        case .connecting: return L("Connecting")
        case .online: return L("Online")
        case .stale: return L("Stale")
        case .offline: return L("Offline")
        case .unauthorized: return L("Not authorized")
        }
    }

    var color: Color {
        switch self {
        case .connecting: return .gray
        case .online: return .green
        case .stale: return .orange
        case .offline: return .red
        case .unauthorized: return .purple
        }
    }
}
