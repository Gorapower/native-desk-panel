import DeskPanelKit
import SwiftUI
import XCTest
@testable import NativeDeskPanel

/// S3: every system widget renders from Windows, Linux and macOS `state` payloads (and a state with readings missing),
/// through the registry, on the host whose page holds it.
@MainActor
final class SystemWidgetsTests: XCTestCase {
    /// The Kit's fixtures, read from the source tree (the Simulator shares the Mac's file system).
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Packages/DeskPanelKit/Tests/DeskPanelKitTests/Fixtures")

    private static let states = [
        "stock-0.10.19/system/state-linux.json",
        "synthetic/system/state-windows.json",
        "synthetic/system/state-windows-no-sensors.json",
        "synthetic/system/state-macos.json",
        "synthetic/system/state-pc-missing-readings.json",
    ]

    private static let widgets: [(type: String, options: JSONValue, w: Int, h: Int)] = [
        ("stat", .object(["metric": .string("cpu")]), 3, 2),
        ("stat", .object(["metric": .string("net")]), 3, 2),
        ("stat", .object(["metric": .string("cputemp")]), 3, 2),
        ("gauge", .object(["metric": .string("ram")]), 2, 3),
        ("gauge", .object(["metric": .string("gputemp")]), 2, 3),
        ("chart", .object(["metrics": .array([.string("cpu")])]), 6, 3),
        ("chart", .object(["metrics": .array([.string("down"), .string("up"), .string("bogus")])]), 6, 3),
        ("meters", .object([:]), 6, 3),
        ("gpu", .object(["adapter": .string("0")]), 4, 4),
        ("gpu", .object(["adapter": .string("1")]), 4, 4),
        ("topprocs", .object([:]), 4, 3),
        ("processes", .object([:]), 12, 6),
        ("apps", .object([:]), 6, 4),
        ("app-console", .object([:]), 6, 4),
        ("command", .object([:]), 4, 2),
        ("batteries", .object([:]), 4, 3),
        ("onair", .object([:]), 3, 2),
        ("meeting-status", .object([:]), 6, 4),
    ]

    func testEverySystemTypeIsRegistered() {
        for type in WidgetCatalog.all where type.slice == .s3 {
            XCTAssertNotNil(WidgetRegistry.registration(for: type.type), type.type)
        }
    }

    func testEveryWidgetRendersFromEachPlatformsState() async throws {
        for path in Self.states {
            let body = try Data(contentsOf: Self.fixtures.appendingPathComponent(path))
            let connection = HostConnection(
                credentials: HostCredentials(name: "Fixture", hosts: ["10.0.0.2"], port: 18766, token: "FIXTURE-TOKEN-S3",
                                             fingerprint: String(repeating: "ab", count: 32)),
                makeTransport: { _, _ in StateTransport(state: body) }, identity: ClientIdentity(appVersion: "test", deviceID: "test", model: "test"))
            _ = await connection.pollOnce()
            XCTAssertNotNil(connection.session.state, path)
            for (index, spec) in Self.widgets.enumerated() {
                let widget = PanelWidget(id: "w\(index)", type: spec.type, w: spec.w, h: spec.h, options: spec.options)
                let page = PanelPage(id: "system", title: "System", widgets: [widget])
                let context = WidgetContext(connection: connection, page: page, widget: widget,
                                            key: WidgetKey(hostID: connection.id, pageID: page.id, widgetID: widget.id),
                                            place: GridRect(x: 0, y: 0, w: spec.w, h: spec.h), mode: .landscape)
                let renderer = ImageRenderer(content: WidgetView(context: context)
                    .frame(width: CGFloat(spec.w) * 60, height: CGFloat(spec.h) * 60))
                renderer.scale = 1
                XCTAssertNotNil(renderer.uiImage, "\(spec.type) from \(path)")
            }
        }
    }
}

/// Answers `/api/state` with a fixture and every other read with 404 (the widgets then show their waiting notes).
private final class StateTransport: AgentTransport, @unchecked Sendable {
    let state: Data
    init(state: Data) { self.state = state }

    func send(_ request: URLRequest) async throws -> (HTTPURLResponse, Data) {
        let isState = request.url?.path == "/api/state"
        let response = HTTPURLResponse(url: request.url!, statusCode: isState ? 200 : 404, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        return (response, isState ? state : Data())
    }

    func openStream(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        throw TransportError.cannotConnect
    }

    func invalidate() {}
}
