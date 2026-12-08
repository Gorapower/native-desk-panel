import XCTest
@testable import DeskPanelKit

final class PairLinkTests: XCTestCase {
    let fp = Fixture.stockFingerprint

    func testParsesStockAgentLinkFixture() throws {
        let link = try XCTUnwrap(Fixture.json("stock-0.10.19/pair-link.json")["link"] as? String)
        let parsed = try XCTUnwrap(PairLink(urlString: link))
        XCTAssertEqual(parsed.computerName, "fixture-linux-pc")
        XCTAssertEqual(parsed.fingerprint, fp)
        XCTAssertEqual(parsed.port, 18766)
        XCTAssertEqual(parsed.hosts, ["192.168.1.20"])
        XCTAssertEqual(parsed.code, "s4KNrhfi6PTg4qsgtYeXtw")
        XCTAssertEqual(parsed.checkCode, "27DA 4173")
        XCTAssertEqual(parsed.checkCode, try Fixture.json("stock-0.10.19/pair-link.json")["check"] as? String)
    }

    func testParsesPhoneboxAndAppSchemes() throws {
        for scheme in ["phonebox", "nativedeskpanel"] {
            let link = try XCTUnwrap(PairLink(urlString: "\(scheme)://pair?v=1&pc=My%20PC&fp=\(fp.uppercased())&port=8766&h=10.0.0.5,100.100.1.2&c=abcdefghijklmnop"))
            XCTAssertEqual(link.computerName, "My PC")
            XCTAssertEqual(link.fingerprint, fp, "fingerprints are stored lower-case")
            XCTAssertEqual(link.hosts, ["10.0.0.5", "100.100.1.2"])
        }
    }

    func testRejectsBadLinks() {
        let good = "phonebox://pair?v=1&pc=PC&fp=\(fp)&port=8766&h=192.168.1.2&c=abcdefghijklmnop"
        XCTAssertNotNil(PairLink(urlString: good))
        XCTAssertNil(PairLink(urlString: good.replacingOccurrences(of: "v=1", with: "v=2")), "unknown version")
        XCTAssertNil(PairLink(urlString: good.replacingOccurrences(of: "fp=\(fp)", with: "fp=abc")), "short fingerprint")
        XCTAssertNil(PairLink(urlString: good.replacingOccurrences(of: "port=8766", with: "port=70000")), "port range")
        XCTAssertNil(PairLink(urlString: good.replacingOccurrences(of: "c=abcdefghijklmnop", with: "c=short")), "code length")
        XCTAssertNil(PairLink(urlString: good.replacingOccurrences(of: "c=abcdefghijklmnop", with: "c=abcdefghijklmno!")), "code charset")
        XCTAssertNil(PairLink(urlString: good.replacingOccurrences(of: "192.168.1.2", with: "8.8.8.8")), "public address only")
        XCTAssertNil(PairLink(urlString: good.replacingOccurrences(of: "phonebox://", with: "https://")), "unknown host")
        XCTAssertNil(PairLink(urlString: "https://example.com/phonebox/pair/#v=1&pc=PC&fp=\(fp)&port=8766&h=192.168.1.2&c=abcdefghijklmnop"))
        XCTAssertNil(PairLink(urlString: "not a link"))
    }

    func testKeepsOnlyPrivateAndTailscaleAddresses() {
        XCTAssertTrue(PairLink.isLocalAddress("10.1.2.3"))
        XCTAssertTrue(PairLink.isLocalAddress("172.16.0.1"))
        XCTAssertTrue(PairLink.isLocalAddress("172.31.255.255"))
        XCTAssertTrue(PairLink.isLocalAddress("192.168.50.11"))
        XCTAssertTrue(PairLink.isLocalAddress("100.64.0.1"))
        XCTAssertTrue(PairLink.isLocalAddress("100.127.255.254"))
        XCTAssertFalse(PairLink.isLocalAddress("172.32.0.1"))
        XCTAssertFalse(PairLink.isLocalAddress("100.128.0.1"))
        XCTAssertFalse(PairLink.isLocalAddress("127.0.0.1"))
        XCTAssertFalse(PairLink.isLocalAddress("192.168.1"))
        XCTAssertFalse(PairLink.isLocalAddress("192.168.1.256"))
        XCTAssertFalse(PairLink.isLocalAddress("192.168.01.1x"))
        XCTAssertFalse(PairLink.isLocalAddress("fe80::1"))
        XCTAssertFalse(PairLink.isLocalAddress("desk.local"))
    }

    func testCleansNameAndFallsBack() throws {
        let control = try XCTUnwrap(PairLink(urlString: "phonebox://pair?v=1&pc=A%0AB%09C&fp=\(fp)&port=1&h=10.0.0.1&c=abcdefghijklmnop"))
        XCTAssertEqual(control.computerName, "ABC")
        let empty = try XCTUnwrap(PairLink(urlString: "phonebox://pair?v=1&pc=&fp=\(fp)&port=1&h=10.0.0.1&c=abcdefghijklmnop"))
        XCTAssertEqual(empty.computerName, "your computer")
        let long = String(repeating: "x", count: 100)
        let longLink = try XCTUnwrap(PairLink(urlString: "phonebox://pair?v=1&pc=\(long)&fp=\(fp)&port=1&h=10.0.0.1&c=abcdefghijklmnop"))
        XCTAssertEqual(longLink.computerName.count, 64)
    }

    func testTrimsWhitespaceFromPastedLinks() {
        XCTAssertNotNil(PairLink(urlString: "  phonebox://pair?v=1&pc=PC&fp=\(fp)&port=8766&h=192.168.1.2&c=abcdefghijklmnop\n"))
    }
}
