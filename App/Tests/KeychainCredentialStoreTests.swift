import DeskPanelKit
import XCTest

/// Runs inside the app (test host), so the Keychain has the app's entitlements; a SwiftPM test bundle on the
/// Simulator gets errSecMissingEntitlement (-34018). Uses its own service name and deletes everything it wrote.
final class KeychainCredentialStoreTests: XCTestCase {
    func testOneItemPerHostRoundTrip() throws {
        let store = KeychainCredentialStore(service: "io.github.gorapower.nativedeskpanel.tests.\(UUID().uuidString)")
        defer { try? store.deleteAll() }
        XCTAssertEqual(try store.loadAll(), [])
        let a = HostCredentials(name: "A", hosts: ["192.168.1.2"], port: 8766, token: "ta",
                                fingerprint: String(repeating: "a", count: 64), pairedAt: Date(timeIntervalSince1970: 1))
        let b = HostCredentials(name: "B", hosts: ["10.0.0.2"], port: 8766, token: "tb",
                                fingerprint: String(repeating: "b", count: 64), pairedAt: Date(timeIntervalSince1970: 2))
        try store.save(a)
        try store.save(b)
        XCTAssertEqual(try store.loadAll(), [a, b])

        var a2 = a
        a2.token = "ta2"
        try store.save(a2)
        XCTAssertEqual(try store.loadAll().map(\.token), ["ta2", "tb"], "saving the same host replaces its item")

        try store.delete(a.id)
        XCTAssertEqual(try store.loadAll(), [b])
        XCTAssertNoThrow(try store.delete(a.id), "deleting a missing host is not an error")
    }

    func testStoresAreSeparatedByService() throws {
        let one = KeychainCredentialStore(service: "io.github.gorapower.nativedeskpanel.tests.\(UUID().uuidString)")
        let two = KeychainCredentialStore(service: "io.github.gorapower.nativedeskpanel.tests.\(UUID().uuidString)")
        defer { try? one.deleteAll(); try? two.deleteAll() }
        try one.save(HostCredentials(name: "A", hosts: ["10.0.0.1"], port: 1, token: "t", fingerprint: String(repeating: "c", count: 64)))
        XCTAssertEqual(try two.loadAll(), [])
    }
}
