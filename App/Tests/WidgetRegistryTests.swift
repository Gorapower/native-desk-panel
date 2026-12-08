import DeskPanelKit
import XCTest
@testable import NativeDeskPanel

/// The registry contract the widget slices plug into (see AGENTS.md › Widget registry).
final class WidgetRegistryTests: XCTestCase {
    func testOneGroupPerWidgetSlice() {
        let slices = WidgetRegistry.groups.map(\.slice)
        XCTAssertEqual(Set(slices).count, slices.count, "a slice has two groups")
        XCTAssertEqual(Set(slices), Set(WidgetSlice.allCases), "every widget slice has its group")
    }

    func testEachGroupRegistersOnlyItsOwnTypes() {
        for group in WidgetRegistry.groups {
            for entry in group.entries {
                let owner = WidgetCatalog.type(entry.type)?.slice
                XCTAssertEqual(owner, group.slice,
                               "\(entry.type) is registered by \(group.slice.rawValue) but belongs to \(owner?.rawValue ?? "no slice")")
            }
        }
    }

    func testNoTypeIsRegisteredTwice() {
        let types = WidgetRegistry.groups.flatMap { $0.entries.map(\.type) }
        XCTAssertEqual(Set(types).count, types.count)
        XCTAssertEqual(WidgetRegistry.byType.count, types.count)
    }

    func testIOSExceptionsAreNeverRegistered() {
        for type in WidgetCatalog.all where type.status == .iosException {
            XCTAssertNil(WidgetRegistry.registration(for: type.type))
        }
    }
}
