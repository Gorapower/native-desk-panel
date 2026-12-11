import XCTest
@testable import DeskPanelKit

/// The Computers widget (`pcswitch`): its title option and when it offers switching.
final class ComputerSwitchTests: XCTestCase {
    private func options(_ json: String) throws -> ComputerSwitchOptions {
        ComputerSwitchOptions(try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)))
    }

    func testTitleOption() throws {
        XCTAssertEqual(try options("null").title, .standard)
        XCTAssertEqual(try options("{}").title, .standard)
        XCTAssertEqual(try options(#"{"title":""}"#).title, .none)
        XCTAssertEqual(try options(#"{"title":"  "}"#).title, .none)
        XCTAssertEqual(try options(#"{"title":"Desks"}"#).title, .custom("Desks"))
        XCTAssertEqual(try options(#"{"title":3}"#).title, .standard)
    }

    func testCompactBelowThreeByTwo() {
        XCTAssertTrue(ComputerSwitchOptions.isCompact(GridRect(x: 0, y: 0, w: 2, h: 1)))
        XCTAssertTrue(ComputerSwitchOptions.isCompact(GridRect(x: 0, y: 0, w: 6, h: 1)))
        XCTAssertTrue(ComputerSwitchOptions.isCompact(GridRect(x: 0, y: 0, w: 2, h: 4)))
        XCTAssertFalse(ComputerSwitchOptions.isCompact(GridRect(x: 0, y: 0, w: 3, h: 2)))
        XCTAssertFalse(ComputerSwitchOptions.isCompact(GridRect(x: 0, y: 0, w: 4, h: 2)))
    }

    @MainActor
    func testSwitchingNeedsTwoComputersAndOnlyMovesThePicker() throws {
        let factory = FakeTransportFactory { _ in { _ in throw TransportError.cannotConnect } }
        let registry = HostRegistry(store: InMemoryCredentialStore(), makeTransport: factory.factory, identity: .test)
        let a = try registry.add(credentials(name: "Studio PC", fingerprint: String(repeating: "a", count: 64)))
        let picker = HostPicker(pick: a.id)
        XCTAssertFalse(ComputerSwitchOptions.offersSwitching(picker.choices(in: registry, at: Date())))
        let b = try registry.add(credentials(name: "Linux Box", fingerprint: String(repeating: "b", count: 64),
                                            pairedAt: Date(timeIntervalSince1970: 1)))
        let choices = picker.choices(in: registry, at: Date())
        XCTAssertTrue(ComputerSwitchOptions.offersSwitching(choices))
        XCTAssertEqual(choices.map(\.name), ["Studio PC", "Linux Box"])
        XCTAssertEqual(choices.map(\.isShown), [true, false])
        picker.select(b.id)
        XCTAssertEqual(picker.shown, b.id)
        XCTAssertEqual(picker.choices(in: registry, at: Date()).map(\.isShown), [false, true])
    }
}
