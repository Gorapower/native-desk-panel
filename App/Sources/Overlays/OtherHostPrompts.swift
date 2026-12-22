import DeskPanelKit
import SwiftUI

/// Permission prompts waiting on paired computers other than the one shown. Every running host tells its agent a
/// phone is present, so its coding agent waits for this phone; this names the computer and shows it on a tap, where
/// its card comes up.
struct OtherHostPromptsBanner: View {
    let registry: HostRegistry
    let picker: HostPicker

    var body: some View {
        // prompts expire on their own; look again every few seconds
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let waiting = registry.connections.compactMap { connection -> (HostConnection, Int)? in
                guard connection.id != picker.shown else { return nil }
                let count = connection.prompts.waitingCount(at: context.date)
                return count > 0 ? (connection, count) : nil
            }
            if !waiting.isEmpty {
                VStack(spacing: 6) {
                    ForEach(waiting, id: \.0.id) { connection, count in
                        Button {
                            picker.select(connection.id)
                        } label: {
                            FloatingBanner(symbol: "hand.raised.fill", tint: .orange,
                                           title: L("\(connection.credentials.name) is asking for permission (\(count))"))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("other-host-prompts-\(connection.credentials.name)")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
            }
        }
    }
}
