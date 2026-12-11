import DeskPanelKit
import Foundation
import UIKit

/// Builds the app's long-lived objects. There is one registry holding every paired host; there is no global
/// "current host".
@MainActor
enum AppEnvironment {
    static func makeRegistry() -> HostRegistry {
        HostRegistry(
            store: credentialStore,
            makeTransport: PinnedSession.factory,
            makeCableLink: usbRelay.linkFactory,
            identity: identity,
            localState: UserDefaultsHostLocalState(),
            addressSearch: AddressSearch(
                prober: NetworkPinProber(),
                links: { LocalNetworkLinks.current() },
                searchesAutomatically: UserDefaults.standard.bool(forKey: searchSwitchKey),
                onSwitchChange: { UserDefaults.standard.set($0, forKey: searchSwitchKey) }
            ),
            clipboard: SystemClipboard(),
            bridgePreferences: UserDefaultsBridgePreferences(defaults: SharedStorage.defaults ?? .standard),
            phoneDevice: SystemPhoneDevice()
        )
    }

    /// The app-wide switch for the automatic network search (off by default).
    static let searchSwitchKey = "searchesAutomatically"

    /// One Keychain item per host in the App Group's access group, so the Share extension can send to a computer
    /// the user picks there. Items an earlier build kept in the app's own group move over once.
    static var credentialStore: KeychainCredentialStore {
        let store = KeychainCredentialStore(accessGroup: SharedStorage.keychainAccessGroup)
        _ = try? store.migrateToAccessGroup()
        return store
    }

    /// The USB cable relay's listener on `127.0.0.1:8765`, which agents dial through usbmuxd. One port for the app,
    /// but each host's `HostConnection` owns its own link, pipes and state; the listener runs only while a host's
    /// connection is started (the app is in front).
    static let usbRelay = USBRelay()

    static var pairingClient: PairingClient {
        PairingClient(makeTransport: PinnedSession.pairingFactory, identity: identity)
    }

    static let identity = ClientIdentity(appVersion: appVersion, deviceID: deviceID, model: model)

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    /// A random id for this installation (not a hardware id), the same for every paired computer, so each agent can
    /// give this device its own pages and target page switches at it. The agent only accepts 1–32 letters and
    /// digits; an id stored by an earlier build in UUID form keeps its hex digits, so it stays the same device.
    /// Kept in the App Group so the Share extension sends the same id.
    static var deviceID: String {
        SharedStorage.deviceID(shared: SharedStorage.defaults, legacy: .standard)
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
