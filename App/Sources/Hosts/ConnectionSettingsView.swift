import DeskPanelKit
import SwiftUI

/// One computer's connection settings (PT-6): the addresses from the pairing, the one found on this network, the
/// addresses typed here (tried first), and the search of this device's network for the computer's certificate.
struct ConnectionSettingsView: View {
    let registry: HostRegistry
    let connection: HostConnection
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var message: Message?
    @State private var searchTask: Task<Void, Never>?

    /// The answer to the last thing done here, shown right under its button.
    private struct Message {
        enum Place { case addresses, search }
        let place: Place
        let text: String
        var failed = false
    }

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
                Section("From the pairing") {
                    ForEach(credentials.hosts, id: \.self) { Text(verbatim: $0).monospacedDigit() }
                }
                Section("Found on this network") {
                    if let found = credentials.foundHost {
                        Text(verbatim: found).monospacedDigit()
                    } else {
                        Text("None").foregroundStyle(.secondary)
                    }
                }
                Section {
                    TextField("192.168.1.20, desk.local", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityIdentifier("manual-hosts-field")
                        .onSubmit(save)
                    Button("Save Addresses", action: save)
                        .disabled(text == credentials.manualHosts.joined(separator: ", "))
                        .accessibilityIdentifier("manual-hosts-save")
                    answer(at: .addresses)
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
                    answer(at: .search)
                } header: {
                    Text("Search")
                } footer: {
                    Text("Looks for this computer's certificate on this device's Wi-Fi network (at most the 254 addresses around this device), without sending its key. The automatic search runs when every address of the shown computer fails, at most every 45 seconds and less often after misses. It is off by default because trying every address of a network can trip alarms on office and school networks.")
                }
            }
            .contentMargins(.top, 12, for: .scrollContent)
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

    @ViewBuilder
    private func answer(at place: Message.Place) -> some View {
        if let message, message.place == place {
            Label {
                Text(message.text)
            } icon: {
                Image(systemName: message.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(message.failed ? .orange : .green)
            }
            .font(.subheadline)
            .accessibilityIdentifier("connection-settings-message")
        }
    }

    private func save() {
        do {
            if let list = try registry.setManualHosts(text, for: connection.id) {
                text = list.joined(separator: ", ")
                message = Message(place: .addresses, text: list.isEmpty ? L("Typed addresses cleared.") : L("Saved. Reconnecting…"))
            } else {
                message = Message(place: .addresses, text: L("Enter up to 8 IPv4 addresses or host names, without https:// or a port."), failed: true)
            }
        } catch {
            message = Message(place: .addresses, text: L("The addresses could not be saved in the Keychain (\(error))."), failed: true)
        }
    }

    private func startSearch() {
        message = nil
        let id = connection.id
        searchTask = Task {
            let found = await registry.searchAddress(for: id, automatic: false)
            guard !Task.isCancelled else { return }
            message = Message(place: .search, text: found.map { L("Found at \($0). Reconnecting…") } ?? L("Not found on this network."), failed: found == nil)
        }
    }
}
