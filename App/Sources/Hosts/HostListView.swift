import DeskPanelKit
import SwiftUI

/// The paired computers (MC-1) and the window's own choice among them (MC-2): tap to show one, swipe or long-press to
/// forget one or open its connection settings.
struct HostListView: View {
    let registry: HostRegistry
    let picker: HostPicker
    @Binding var selection: HostID?
    let pair: () -> Void
    let settings: (HostID) -> Void
    let forget: (HostID) -> Void
    @State private var confirmForget: HostConnection?

    var body: some View {
        List(selection: $selection) {
            ForEach(registry.connections) { connection in
                NavigationLink(value: connection.id) {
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
        .overlay {
            if registry.connections.isEmpty {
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

struct HostRow: View {
    let connection: HostConnection
    var note: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let phase = connection.phase(at: context.date)
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(connection.credentials.name)
                        .font(.headline)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        StatusDot(phase: phase)
                        Text(phase.title)
                        if phase == .online || phase == .stale, let cpu = connection.state?.pc?.cpu {
                            Text(L("· CPU \(Format.percent(cpu))"))
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    if let note {
                        Label(note, systemImage: "arrow.triangle.swap")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .lineLimit(2)
                    }
                }
            }
            .padding(.vertical, 4)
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

    var body: some View {
        Circle()
            .fill(phase.color)
            .frame(width: 8, height: 8)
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
