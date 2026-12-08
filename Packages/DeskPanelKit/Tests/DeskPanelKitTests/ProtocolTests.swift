import XCTest
@testable import DeskPanelKit

final class AgentStateDecodingTests: XCTestCase {
    func testDecodesStockAgentState() throws {
        let state = try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/state-200.json"))
        XCTAssertEqual(state.host, "fixture-linux-pc")
        XCTAssertEqual(state.os, "linux")
        let pc = try XCTUnwrap(state.pc)
        XCTAssertEqual(pc.cpu, 1.8)
        XCTAssertEqual(pc.cpuTemp, 41.6)
        XCTAssertEqual(pc.cpuName, "AMD Ryzen 5 3600 6-Core Processor")
        XCTAssertEqual(pc.ramUsedGb, 8.5)
        XCTAssertEqual(pc.ramTotalGb, 30.3)
        XCTAssertEqual(pc.swapTotalGb, 8)
        XCTAssertEqual(pc.netDownBps, 24783)
        XCTAssertEqual(pc.netUpBps, 46481)
        XCTAssertEqual(pc.disks, [DiskInfo(name: "/", usedGb: 157, totalGb: 288)])
        XCTAssertEqual(pc.seq, 14)
        XCTAssertEqual(pc.sampleIdentity, "98f09cee9da74c009af3f4d2f753b17a:14")
        XCTAssertEqual(pc.allGPUs.count, 1)
        let gpu = try XCTUnwrap(pc.allGPUs.first)
        XCTAssertEqual(gpu.util, 0)
        XCTAssertEqual(gpu.temp, 32)
        XCTAssertEqual(gpu.vendor, "amd")
        XCTAssertEqual(try XCTUnwrap(gpu.vramFraction), 0.5100212097167969 / 5.984375, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(pc.memoryFraction), 8.5 / 30.3, accuracy: 1e-9)
    }

    func testDecodesStateWithoutSample() throws {
        let state = try AgentStateDecoder.decode(Fixture.data("synthetic/state-pc-null.json"))
        XCTAssertNil(state.pc)
        XCTAssertEqual(state.host, "fixture-linux-pc")
    }

    func testDecodesStateWithoutGPUAndSeveralDisks() throws {
        let pc = try XCTUnwrap(AgentStateDecoder.decode(Fixture.data("synthetic/state-no-gpu-two-disks.json")).pc)
        XCTAssertTrue(pc.allGPUs.isEmpty)
        XCTAssertNil(pc.cpuTemp)
        XCTAssertEqual(pc.disks?.map(\.name), ["C:", "D:"])
    }

    func testDecodesMinimalAgentAndIgnoresUnknownFields() throws {
        let state = try AgentStateDecoder.decode(Fixture.data("synthetic/state-minimal.json"))
        let pc = try XCTUnwrap(state.pc)
        XCTAssertEqual(pc.cpu, 12.5)
        XCTAssertNil(pc.seq)
        XCTAssertNil(pc.sampleIdentity)
        XCTAssertNil(pc.cpuName)
        XCTAssertNil(state.os)
    }

    func testFallsBackToSingleGPUField() throws {
        let json = #"{"pc":{"gpu":{"name":"Old GPU","util":42}}}"#
        let pc = try XCTUnwrap(AgentStateDecoder.decode(Data(json.utf8)).pc)
        XCTAssertEqual(pc.allGPUs.map(\.name), ["Old GPU"])
    }

    func testRejectsNonJSON() {
        XCTAssertThrowsError(try AgentStateDecoder.decode(Data("<html>".utf8)))
    }
}

final class AgentRequestTests: XCTestCase {
    let identity = ClientIdentity(appVersion: "0.1.0", deviceID: "device-1", model: "iPhone17,3")

    func testStateRequestCarriesTokenAndIdentity() throws {
        let request = try XCTUnwrap(AgentRequest.state(host: "192.168.1.20", port: 18766, token: "tkn", identity: identity))
        XCTAssertEqual(request.url?.absoluteString, "https://192.168.1.20:18766/api/state")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tkn")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-PhoneBox-Platform"), "ios")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-PhoneBox-App"), "0.1.0")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-PhoneBox-Device"), "device-1")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-PhoneBox-Model"), "iPhone17,3")
        XCTAssertNil(request.value(forHTTPHeaderField: "Origin"), "the agent refuses Wi-Fi requests with an Origin")
    }

    func testClaimRequestSendsOnlyTheCode() throws {
        let request = try XCTUnwrap(AgentRequest.claim(host: "10.0.0.2", port: 8766, code: "abcdefghijklmnop", identity: identity))
        XCTAssertEqual(request.url?.absoluteString, "https://10.0.0.2:8766/api/pair/claim")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try XCTUnwrap(request.httpBody)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: body) as? [String: String], ["code": "abcdefghijklmnop"])
        XCTAssertLessThan(body.count, 1024, "the agent limits claim bodies to 1 KB")
    }
}

#if canImport(Security)
final class PinnedSessionTests: XCTestCase {
    func testRefusesPlainHTTP() async {
        let session = PinnedSession(pin: Fixture.stockFingerprint, timeout: 1)
        defer { session.invalidate() }
        do {
            _ = try await session.send(URLRequest(url: URL(string: "http://192.168.1.20:18766/api/state")!))
            XCTFail("plain HTTP must not be sent")
        } catch {
            XCTAssertEqual(error as? TransportError, .other("not HTTPS"))
        }
    }
}
#endif

final class ClaimAnswerTests: XCTestCase {
    let link = PairLink(computerName: "fixture-linux-pc", fingerprint: Fixture.stockFingerprint, port: 18766, hosts: ["192.168.1.20"], code: "s4KNrhfi6PTg4qsgtYeXtw")

    func testStockClaimBecomesCredentials() throws {
        let answer = try JSONDecoder().decode(ClaimAnswer.self, from: Fixture.data("stock-0.10.19/pair-claim-200.json"))
        let creds = try answer.credentials(for: link, now: Date(timeIntervalSince1970: 5))
        XCTAssertEqual(creds.token, "FIXTURE-TOKEN-not-a-real-key-0123456789abc")
        XCTAssertEqual(creds.fingerprint, Fixture.stockFingerprint)
        XCTAssertEqual(creds.port, 18766)
        XCTAssertEqual(creds.hosts, ["192.168.1.20"])
        XCTAssertEqual(creds.name, "fixture-linux-pc")
        XCTAssertEqual(creds.id, HostID(Fixture.stockFingerprint))
    }

    func testRejectsAnswerForAnotherCertificate() {
        let answer = ClaimAnswer(token: "t", fingerprint: String(repeating: "a", count: 64), port: 1, hosts: nil)
        XCTAssertThrowsError(try answer.credentials(for: link)) { XCTAssertEqual($0 as? PairingError, .wrongCertificate(computer: "fixture-linux-pc")) }
        let missing = ClaimAnswer(token: "t", fingerprint: nil, port: 1, hosts: nil)
        XCTAssertThrowsError(try missing.credentials(for: link))
    }

    func testRejectsMissingTokenAndBadPort() {
        XCTAssertThrowsError(try ClaimAnswer(token: "", fingerprint: Fixture.stockFingerprint, port: 1, hosts: nil).credentials(for: link))
        XCTAssertThrowsError(try ClaimAnswer(token: nil, fingerprint: Fixture.stockFingerprint, port: 1, hosts: nil).credentials(for: link))
        XCTAssertThrowsError(try ClaimAnswer(token: "t", fingerprint: Fixture.stockFingerprint, port: 0, hosts: nil).credentials(for: link))
    }

    func testKeepsOnlyLocalReportedHostsAndFallsBackToLink() throws {
        let mixed = ClaimAnswer(token: "t", fingerprint: Fixture.stockFingerprint.uppercased(), port: nil, hosts: ["8.8.8.8", "10.0.0.9"])
        let creds = try mixed.credentials(for: link)
        XCTAssertEqual(creds.hosts, ["10.0.0.9"])
        XCTAssertEqual(creds.port, 18766, "missing port falls back to the link's")
        let none = ClaimAnswer(token: "t", fingerprint: Fixture.stockFingerprint, port: 1, hosts: ["8.8.8.8"])
        XCTAssertEqual(try none.credentials(for: link).hosts, ["192.168.1.20"])
    }
}

final class PairingClientTests: XCTestCase {
    let link = PairLink(computerName: "PC", fingerprint: Fixture.stockFingerprint, port: 18766, hosts: ["10.0.0.1", "192.168.1.20"], code: "s4KNrhfi6PTg4qsgtYeXtw")

    func testClaimsOverThePinnedTransportAndTriesNextAddress() async throws {
        let claim = try Fixture.data("stock-0.10.19/pair-claim-200.json")
        let factory = FakeTransportFactory { _ in
            { request in
                if request.url?.host == "10.0.0.1" { throw TransportError.cannotConnect }
                return (200, claim)
            }
        }
        let creds = try await PairingClient(makeTransport: factory.factory, identity: .test).claim(link)
        XCTAssertEqual(creds.token, "FIXTURE-TOKEN-not-a-real-key-0123456789abc")
        let transport = try XCTUnwrap(factory.transports.first)
        XCTAssertEqual(transport.pin, Fixture.stockFingerprint, "pairing pins the link's certificate")
        XCTAssertEqual(transport.sentRequests.map { $0.url?.host }, ["10.0.0.1", "192.168.1.20"])
        XCTAssertTrue(transport.invalidated)
    }

    func testUsedCodeIsRejected() async {
        let factory = FakeTransportFactory { _ in { _ in (403, Data()) } }
        do {
            _ = try await PairingClient(makeTransport: factory.factory, identity: .test).claim(link)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? PairingError, .codeRejected(computer: "PC"))
        }
    }

    func testCertificateMismatchIsReported() async {
        let factory = FakeTransportFactory { _ in { _ in throw TransportError.certificateMismatch } }
        do {
            _ = try await PairingClient(makeTransport: factory.factory, identity: .test).claim(link)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? PairingError, .wrongCertificate(computer: "PC"))
        }
    }

    func testUnreachable() async {
        let factory = FakeTransportFactory { _ in { _ in throw TransportError.timedOut } }
        do {
            _ = try await PairingClient(makeTransport: factory.factory, identity: .test).claim(link)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? PairingError, .unreachable(computer: "PC", hosts: ["10.0.0.1", "192.168.1.20"]))
        }
    }

    func testCancelledClaimStopsWithoutTryingOtherAddresses() async {
        // The first address cancels the claim while it is being asked (as Cancel in the sheet would), then fails.
        // The handler runs inside the claim's own task, so the cancellation is deterministic.
        let factory = FakeTransportFactory { _ in
            { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                throw TransportError.cannotConnect
            }
        }
        let client = PairingClient(makeTransport: factory.factory, identity: .test)
        let link = self.link
        do {
            _ = try await Task { try await client.claim(link) }.value
            XCTFail("expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertEqual(factory.transports.first?.sentRequests.map { $0.url?.host }, ["10.0.0.1"], "the second address is never tried")
    }

    func testMalformedAnswer() async {
        let factory = FakeTransportFactory { _ in { _ in (200, Data("{}".utf8)) } }
        do {
            _ = try await PairingClient(makeTransport: factory.factory, identity: .test).claim(link)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? PairingError, .wrongCertificate(computer: "PC"), "an answer without the fingerprint is not trusted")
        }
    }
}
