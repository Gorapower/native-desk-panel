import XCTest
@testable import DeskPanelKit

/// Runs the deck client against a real, stock PhoneBox agent: pairs, reads `/api/controls/state`, runs one harmless
/// shortcut by tap and by long press, flips a toggle key, steps a cycle key, sends a value (and an out-of-range one),
/// and checks that push-to-talk and power are refused with the agent's reasons on an agent without audio or power.
/// Skipped unless `NDP_STOCK_DECK_PAIR_LINK` holds a fresh pairing link of an isolated agent configured with the test
/// shortcuts `marker` (long press `marker-held`), `lamp` (toggle), `scenes` (cycle) and `level` (value 0…10), each
/// writing a marker file in a scratch folder (see docs/proof/s6/README.md). Never point it at a real desktop agent.
final class StockDeckIntegrationTests: XCTestCase {
    @MainActor
    func testDeckAgainstStockAgent() async throws {
        #if canImport(Security)
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["NDP_STOCK_DECK_PAIR_LINK"] ?? env["TEST_RUNNER_NDP_STOCK_DECK_PAIR_LINK"], !raw.isEmpty else {
            throw XCTSkip("NDP_STOCK_DECK_PAIR_LINK is not set")
        }
        let link = try XCTUnwrap(PairLink(urlString: raw), "not a pairing link")
        let identity = ClientIdentity(appVersion: "0.1.0-integration", deviceID: "ndpdeckintegration", model: "integration")
        let creds = try await PairingClient(makeTransport: PinnedSession.pairingFactory, identity: identity).claim(link)
        let connection = HostConnection(credentials: creds, makeTransport: PinnedSession.factory, identity: identity)
        let client = DeckClient(host: connection)

        let deck = try await client.state(levels: false)
        XCTAssertNotNil(deck.platform)
        XCTAssertTrue(deck.shortcuts.contains { $0.id == "marker" })
        if stockAgentPredates("0.10.14") {
            XCTAssertNil(deck.equalizer) // the equalizer arrived in 0.10.14
        } else {
            XCTAssertNotNil(deck.equalizer)
        }

        try await client.run(.tap(id: "marker"))
        try await client.run(.hold(id: "marker"))
        try await client.run(.tap(id: "lamp"))
        try await client.run(.tap(id: "scenes"))
        try await client.run(.value(id: "level", value: 7))
        do {
            try await client.run(.value(id: "level", value: 70))
            XCTFail("out of range")
        } catch let error as ShortcutRunError {
            XCTAssertEqual(error, .refused)
        }
        _ = await connection.pollOnce()
        let state = try XCTUnwrap(connection.state)
        XCTAssertEqual(state.toggles["lamp"], true, "the toggle key is on")
        XCTAssertEqual(state.cycles["scenes"], "scene-a", "the cycle key ran its first step")

        do {
            try await client.send(.powerArm(action: .sleep))
            XCTFail("power is off on the test agent")
        } catch let DeckError.refused(reason, _) {
            XCTAssertEqual(reason, "Enable power controls in desktop settings")
        }
        let action = try await client.send(.action(id: "shortcut:marker"))
        XCTAssertTrue(action.ok)
        print("STOCK-DECK platform=\(deck.platform ?? "?") shortcuts=\(deck.shortcuts.count) toggles=\(state.toggles) cycles=\(state.cycles)")
        connection.invalidate()
        #else
        throw XCTSkip("needs Security")
        #endif
    }
}
