import DeskPanelKit
import SwiftUI
import UIKit
import VisionKit

/// Pairing over Wi-Fi with a stock PhoneBox agent: get the agent's pairing link (QR code or pasted), confirm the
/// computer's name and check code, then trade the one-time code for the computer's key over pinned TLS.
struct PairingSheet: View {
    /// Saves the new host; returns an error message when it could not be saved.
    let save: (HostCredentials) -> String?
    @Environment(\.dismiss) private var dismiss

    @State private var linkText = ""
    @State private var link: PairLink?
    @State private var scanning = false
    @State private var pairing = false
    @State private var error: String?
    /// The running claim; cancelled when the sheet goes away so a late answer is never saved.
    @State private var claimTask: Task<Void, Never>?
    @FocusState private var linkFieldFocused: Bool

    init(initialLink: PairLink?, save: @escaping (HostCredentials) -> String?) {
        self.save = save
        _link = State(initialValue: initialLink)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let link {
                    confirmation(link)
                } else {
                    entry
                }
            }
            .navigationTitle(link == nil ? L("Pair a Computer") : L("Confirm Computer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        claimTask?.cancel()
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $scanning) {
                QRScannerSheet { scanned in
                    scanning = false
                    accept(scanned)
                }
            }
        }
        .interactiveDismissDisabled(pairing)
        .onDisappear { claimTask?.cancel() }
    }

    // MARK: - Link entry

    private var entry: some View {
        Form {
            Section {
                Hero(symbol: "qrcode") {
                    Text("On the computer")
                        .font(.title3.weight(.semibold))
                    Text("Open the PhoneBox agent's settings, turn on **Wi-Fi & Tailscale**, then choose **Pair a phone over Wi-Fi**. It shows a QR code and a check code.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if QRScannerSheet.isAvailable {
                Section {
                    Button {
                        scanning = true
                    } label: {
                        Label("Scan the Pairing QR Code", systemImage: "qrcode.viewfinder")
                    }
                }
            }

            Section {
                TextField("https://ersinkoc.github.io/phonebox/pair/#v=1…", text: $linkText, axis: .vertical)
                    .lineLimit(3...6)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.callout)
                    .focused($linkFieldFocused)
                    .accessibilityIdentifier("pair-link-field")
                    .onChange(of: linkText) { old, text in
                        // A pasted link goes straight to the confirmation step, which the user still has to accept.
                        // Typed text waits for Continue: a link being typed is already "valid" before its code ends.
                        if text.count - old.count > 1, PairLink(urlString: text) != nil { accept(text) }
                    }
                Button {
                    if let text = UIPasteboard.general.string { linkText = text }
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
            } header: {
                Text("Pairing link")
            } footer: {
                if let error {
                    Text(error).foregroundStyle(.red)
                } else {
                    Text("Copy the link under the QR code, or open it on this device. Codes work once and expire after five minutes.")
                }
            }

            Section {
                Button {
                    accept(linkText)
                } label: {
                    Text("Continue").fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .formAction()
                .disabled(linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("pair-continue")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { linkFieldFocused = false }
            }
        }
    }

    private func accept(_ text: String) {
        if let parsed = PairLink(urlString: text) {
            linkFieldFocused = false
            error = nil
            link = parsed
        } else {
            error = L("That is not a PhoneBox pairing link. It starts with https://ersinkoc.github.io/phonebox/pair/ or phonebox://pair and lists a private or Tailscale address.")
        }
    }

    // MARK: - Confirmation

    private func confirmation(_ link: PairLink) -> some View {
        Form {
            Section {
                Hero(symbol: "desktopcomputer") {
                    Text(verbatim: link.computerName)
                        .font(.title2.weight(.semibold))
                    VStack(spacing: 2) {
                        Text("Check code")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(verbatim: link.checkCode)
                            .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                            .accessibilityIdentifier("pair-check-code")
                    }
                    Text("Make sure the computer shows the same check code before you pair.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if let error {
                Section {
                    Label {
                        Text(error)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                }
            }

            Section {
                Button {
                    claimTask = Task { await pair(link) }
                } label: {
                    HStack(spacing: 8) {
                        if pairing { ProgressView() }
                        Text(pairing ? L("Pairing…") : L("Pair")).fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                }
                .formAction()
                .disabled(pairing)
                .accessibilityIdentifier("pair-confirm")
            }

            Section("Connection") {
                LabeledContent("Addresses", value: link.hosts.joined(separator: ", "))
                LabeledContent("Port", value: String(link.port))
                LabeledContent("Certificate") {
                    Text(verbatim: String(link.fingerprint.prefix(16)) + "…").monospaced().font(.footnote)
                }
            }

            Section {
                Button("Use Another Link") {
                    self.link = nil
                    error = nil
                }
                .disabled(pairing)
            }
        }
    }

    private func pair(_ link: PairLink) async {
        pairing = true
        error = nil
        defer { pairing = false }
        do {
            let credentials = try await AppEnvironment.pairingClient.claim(link)
            // Cancelled meanwhile: the user left the sheet, so nothing is saved or selected.
            guard !Task.isCancelled else { return }
            if let saveError = save(credentials) {
                error = saveError
            } else {
                dismiss()
            }
        } catch {
            guard !Task.isCancelled else { return }
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// The top of a pairing step: a symbol and what to do or check, centered and without a row behind it.
private struct Hero<Content: View>: View {
    let symbol: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.largeTitle)
                .imageScale(.large)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            content()
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
    }
}

/// Scans the agent's pairing QR code with VisionKit (not available on the Simulator).
struct QRScannerSheet: View {
    let found: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @MainActor static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        NavigationStack {
            QRScannerView(found: found)
                .ignoresSafeArea()
                .navigationTitle("Scan QR Code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
    }
}

struct QRScannerView: UIViewControllerRepresentable {
    let found: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        private var done = false

        init(found: @escaping (String) -> Void) { self.found = found }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in items {
                if case let .barcode(code) = item, let text = code.payloadStringValue, PairLink(urlString: text) != nil {
                    done = true
                    scanner.stopScanning()
                    found(text)
                    return
                }
            }
        }
    }
}
