import DeskPanelKit
import SwiftUI

/// Sidebar of paired computers and the selected computer's metrics. On iPhone the split view collapses to a stack.
/// The selection is only navigation state: every detail view and control is given its own `HostConnection`.
struct RootView: View {
    let registry: HostRegistry
    @State private var selection: HostID?
    @State private var pairing: PairingRequest?
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            HostListView(registry: registry, selection: $selection) {
                pairing = PairingRequest(link: nil)
            }
            .navigationTitle("Computers")
        } detail: {
            if let id = selection, let connection = registry.connection(for: id) {
                HostDetailView(connection: connection) {
                    forget(id)
                }
                .id(id)
            } else if registry.connections.isEmpty {
                WelcomeView { pairing = PairingRequest(link: nil) }
            } else {
                ContentUnavailableView("Select a Computer", systemImage: "desktopcomputer",
                                       description: Text("Choose a paired computer to see its status."))
            }
        }
        .sheet(item: $pairing) { request in
            PairingSheet(initialLink: request.link) { credentials in
                do {
                    let connection = try registry.add(credentials)
                    selection = connection.id
                    return nil
                } catch {
                    return "The pairing worked, but it could not be saved in the Keychain (\(error))."
                }
            }
        }
        .onOpenURL { url in
            if let link = PairLink(url: url) { pairing = PairingRequest(link: link) }
        }
        .onChange(of: registry.hostIDs) { _, ids in
            if selection == nil, ids.count == 1 { selection = ids.first }
        }
        .onChange(of: registry.cableConnectedIDs) { old, ids in
            // The cable wins: a computer whose agent just reached this phone over USB is shown when nothing else
            // was chosen. An explicit choice is never changed.
            if selection == nil, let plugged = ids.first(where: { !old.contains($0) }) { selection = plugged }
        }
        .alert("Paired computers unavailable", isPresented: .constant(registry.loadError != nil)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(registry.loadError ?? "")
        }
    }

    private func forget(_ id: HostID) {
        try? registry.remove(id)
        if selection == id { selection = registry.hostIDs.first }
    }
}

struct PairingRequest: Identifiable {
    let id = UUID()
    let link: PairLink?
}

struct WelcomeView: View {
    let pair: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("No Computers Paired", systemImage: "desktopcomputer.and.arrow.down")
        } description: {
            Text("Native Desk Panel shows live status from computers running the PhoneBox desktop agent. Pair one over Wi-Fi to begin.")
        } actions: {
            Button("Pair a Computer", action: pair)
                .buttonStyle(.borderedProminent)
        }
    }
}
