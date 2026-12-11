import DeskPanelKit
import SwiftUI

/// The computer picker in the title of the shown computer: switch to another paired computer without going back to
/// the list, open the shown computer's connection settings, or pair another one. Lists what `HostPicker.choices`
/// gives, the same data the Computers widget (`pcswitch`) shows.
struct ComputerPickerMenu: View {
    let registry: HostRegistry
    let picker: HostPicker
    let pair: () -> Void
    let settings: (HostID) -> Void
    /// Shows All Computers in this window.
    var allComputers: (() -> Void)?

    var body: some View {
        let choices = picker.choices(in: registry, at: .now)
        if choices.count >= 2, let allComputers {
            Button(action: allComputers) {
                Label("All Computers", systemImage: "square.split.2x1")
            }
            .accessibilityIdentifier("picker-all-computers")
        }
        Section("Computers") {
            ForEach(choices) { choice in
                Button {
                    picker.select(choice.id)
                } label: {
                    // A menu item shows the first text as its title, the second as its subtitle.
                    Text(choice.name)
                    Text(subtitle(choice))
                    Image(systemName: choice.isShown ? "checkmark" : "desktopcomputer")
                }
                .accessibilityIdentifier("picker-\(choice.name)")
            }
        }
        Section {
            if let shown = picker.shown {
                Button {
                    settings(shown)
                } label: {
                    Label("Connection Settings", systemImage: "network")
                }
            }
            Button(action: pair) {
                Label("Pair Another Computer", systemImage: "plus")
            }
        }
    }

    private func subtitle(_ choice: HostPicker.Choice) -> String {
        if choice.isPick, !choice.isShown { return L("\(choice.phase.title) · your pick") }
        return choice.phase.title
    }
}

/// Shown above the computer's status while it is shown in place of the user's pick, which has not answered for 30 s.
/// The window goes back to the pick when it answers (checked every 15 s); "Stay" makes the shown computer the pick.
struct FailoverBanner: View {
    let registry: HostRegistry
    let picker: HostPicker

    var body: some View {
        if picker.isFailedOver, let pick = picker.pick, let shown = picker.shown,
           let pickName = registry.connection(for: pick)?.credentials.name,
           let shownName = registry.connection(for: shown)?.credentials.name {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "arrow.triangle.swap")
                    .font(.title3)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Showing \(shownName)"))
                        .font(.subheadline.bold())
                    Text(L("\(pickName) has not answered for 30 seconds. This window goes back to it as soon as it answers."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let since = picker.failedOverAt {
                        Text(L("Since \(since.formatted(date: .omitted, time: .standard))"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Button("Stay") { picker.select(shown) }
                    .buttonStyle(.bordered)
                    .accessibilityHint(L("Makes \(shownName) your pick"))
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal)
            .padding(.top, 8)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("failover-banner")
        }
    }
}
