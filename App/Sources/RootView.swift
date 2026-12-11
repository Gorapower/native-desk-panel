import DeskPanelKit
import SwiftUI

/// Sidebar of paired computers and the shown computer's pages. On iPhone the split view collapses to a stack.
/// Which computer this window shows is the window's own `HostPicker` (navigation state only): every detail view and
/// control is given its own `HostConnection`, and another window could show another computer.
struct RootView: View {
    let registry: HostRegistry
    @State private var picker = HostPicker()
    /// The user's pick, restored per window.
    @SceneStorage("pickedHost") private var storedPick: String?
    @State private var restored = false
    @State private var pairing: PairingRequest?
    @State private var settingsFor: HostID?
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic

    /// The language the shown computer's config selects (`display.language`); nil follows the system.
    private var shownLanguage: String? {
        picker.shown.flatMap { registry.connection(for: $0) }
            .flatMap { Localization.hostLanguage(config: $0.session.config?.config) }
    }

    var body: some View {
        // Set before the views below read their texts; views showing `L(_:)` texts draw again when it changes
        // (`Localization.changes`), so a language change keeps the panel and its state.
        let language = shownLanguage
        let _ = Localization.setOverrideLanguage(language)
        NavigationSplitView(columnVisibility: $columnVisibility) {
            HostListView(
                registry: registry,
                picker: picker,
                selection: Binding(get: { picker.shown }, set: { picker.select($0) }),
                pair: { pairing = PairingRequest(link: nil) },
                settings: { settingsFor = $0 },
                forget: forget
            )
            .navigationTitle("Computers")
            // with no computer open, the list says which computers are asking (S8); one open shows it above its pages
            .safeAreaInset(edge: .top, spacing: 0) {
                if picker.shown == nil { OtherHostPromptsBanner(registry: registry, picker: picker) }
            }
        } detail: {
            if let id = picker.shown, let connection = registry.connection(for: id) {
                HostPanelView(connection: connection, forget: { forget(id) }, showComputers: {
                    picker.select(nil)
                    columnVisibility = .all // the list is in the sidebar, which may be hidden
                })
                // the connection object, not only its id: re-pairing a computer replaces its connection under the same id
                .id(ObjectIdentifier(connection))
                // the Computers widget (`pcswitch`) switches this window's computer, as the title menu does
                .environment(\.computerSwitch, ComputerSwitch(registry: registry, picker: picker,
                                                               pair: { pairing = PairingRequest(link: nil) }))
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        FailoverBanner(registry: registry, picker: picker)
                        OtherHostPromptsBanner(registry: registry, picker: picker)
                    }
                }
                .toolbarTitleMenu {
                    ComputerPickerMenu(registry: registry, picker: picker,
                                       pair: { pairing = PairingRequest(link: nil) },
                                       settings: { settingsFor = $0 })
                }
            } else if registry.connections.isEmpty {
                WelcomeView { pairing = PairingRequest(link: nil) }
            } else {
                ContentUnavailableView("Select a Computer", systemImage: "desktopcomputer",
                                       description: Text("Choose a paired computer to see its pages."))
            }
        }
        .sheet(item: $pairing) { request in
            PairingSheet(initialLink: request.link) { credentials in
                do {
                    let connection = try registry.add(credentials)
                    picker.select(connection.id)
                    return nil
                } catch {
                    return L("The pairing worked, but it could not be saved in the Keychain (\(error)).")
                }
            }
        }
        .sheet(item: $settingsFor) { id in
            if let connection = registry.connection(for: id) {
                ConnectionSettingsView(registry: registry, connection: connection)
            }
        }
        .onOpenURL { url in
            if let link = PairLink(url: url) { pairing = PairingRequest(link: link) }
        }
        .onAppear {
            guard !restored else { return }
            restored = true
            picker.select(storedPick.map(HostID.init))
            // Before the registry has loaded, the change of `hostIDs` below does this.
            if !registry.hostIDs.isEmpty { picker.hostsChanged(registry.hostIDs) }
        }
        .onChange(of: picker.pick) { _, pick in
            storedPick = pick?.rawValue
        }
        .onChange(of: registry.hostIDs) { _, ids in
            picker.hostsChanged(ids)
            if picker.pick == nil, ids.count == 1 { picker.select(ids.first) }
        }
        // The failover rules, about once a second while the app is in the foreground.
        .task(id: registry.isActive) {
            guard registry.isActive else { return }
            picker.resumed()
            while !Task.isCancelled {
                picker.update(in: registry, at: .now)
                // The computer on screen first, then the user's pick (one search runs at a time).
                registry.searchAutomaticallyIfNeeded(among: [picker.shown, picker.pick].compactMap { $0 })
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onChange(of: registry.cableConnectedIDs) { old, ids in
            // The cable wins: a computer whose agent just reached this phone over USB is shown when nothing else
            // was chosen. An explicit choice is never changed.
            if picker.pick == nil, let plugged = ids.first(where: { !old.contains($0) }) { picker.select(plugged) }
        }
        .panelLanguage(language)
        // The panel on screen hides the status bar (`display.orientation`'s full screen, DS-17).
        .statusBarHidden(PanelChrome.shared.statusBarHidden)
        .alert("Paired computers unavailable", isPresented: .constant(registry.loadError != nil)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(registry.loadError ?? "")
        }
    }

    private func forget(_ id: HostID) {
        try? registry.remove(id)
        picker.hostsChanged(registry.hostIDs)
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
