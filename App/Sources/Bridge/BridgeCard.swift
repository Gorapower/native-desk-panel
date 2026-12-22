import DeskPanelKit
import SwiftUI

/// The macOS phone bridge of one computer (MB-1, MB-2, MB-4): this device's switch for receiving that computer's
/// copies, the bridge's state, and a `PasteButton` that sends this device's clipboard to that computer. Everything
/// acts on the `connection` it was given.
struct BridgeCard: View {
    let connection: HostConnection

    private var bridge: HostBridge { connection.bridge }
    private var name: String { connection.credentials.name }

    var body: some View {
        Section {
            LabeledContent("Status") {
                Text(BridgeCopy.title(bridge.receiveStatus))
                    .foregroundStyle(needsAction ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .accessibilityIdentifier("bridge-badge")
            }
            .accessibilityIdentifier("bridge-card")
            if showsControls {
                Toggle(isOn: Binding(get: { bridge.receiveEnabled }, set: { bridge.setReceiveEnabled($0) })) {
                    Text(L("Receive Copies from \(name)"))
                    if let receipt = bridge.lastReceived {
                        Text(L("Last copy: \(receipt.characters) characters, \(receipt.at.formatted(date: .omitted, time: .standard))"))
                    }
                }
                .accessibilityIdentifier("bridge-receive-toggle")
                sendRow
                if case let .finished(result, at) = bridge.sendState {
                    Label {
                        Text(BridgeCopy.sendResult(result, name: name))
                    } icon: {
                        Image(systemName: result.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(result.succeeded ? .green : .orange)
                    }
                    .font(.subheadline)
                    .accessibilityIdentifier("bridge-send-result")
                    .help(at.formatted(date: .omitted, time: .standard))
                }
            }
        } header: {
            Text("Clipboard Bridge")
        } footer: {
            Text(BridgeCopy.explanation(bridge.receiveStatus, name: name))
                .accessibilityIdentifier("bridge-status")
        }
    }

    /// The bridge waits for something the user has to do.
    private var needsAction: Bool { bridge.receiveStatus == .macOff || bridge.receiveStatus == .pairAgain }

    /// A computer without a bridge gets only the explanation.
    private var showsControls: Bool {
        bridge.receiveStatus != .notSupported && bridge.settings?.supported != false
    }

    private var canSend: Bool {
        guard bridge.sendState != .sending else { return false }
        if let settings = bridge.settings { return settings.clipboard && settings.supported != false }
        return true // no switches reported: the agent's answer decides
    }

    private var sendRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Send Clipboard to \(name)"))
                Text("Text only, up to 64 KB.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if bridge.sendState == .sending {
                ProgressView()
            }
            PasteButton(payloadType: String.self) { strings in
                let text = strings.first ?? ""
                Task { @MainActor in await bridge.send(text) }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.capsule)
            .disabled(!canSend)
            .accessibilityIdentifier("bridge-send")
        }
    }
}
