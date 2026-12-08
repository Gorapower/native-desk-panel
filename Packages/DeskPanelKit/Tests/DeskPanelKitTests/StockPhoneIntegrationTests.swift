import XCTest
@testable import DeskPanelKit

/// S16 against a real, stock PhoneBox agent: the battery report its charge guard takes, `GET /api/wake/macs`, and a
/// dictation the agent refuses because no Dictation widget allows typing (nothing is typed on that computer).
/// Skipped unless `NDP_STOCK_PHONE_PAIR_LINK` holds a fresh pairing link. Afterwards, on the agent's machine,
/// `curl http://127.0.0.1:<settings port>/api/charge` shows the reported level (`phone.level` 63, `plugged` true).
/// See AGENTS.md › Proof › Stock agent.
@MainActor
final class StockPhoneIntegrationTests: XCTestCase {
    func testBatteryReportMACsAndDictationRefusalOnStockAgent() async throws {
        #if canImport(Security)
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["NDP_STOCK_PHONE_PAIR_LINK"] ?? env["TEST_RUNNER_NDP_STOCK_PHONE_PAIR_LINK"], !raw.isEmpty else {
            throw XCTSkip("NDP_STOCK_PHONE_PAIR_LINK is not set")
        }
        let link = try XCTUnwrap(PairLink(urlString: raw), "not a pairing link")
        let identity = ClientIdentity(appVersion: "0.1.0-integration", deviceID: "ndpphonetest", model: "integration")
        let creds = try await PairingClient(makeTransport: PinnedSession.pairingFactory, identity: identity).claim(link)
        let device = FakePhoneDevice()
        device.reading = BatteryReading(level: 63, plugged: true)
        let connection = HostConnection(credentials: creds, makeTransport: PinnedSession.factory, identity: identity,
                                        phoneDevice: device)
        _ = await connection.pollOnce()
        XCTAssertEqual(connection.phase(at: Date()), .online)

        // The battery report, as the phone sends it every 30 s.
        connection.phone.setViewport(PanelViewport(width: 852, height: 393))
        connection.phone.report()
        await waitUntil("battery report accepted", timeout: 10) { connection.phone.lastReport != nil }
        let report = try XCTUnwrap(connection.phone.lastReport)
        XCTAssertEqual(report.path, "/api/phone/battery?level=63&plugged=true&viewWidth=852&viewHeight=393")

        // The MACs for Wake-on-LAN (none is sent).
        let (status, body) = try await connection.serviceRead("/api/wake/macs", timeout: 4)
        XCTAssertEqual(status, 200)
        let answer = try AgentStateDecoder.decode(JSONValue.self, from: body)
        XCTAssertNotNil(answer["macs"]?.arrayValue, "an answer with a macs list")

        // No Dictation widget allows typing: the agent refuses with its own reason; nothing is typed.
        let model = DictationModel(options: DictationOptions(control: true), widget: "no-page/no-widget", host: connection,
                                   recognizer: nil)
        let typed = await model.send("stock check")
        XCTAssertFalse(typed)
        guard case let .refused(reason) = model.note else { return XCTFail("note: \(String(describing: model.note))") }
        XCTAssertTrue(reason.hasPrefix("typing is off"), reason)

        print("STOCK-PHONE battery=\(report.path) claim-macs=\(creds.macs.count) wake-macs=\(answer["macs"]?.arrayValue?.count ?? -1) dictate=\(reason)")
        connection.invalidate()
        #else
        throw XCTSkip("needs Security")
        #endif
    }
}
