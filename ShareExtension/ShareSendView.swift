import DeskPanelKit
import SwiftUI

/// Pick a paired computer by name and send the shared text to its clipboard.
struct ShareSendView: View {
    @Bindable var model: ShareModel

    var body: some View {
        NavigationStack {
            Form {
                Section("Text") {
                    if let text = model.text {
                        Text(text.count > 600 ? String(text.prefix(600)) + "…" : text)
                            .font(.body.monospaced())
                            .lineLimit(8)
                            .accessibilityIdentifier("share-text")
                        if let refusal = BridgeText.refusal(text) {
                            Text(BridgeCopy.sendResult(refusal, name: L("The computer")))
                                .foregroundStyle(.orange)
                        }
                    } else if !model.loading {
                        Text("There is no text to send.").foregroundStyle(.secondary)
                    }
                }
                Section {
                    if model.targets.isEmpty, !model.loading {
                        Text(model.loadError ?? L("No computers are paired. Pair one in Native Desk Panel first."))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.targets) { target in
                        Button {
                            model.selection = target.id
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(target.name).foregroundStyle(.primary)
                                    Text(status(target)).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if model.selection == target.id {
                                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .accessibilityIdentifier("share-target-\(target.name)")
                    }
                } header: {
                    Text("Send to")
                }
                if let result = model.result, let target = model.targets.first(where: { $0.id == result.host }) {
                    Section {
                        Label(BridgeCopy.sendResult(result.result, name: target.name),
                              systemImage: result.result.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(result.result.succeeded ? Color.green : Color.orange)
                            .accessibilityIdentifier("share-result")
                    }
                }
            }
            .navigationTitle("Send to Computer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.cancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sendTitle) { Task { await model.send() } }
                        .disabled(!canSend)
                        .accessibilityIdentifier("share-send")
                }
            }
        }
    }

    private var sendTitle: String {
        if model.sending { return L("Sending…") }
        return model.selected.map { L("Send to \($0.name)") } ?? L("Send")
    }

    private var canSend: Bool {
        guard !model.sending, !model.delivered, BridgeText.refusal(model.text) == nil, let target = model.selected,
              case let .ready(_, settings) = target.check else { return false }
        return settings.map { $0.clipboard && $0.supported != false } ?? true
    }

    private func status(_ target: ShareModel.Target) -> String {
        switch target.check {
        case .checking: return L("Checking…")
        case .refused: return L("Refused this device's key: pair again")
        case let .unreachable(message): return L("Not reachable. \(message)")
        case let .ready(address, settings):
            guard let settings else { return L("Ready at \(address)") }
            if settings.supported == false { return L("No phone bridge (not a Mac)") }
            if !settings.clipboard { return L("“Share copied text with the phone” is off") }
            return L("Ready at \(address)")
        }
    }
}
