// Runs only on iOS (Simulator): on macOS the data-protection Keychain needs a signed host, and these tests must
// never write to a developer's login keychain.
#if os(iOS)
import XCTest
@testable import DeskPanelKit

final class KeychainCredentialStoreTests: XCTestCase {
    func testOneItemPerHostRoundTrip() throws {
        let store = KeychainCredentialStore(service: "io.github.gorapower.nativedeskpanel.tests.\(UUID().uuidString)")
        defer { try? store.deleteAll() }
        XCTAssertEqual(try store.loadAll(), [])
        let a = credentials(name: "A", fingerprint: String(repeating: "a", count: 64), token: "ta", pairedAt: Date(timeIntervalSince1970: 1))
        let b = credentials(name: "B", fingerprint: String(repeating: "b", count: 64), token: "tb", pairedAt: Date(timeIntervalSince1970: 2))
        try store.save(a)
        try store.save(b)
        XCTAssertEqual(try store.loadAll(), [a, b])
        var a2 = a
        a2.token = "ta2"
        try store.save(a2)
        XCTAssertEqual(try store.loadAll().map(\.token), ["ta2", "tb"])
        try store.delete(a.id)
        XCTAssertEqual(try store.loadAll(), [b])
        try store.delete(a.id)
    }
}
#endif
