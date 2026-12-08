import DeskPanelKit
import XCTest

/// INV-6: the app registers only its own `nativedeskpanel` scheme. `phonebox://pair` links are parsed when scanned or
/// pasted, but the app never claims the `phonebox` scheme (two apps registering one scheme is undefined on iOS).
final class URLSchemeTests: XCTestCase {
    func testOnlyTheAppsOwnSchemeIsRegistered() throws {
        let types = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        XCTAssertEqual(schemes, [PairLink.appScheme])
        XCTAssertFalse(schemes.map { $0.lowercased() }.contains("phonebox"))
    }

    func testBothLinkFormsAreParsed() throws {
        let fp = String(repeating: "ab", count: 32)
        let query = "v=1&pc=Desk&fp=\(fp)&port=8766&h=192.168.1.20&c=FIXTURE-CODE-0123456789"
        XCTAssertNotNil(PairLink(urlString: "nativedeskpanel://pair?\(query)"))
        XCTAssertNotNil(PairLink(urlString: "phonebox://pair?\(query)"), "pasted or scanned upstream links still pair")
    }
}
