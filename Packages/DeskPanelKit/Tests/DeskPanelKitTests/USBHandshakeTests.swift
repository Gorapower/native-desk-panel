import XCTest
@testable import DeskPanelKit

final class USBHandshakeTests: XCTestCase {
    let nonce = "00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff"
    /// HMAC-SHA256(key: UTF-8 "FIXTURE-TOKEN-usb-relay", message: ASCII nonce), computed the way the stock agent's
    /// `IosUsbBridge.Auth` does (Python: `hmac.new(token, nonce, sha256).hexdigest()`).
    let expected = "7398e880e21e3f02a8077a5195b2a6f2bc4a53c78aea5317554013715ead13c9"

    func testAuthCodeMatchesTheAgentsHMAC() {
        XCTAssertEqual(USBHandshake.authCode(token: "FIXTURE-TOKEN-usb-relay", nonce: nonce), expected)
        XCTAssertNotEqual(USBHandshake.authCode(token: "FIXTURE-TOKEN-other", nonce: nonce), expected)
    }

    func testChallengeLineRoundTrips() {
        let line = USBHandshake.challenge(nonce: nonce)
        XCTAssertEqual(line, "PhoneBox-USB 1 " + nonce)
        XCTAssertEqual(USBHandshake.parseChallenge(line), nonce)
        XCTAssertEqual(USBHandshake.parseChallenge(line + "\r\n"), nonce)
        XCTAssertEqual(USBHandshake.parseChallenge("PhoneBox-USB 1 " + nonce.uppercased()), nonce, "hex case is normalized")
    }

    func testRejectsOtherVersionsAndMalformedNonces() {
        XCTAssertNil(USBHandshake.parseChallenge("PhoneBox-USB 2 " + nonce))
        XCTAssertNil(USBHandshake.parseChallenge("PhoneBox-USB 1 " + nonce.dropLast()))
        XCTAssertNil(USBHandshake.parseChallenge("PhoneBox-USB 1 " + nonce + "0"))
        XCTAssertNil(USBHandshake.parseChallenge("PhoneBox-USB 1 " + String(nonce.dropLast()) + "g"))
        XCTAssertNil(USBHandshake.parseChallenge(""))
    }

    func testAuthLineParsing() {
        XCTAssertEqual(USBHandshake.parseAuth("AUTH " + expected), expected)
        XCTAssertEqual(USBHandshake.parseAuth("AUTH " + expected.uppercased() + "\n"), expected)
        XCTAssertNil(USBHandshake.parseAuth("AUTH " + expected.dropLast()))
        XCTAssertNil(USBHandshake.parseAuth("auth " + expected))
        XCTAssertNil(USBHandshake.parseAuth("GO"))
        XCTAssertEqual(USBHandshake.auth(mac: expected), "AUTH " + expected)
    }

    func testMatchPicksTheHostWhoseTokenAnswered() {
        let candidates = [(id: "studio", token: "FIXTURE-TOKEN-studio"), (id: "usb", token: "FIXTURE-TOKEN-usb-relay")]
        XCTAssertEqual(USBHandshake.match(authLine: "AUTH " + expected, nonce: nonce, candidates: candidates), "usb")
        let studio = USBHandshake.authCode(token: "FIXTURE-TOKEN-studio", nonce: nonce)
        XCTAssertEqual(USBHandshake.match(authLine: "AUTH " + studio, nonce: nonce, candidates: candidates), "studio")
    }

    func testMatchRefusesUnknownKeysOtherNoncesAndEmptyTokens() {
        let candidates = [(id: "studio", token: "FIXTURE-TOKEN-studio")]
        XCTAssertNil(USBHandshake.match(authLine: "AUTH " + expected, nonce: nonce, candidates: candidates))
        // The right key over another nonce (a replayed answer) does not match.
        let replay = USBHandshake.authCode(token: "FIXTURE-TOKEN-studio", nonce: String(repeating: "a", count: 64))
        XCTAssertNil(USBHandshake.match(authLine: "AUTH " + replay, nonce: nonce, candidates: candidates))
        XCTAssertNil(USBHandshake.match(authLine: "nonsense", nonce: nonce, candidates: candidates))
        // Two hosts with the same key: the pipe cannot tell which one dialed, so it joins neither.
        let shared = [(id: "old", token: "FIXTURE-TOKEN-studio"), (id: "new", token: "FIXTURE-TOKEN-studio")]
        let studio = USBHandshake.authCode(token: "FIXTURE-TOKEN-studio", nonce: nonce)
        XCTAssertNil(USBHandshake.match(authLine: "AUTH " + studio, nonce: nonce, candidates: shared))
        let empty = USBHandshake.authCode(token: "", nonce: nonce)
        XCTAssertNil(USBHandshake.match(authLine: "AUTH " + empty, nonce: nonce, candidates: [(id: "none", token: "")]))
    }

    func testNoncesAreFreshHex() {
        let first = USBHandshake.makeNonce()
        let second = USBHandshake.makeNonce()
        XCTAssertTrue(USBHandshake.isValidNonce(first))
        XCTAssertEqual(first, first.lowercased())
        XCTAssertNotEqual(first, second)
    }

    func testConstantTimeEqual() {
        XCTAssertTrue(USBHandshake.constantTimeEqual("abc", "abc"))
        XCTAssertFalse(USBHandshake.constantTimeEqual("abc", "abd"))
        XCTAssertFalse(USBHandshake.constantTimeEqual("abc", "abcd"))
    }
}
