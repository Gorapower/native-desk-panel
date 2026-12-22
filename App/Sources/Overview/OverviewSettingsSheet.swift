import DeskPanelKit
import SwiftUI

/// How one computer appears in All Computers: its favorite actions, the metric tiles and whether it is shown. Stored
/// on this phone in that computer's own store (`OverviewHostSettings`); nothing is sent to the computer.
struct OverviewSettingsSheet: View {
    let connection: HostConnection
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let name = connection.credentials.name
        let settings = connection.localStore.overviewSettings
        let keys = ShortcutKeys.all(in: connection.session.config?.config)
        NavigationStack {
            Form {
                Section {
                    if keys.isEmpty {
                        Text(connection.session.config == nil ? L("Its shortcuts appear once it has answered.")
                                                              : L("This computer has no shortcuts."))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(keys) { key in
                        let chosen = settings.isFavorite(key.id)
                        Button {
                            update { _ = $0.toggleFavorite(key.id, offered: keys.map(\.id)) }
                        } label: {
                            HStack {
                                Label {
                                    Text(verbatim: key.spokenName).foregroundStyle(.primary)
                                } icon: {
                                    Text(verbatim: key.icon.isEmpty ? "▶︎" : key.icon).foregroundStyle(.primary)
                                }
                                Spacer()
                                Image(systemName: chosen ? "star.fill" : "star")
                                    .foregroundStyle(chosen ? AnyShapeStyle(.yellow) : AnyShapeStyle(.tertiary))
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!chosen && settings.favoriteKeys(in: keys).count >= OverviewHostSettings.maxFavorites)
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                        .accessibilityIdentifier("overview-favorite-\(key.id)")
                    }
                } header: {
                    Text(L("Favorite actions on \(name)"))
                } footer: {
                    Text(L("Up to \(OverviewHostSettings.maxFavorites). Each one runs only on \(name), once, after you confirm it."))
                }

                Section {
                    ForEach(OverviewMetric.allCases) { metric in
                        Toggle(isOn: Binding(get: { settings.metrics.contains(metric) },
                                             set: { _ in update { $0.toggleMetric(metric) } })) {
                            Label { Text(metric.title) } icon: {
                                Image(systemName: metric.systemImage).foregroundStyle(metric.tint)
                            }
                        }
                    }
                } header: {
                    Text("Metrics")
                } footer: {
                    Text("A metric the computer does not report is left out.")
                }

                Section {
                    Toggle(isOn: Binding(get: { !settings.hidden }, set: { shown in update { $0.hidden = !shown } })) {
                        Text("Show in All Computers")
                    }
                    .accessibilityIdentifier("overview-shown-toggle")
                } footer: {
                    Text("Kept on this device, for this computer only.")
                }
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("overview-settings-done")
                }
            }
        }
    }

    private func update(_ change: (inout OverviewHostSettings) -> Void) {
        var settings = connection.localStore.overviewSettings
        change(&settings)
        connection.localStore.overviewSettings = settings
    }
}
