import DeskPanelKit
import Foundation
import Observation
import UIKit
import UniformTypeIdentifiers

/// The shared text and the paired computers it can go to. Each computer is checked with `GET /api/config` (a read,
/// so it may try each address) to learn which address answers and whether its bridge is on; the text is then sent
/// once to that address with `POST /api/bridge/clipboard` and never sent again.
@MainActor
@Observable
final class ShareModel {
    enum Check: Equatable {
        case checking
        /// The address that answered and the bridge switches it reported (nil: the agent does not say).
        case ready(address: String, settings: BridgeSettings?)
        case unreachable(String)
        case refused
    }

    struct Target: Identifiable {
        let credentials: HostCredentials
        var check: Check
        var id: HostID { credentials.id }
        var name: String { credentials.name }
    }

    private(set) var text: String?
    private(set) var targets: [Target] = []
    private(set) var loading = true
    private(set) var loadError: String?
    var selection: HostID?
    private(set) var sending = false
    /// Sent: nothing more is sent before the sheet closes.
    var delivered: Bool { result?.result.succeeded == true }
    private(set) var result: (host: HostID, result: BridgeSendResult)?

    private let done: () -> Void
    private let cancelAction: () -> Void
    private var transports: [HostID: PinnedSession] = [:]
    private let identity = ClientIdentity(appVersion: ShareModel.appVersion,
                                          deviceID: SharedStorage.deviceID(shared: SharedStorage.defaults, legacy: nil),
                                          model: ShareModel.model)

    init(done: @escaping () -> Void, cancel: @escaping () -> Void) {
        self.done = done
        self.cancelAction = cancel
    }

    var selected: Target? { targets.first { $0.id == selection } }

    func load(_ items: [NSExtensionItem]) async {
        text = await Self.sharedText(items)
        do {
            let hosts = try KeychainCredentialStore(accessGroup: SharedStorage.keychainAccessGroup).loadAll()
            targets = hosts.map { Target(credentials: $0, check: .checking) }
            if hosts.count == 1 { selection = hosts[0].id }
        } catch {
            loadError = L("The paired computers could not be read (\(error)).")
        }
        loading = false
        await withTaskGroup(of: Void.self) { group in
            for target in targets {
                group.addTask { await self.check(target.credentials) }
            }
        }
    }

    private func transport(for credentials: HostCredentials) -> PinnedSession {
        if let existing = transports[credentials.id] { return existing }
        let made = PinnedSession(pin: credentials.fingerprint, timeout: 5)
        transports[credentials.id] = made
        return made
    }

    private func check(_ credentials: HostCredentials) async {
        let transport = transport(for: credentials)
        var outcome = Check.unreachable(L("No address answered."))
        for address in credentials.addresses {
            guard let request = AgentRequest.get(host: address, port: credentials.port, path: "/api/config",
                                                 token: credentials.token, identity: identity) else { continue }
            do {
                let (response, body) = try await transport.send(request)
                switch response.statusCode {
                case 200:
                    let config = try? JSONDecoder().decode(AgentConfig.self, from: body)
                    outcome = .ready(address: address, settings: BridgeSettings(config: config?.config))
                case 401, 403:
                    outcome = .refused
                default:
                    outcome = .ready(address: address, settings: nil)
                }
            } catch {
                continue
            }
            break
        }
        if let index = targets.firstIndex(where: { $0.id == credentials.id }) { targets[index].check = outcome }
    }

    func send() async {
        guard let target = selected, case let .ready(address, _) = target.check, let text, !sending, !delivered else { return }
        sending = true
        let outcome = await BridgeClipboardSender.send(text, host: address, port: target.credentials.port,
                                                       token: target.credentials.token, identity: identity,
                                                       transport: transport(for: target.credentials))
        sending = false
        result = (target.id, outcome)
        if outcome.succeeded {
            try? await Task.sleep(nanoseconds: 900_000_000)
            finish()
        }
    }

    func finish() {
        transports.values.forEach { $0.invalidate() }
        done()
    }

    func cancel() {
        transports.values.forEach { $0.invalidate() }
        cancelAction()
    }

    /// Plain text, or a shared web address as text.
    static func sharedText(_ items: [NSExtensionItem]) async -> String? {
        for item in items {
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                    return text
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                    return url.absoluteString
                }
            }
            if let text = item.attributedContentText?.string, !text.isEmpty { return text }
        }
        return nil
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    static var model: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
