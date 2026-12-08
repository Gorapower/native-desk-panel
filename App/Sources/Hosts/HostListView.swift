import DeskPanelKit
import SwiftUI

struct HostListView: View {
    let registry: HostRegistry
    @Binding var selection: HostID?
    let pair: () -> Void

    var body: some View {
        List(selection: $selection) {
            ForEach(registry.connections) { connection in
                NavigationLink(value: connection.id) {
                    HostRow(connection: connection)
                }
                .accessibilityIdentifier("host-row-\(connection.credentials.name)")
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
    }
}

struct HostRow: View {
    let connection: HostConnection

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
                            Text("· CPU \(Format.percent(cpu))")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        case .connecting: return "Connecting"
        case .online: return "Online"
        case .stale: return "Stale"
        case .offline: return "Offline"
        case .unauthorized: return "Not authorized"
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
