import DeskPanelKit
import Foundation
import UIKit

/// Builds the app's long-lived objects. There is one registry holding every paired host; there is no global
/// "current host".
@MainActor
enum AppEnvironment {
    static func makeRegistry() -> HostRegistry {
        HostRegistry(
            store: KeychainCredentialStore(),
            makeTransport: PinnedSession.factory,
            identity: identity
        )
    }

    static var pairingClient: PairingClient {
        PairingClient(makeTransport: PinnedSession.pairingFactory, identity: identity)
    }

    static let identity = ClientIdentity(appVersion: appVersion, deviceID: deviceID, model: model)

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    /// A random id for this installation (not a hardware id), so the agent can tell devices apart.
    static var deviceID: String {
        let key = "deviceID"
        if let existing = UserDefaults.standard.string(forKey: key) { return existing }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    /// The hardware model identifier, e.g. "iPhone17,3".
    static var model: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
