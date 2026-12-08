import DeskPanelKit
import SwiftUI

/// One computer's connection settings (PT-6): the addresses from the pairing, the one found on this network, the
/// addresses typed here (tried first), and the search of this device's network for the computer's certificate.
struct ConnectionSettingsView: View {
    let registry: HostRegistry
    let connection: HostConnection
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var message: String?
    @State private var searchTask: Task<Void, Never>?

    init(registry: HostRegistry, connection: HostConnection) {
        self.registry = registry
        self.connection = connection
        _text = State(initialValue: connection.credentials.manualHosts.joined(separator: ", "))
    }

    var body: some View {
        @Bindable var search = registry.addressSearch
        let credentials = connection.credentials
        let searching = search.searching == connection.id
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Answering at", value: connection.activeAddress ?? L("No answer yet"))
                    LabeledContent("Port", value: String(credentials.port))
                }
                Section {
                    ForEach(credentials.hosts, id: \.self) { Text($0).monospaced() }
                } header: {
                    Text("From the pairing")
                }
                Section("Found on this network") {
                    Text(credentials.foundHost ?? L("None")).monospaced()
                }
                Section {
                    TextField("192.168.1.20, desk.local", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .monospaced()
                        .accessibilityIdentifier("manual-hosts-field")
                        .onSubmit(save)
                    Button("Save Addresses", action: save)
                        .disabled(text == credentials.manualHosts.joined(separator: ", "))
                        .accessibilityIdentifier("manual-hosts-save")
                } header: {
                    Text("Your addresses")
                } footer: {
                    Text("Up to 8 IPv4 addresses or host names, separated by commas. They are tried first. The computer must still show its paired certificate before this device sends its key.")
                }
                Section {
                    Button {
                        startSearch()
                    } label: {
                        HStack {
                            Text(searching ? L("Searching This Network…") : L("Search This Network"))
                            if searching {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(search.searching != nil)
                    .accessibilityIdentifier("search-network")
                    Toggle("Search Automatically", isOn: $search.searchesAutomatically)
                        .accessibilityIdentifier("search-automatically")
                } header: {
                    Text("Search")
                } footer: {
                    Text("Looks for this computer's certificate on this device's Wi-Fi network (at most the 254 addresses around this device), without sending its key. The automatic search runs when every address of the shown computer fails, at most every 45 seconds and less often after misses. It is off by default because trying every address of a network can trip alarms on office and school networks.")
                }
                if let message {
                    Section {
                        Text(message)
                            .accessibilityIdentifier("connection-settings-message")
                    }
                }
            }
            .navigationTitle(credentials.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onDisappear { searchTask?.cancel() }
    }

    private func save() {
        do {
            if let list = try registry.setManualHosts(text, for: connection.id) {
                text = list.joined(separator: ", ")
                message = list.isEmpty ? L("Typed addresses cleared.") : L("Saved. Reconnecting…")
            } else {
                message = L("Enter up to 8 IPv4 addresses or host names, without https:// or a port.")
            }
        } catch {
            message = L("The addresses could not be saved in the Keychain (\(error)).")
        }
    }

    private func startSearch() {
        message = nil
        let id = connection.id
        searchTask = Task {
            let found = await registry.searchAddress(for: id, automatic: false)
            guard !Task.isCancelled else { return }
            message = found.map { L("Found at \($0). Reconnecting…") } ?? L("Not found on this network.")
        }
    }
}
