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
            makeCableLink: usbRelay.linkFactory,
            identity: identity,
            localState: UserDefaultsHostLocalState(),
            addressSearch: AddressSearch(
                prober: NetworkPinProber(),
                links: { LocalNetworkLinks.current() },
                searchesAutomatically: UserDefaults.standard.bool(forKey: searchSwitchKey),
                onSwitchChange: { UserDefaults.standard.set($0, forKey: searchSwitchKey) }
            )
        )
    }

    /// The app-wide switch for the automatic network search (off by default).
    static let searchSwitchKey = "searchesAutomatically"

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
    static var deviceID: String {
        let key = "deviceID"
        let stored = UserDefaults.standard.string(forKey: key)
        let id = ClientIdentity.deviceID(stored: stored)
        if id != stored { UserDefaults.standard.set(id, forKey: key) }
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
