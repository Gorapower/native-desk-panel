import DeskPanelKit
import SwiftUI

/// Pick a paired computer by name and send the shared text to its clipboard.
struct ShareSendView: View {
    @Bindable var model: ShareModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            Form {
                Section("Text") {
                    if let text = model.text {
                        Text(text.count > 600 ? String(text.prefix(600)) + "…" : text)
                            .lineLimit(8)
                            .accessibilityIdentifier("share-text")
                        if let refusal = BridgeText.refusal(text) {
                            note(BridgeCopy.sendResult(refusal, name: L("The computer")), succeeded: false)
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
                            HStack(spacing: 12) {
                                Image(systemName: "desktopcomputer")
                                    .font(.title3)
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: target.name)
                                    Text(status(target)).font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                if target.check == .checking {
                                    ProgressView()
                                } else if model.selection == target.id {
                                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(model.selection == target.id ? .isSelected : [])
                        .accessibilityIdentifier("share-target-\(target.name)")
                    }
                } header: {
                    Text("Send to")
                }
                if let result = model.result, let target = model.targets.first(where: { $0.id == result.host }) {
                    Section {
                        note(BridgeCopy.sendResult(result.result, name: target.name), succeeded: result.result.succeeded)
                            .accessibilityIdentifier("share-result")
                    }
                }
                // Names the computer the text goes to, which a button in the bar has no room for.
                Section {
                    Button { Task { await model.send() } } label: {
                        Text(sendTitle).fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    // The accent is light in dark mode, as on the app's own buttons.
                    .foregroundStyle(!canSend ? .secondary : colorScheme == .dark ? Color.black : .white)
                    .controlSize(.large)
                    .buttonBorderShape(.capsule)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .disabled(!canSend)
                    .accessibilityIdentifier("share-send")
                }
            }
            .navigationTitle("Send to Computer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.cancel() }.tint(.primary)
                }
            }
        }
        // An extension does not take the app's accent by itself.
        .tint(Color("AccentColor"))
    }

    private func note(_ text: String, succeeded: Bool) -> some View {
        Label { Text(text) } icon: {
            Image(systemName: succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(succeeded ? .green : .orange)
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
