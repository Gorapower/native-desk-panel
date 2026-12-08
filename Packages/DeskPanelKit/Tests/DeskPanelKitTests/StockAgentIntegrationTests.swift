import XCTest
@testable import DeskPanelKit

/// Pairs with a real, stock PhoneBox agent and reads `/api/state` through the production `PinnedSession`.
/// Skipped unless `NDP_STOCK_PAIR_LINK` holds a fresh pairing link (the agent's `POST /api/pair/start` "link";
/// codes expire after five minutes and work once). See AGENTS.md › Proof › Stock agent.
final class StockAgentIntegrationTests: XCTestCase {
    func testPairsAndReadsStateFromStockAgent() async throws {
        #if canImport(Security)
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["NDP_STOCK_PAIR_LINK"] ?? env["TEST_RUNNER_NDP_STOCK_PAIR_LINK"], !raw.isEmpty else {
            throw XCTSkip("NDP_STOCK_PAIR_LINK is not set")
        }
        let link = try XCTUnwrap(PairLink(urlString: raw), "not a pairing link")
        let identity = ClientIdentity(appVersion: "0.1.0-integration", deviceID: "ndp-integration-test", model: "integration")

        let creds = try await PairingClient(makeTransport: PinnedSession.pairingFactory, identity: identity).claim(link)
        XCTAssertEqual(creds.fingerprint, link.fingerprint)
        XCTAssertFalse(creds.token.isEmpty)

        // A pin that does not match must refuse the connection before anything is sent.
        let wrong = PairLink(computerName: link.computerName, fingerprint: String(repeating: "0", count: 64), port: link.port, hosts: link.hosts, code: link.code)
        do {
            _ = try await PairingClient(makeTransport: PinnedSession.factory, identity: identity).claim(wrong)
            XCTFail("a wrong pin must not connect")
        } catch {
            XCTAssertEqual(error as? PairingError, .wrongCertificate(computer: link.computerName))
        }

        let connection = await HostConnection(credentials: creds, makeTransport: PinnedSession.factory, identity: identity)
        _ = await connection.pollOnce()
        try await Task.sleep(nanoseconds: 1_500_000_000)
        _ = await connection.pollOnce()
        let state = await connection.state
        let phase = await connection.phase(at: Date())
        let error = await connection.lastError
        XCTAssertEqual(phase, .online, error ?? "")
        let pc = try XCTUnwrap(state?.pc)
        XCTAssertNotNil(pc.cpu)
        XCTAssertNotNil(pc.ramTotalGb)
        XCTAssertNotNil(pc.seq)
        let points = await connection.history.points.count
        XCTAssertEqual(points, 2, "two distinct samples a second apart")

        // A wrong token is refused by the agent.
        var bad = creds
        bad.token = "not-the-token"
        let refused = await HostConnection(credentials: bad, makeTransport: PinnedSession.factory, identity: identity)
        _ = await refused.pollOnce()
        let refusedPhase = await refused.phase(at: Date())
        XCTAssertEqual(refusedPhase, .unauthorized)
        await connection.invalidate()
        await refused.invalidate()
        print("STOCK-AGENT host=\(state?.host ?? "?") os=\(state?.os ?? "?") cpu=\(pc.cpu ?? -1) seq=\(pc.seq ?? -1)")
        #else
        throw XCTSkip("needs Security")
        #endif
    }
}
