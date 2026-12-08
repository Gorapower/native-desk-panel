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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.clipboard")
                    .foregroundStyle(Color.accentColor)
                Text("Clipboard Bridge")
                    .font(.headline)
                Spacer()
                BridgeStatusBadge(status: bridge.receiveStatus)
            }
            Text(BridgeCopy.explanation(bridge.receiveStatus, name: name))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("bridge-status")
            if showsControls {
                Toggle(isOn: Binding(get: { bridge.receiveEnabled }, set: { bridge.setReceiveEnabled($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Receive Copies from \(name)"))
                        if let receipt = bridge.lastReceived {
                            Text(L("Last copy: \(receipt.characters) characters, \(receipt.at.formatted(date: .omitted, time: .standard))"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("bridge-receive-toggle")
                Divider()
                sendRow
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bridge-card")
    }

    /// A computer without a bridge gets only the explanation.
    private var showsControls: Bool {
        bridge.receiveStatus != .notSupported && bridge.settings?.supported != false
    }

    private var canSend: Bool {
        guard bridge.sendState != .sending else { return false }
        if let settings = bridge.settings { return settings.clipboard && settings.supported != false }
        return true // no switches reported: the agent's answer decides
    }

    @ViewBuilder private var sendRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Send Clipboard to \(name)"))
                    Text("Text only, up to 64 KB.")
                        .font(.footnote)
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
            if case let .finished(result, at) = bridge.sendState {
                Label(BridgeCopy.sendResult(result, name: name), systemImage: result.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(result.succeeded ? Color.green : Color.orange)
                    .accessibilityIdentifier("bridge-send-result")
                    .help(at.formatted(date: .omitted, time: .standard))
            }
        }
    }
}

struct BridgeStatusBadge: View {
    let status: BridgeReceiveStatus

    var body: some View {
        Text(BridgeCopy.title(status))
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
            .accessibilityIdentifier("bridge-badge")
    }

    private var color: Color {
        switch status {
        case .connected: return .green
        case .waiting, .paused: return .blue
        case .phoneOff, .notSupported: return .secondary
        case .macOff, .pairAgain: return .orange
        }
    }
}
