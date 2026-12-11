import Foundation

/// What the app shares with its Share extension through its App Group: the Keychain access group that holds the
/// paired hosts (one item per host, as before) and a defaults suite for the device id and per-host bridge switches.
/// Nothing here selects a host: the extension asks the user which computer to send to.
public enum SharedStorage {
    public static let appGroup = "group.io.github.gorapower.nativedeskpanel"
    static let deviceIDKey = "deviceID"

    /// The Keychain access group for the paired hosts: the App Group when this build is signed with it, else nil (the
    /// app's own group). A build signed by a personal team gets no App Group; it keeps working, and only the Share
    /// extension cannot see its computers.
    public static var keychainAccessGroup: String? {
        #if os(iOS)
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) == nil ? nil : appGroup
        #else
        return appGroup
        #endif
    }

    /// The shared defaults, or nil when the App Group is not available (e.g. a test host without the entitlement).
    public static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    /// The device id the app and the extension send as `X-PhoneBox-Device`, so the agent sees one device. Moves an id
    /// an earlier build kept in `legacy` into `shared`.
    public static func deviceID(shared: UserDefaults?, legacy: UserDefaults?) -> String {
        let stored = shared?.string(forKey: deviceIDKey) ?? legacy?.string(forKey: deviceIDKey)
        let id = ClientIdentity.deviceID(stored: stored)
        if shared?.string(forKey: deviceIDKey) != id { shared?.set(id, forKey: deviceIDKey) }
        if let legacy, legacy.string(forKey: deviceIDKey) != id { legacy.set(id, forKey: deviceIDKey) }
        return id
    }
}
