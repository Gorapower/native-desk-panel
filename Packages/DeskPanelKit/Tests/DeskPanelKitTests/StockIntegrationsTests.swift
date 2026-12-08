import XCTest
@testable import DeskPanelKit

/// Runs the S9 integration reads and refused commands against a real, stock PhoneBox agent over its Wi-Fi port:
/// pairs, decodes every agent-fed route (Docker, Home Assistant, MQTT, Slack, clipboard, GitHub stars, websites,
/// printers, photos, calendar, Steam), checks that the commands the agent refuses come back with its reasons (a 403
/// as "not allowed on the computer"), and waits for a value pushed through the webhook API to reach the session.
/// Skipped unless `NDP_STOCK_S9_PAIR_LINK` holds a fresh pairing link of an isolated agent with no integration set up
/// (`AGENTS.md` › Proof › 4). Meanwhile push `ndp-s9-check` to the agent:
/// `curl -X POST http://127.0.0.1:18765/api/push/ndp-s9-check -H 'Content-Type: application/json' -d '{"value":"passed"}'`.
/// Never point it at a real desktop agent.
final class StockIntegrationsTests: XCTestCase {
    @MainActor
    func testAgentFedRoutesAgainstStockAgent() async throws {
        #if canImport(Security)
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["NDP_STOCK_S9_PAIR_LINK"] ?? env["TEST_RUNNER_NDP_STOCK_S9_PAIR_LINK"], !raw.isEmpty else {
            throw XCTSkip("NDP_STOCK_S9_PAIR_LINK is not set")
        }
        let link = try XCTUnwrap(PairLink(urlString: raw), "not a pairing link")
        let identity = ClientIdentity(appVersion: "0.1.0-integration", deviceID: "ndps9integration", model: "integration")
        let creds = try await PairingClient(makeTransport: PinnedSession.pairingFactory, identity: identity).claim(link)
        let connection = HostConnection(credentials: creds, makeTransport: PinnedSession.factory, identity: identity)
        let client = ServiceClient(host: connection)
        let widget = WidgetKey(hostID: connection.id, pageID: "home", widgetID: "w1")

        let docker = try await client.read(DockerOptions.path, as: DockerAnswer.self)
        XCTAssertFalse(docker.control)
        let ha = try await client.read(HAOptions.paths(["light.desk"])[0], as: HAStates.self)
        XCTAssertFalse(ha.configured)
        let mqtt = try await client.read(MQTTStatus.path, as: MQTTStatus.self)
        XCTAssertEqual(mqtt.state, "off")
        let slack = try await client.read(SlackAnswer.path, as: SlackAnswer.self)
        XCTAssertFalse(slack.enabled)
        let clipboard = try await client.read(ClipboardAnswer.path, as: ClipboardAnswer.self)
        XCTAssertFalse(clipboard.recording)
        let stars = try await client.read(GitHubStarsAnswer.path, as: GitHubStarsAnswer.self)
        XCTAssertTrue(stars.repos.isEmpty)
        if stockAgentPredates("0.10.14") {
            // `/api/websites` arrived in 0.10.14; an older agent refuses the unknown route with 403
            do {
                _ = try await client.read(WebsitesAnswer.path, as: WebsitesAnswer.self)
                XCTFail("websites answered on an agent before 0.10.14")
            } catch let error as ServiceError {
                XCTAssertEqual(error, .notAllowed)
            }
        } else {
            let sites = try await client.read(WebsitesAnswer.path, as: WebsitesAnswer.self)
            XCTAssertFalse(sites.enabled)
        }
        for kind in PrinterKind.allCases {
            let printers = try await client.read(kind.path, as: PrintersAnswer.self)
            XCTAssertFalse(printers.enabled, kind.rawValue)
        }
        let photos = try await client.read(PhotoFrameList.path, as: PhotoFrameList.self)
        XCTAssertTrue(photos.ids.isEmpty)
        let calendar = try await client.read(CalendarAnswer.path, as: CalendarAnswer.self)
        XCTAssertTrue(calendar.events.isEmpty)
        let steam = try await client.read(SteamAnswer.path, as: SteamAnswer.self)
        XCTAssertFalse(steam.enabled)
        let library = try await client.read(SteamLibraryAnswer.path, as: SteamLibraryAnswer.self)
        XCTAssertFalse(library.enabled)
        let (cameraStatus, cameraBody) = try await connection.serviceRead(CameraOptions.path(widget: widget, fresh: true, screen: false), timeout: 10)
        XCTAssertEqual(CameraAnswer(status: cameraStatus, body: cameraBody), .state("unknown"))

        func refusal(_ path: String) async -> ServiceError? {
            do {
                try await client.action(path)
                return nil
            } catch {
                return error as? ServiceError
            }
        }
        let dockerRefusal = await refusal(DockerAction.stop.path(container: "abc123def456"))
        XCTAssertEqual(dockerRefusal, .refused("starting and stopping containers is turned off in the widget's settings"))
        let haRefusal = await refusal(HAOptions.togglePath("light.desk"))
        XCTAssertEqual(haRefusal, .refused("switching this entity is not allowed in the widget's settings"))
        let mqttRefusal = await refusal(MQTTOptions.actionPath("garage", widget: widget))
        XCTAssertEqual(mqttRefusal, .notAllowed)
        XCTAssertEqual(mqttRefusal.map(MQTTOptions.describe), "Not allowed on the computer: this widget may not send this action.")
        let clipRefusal = await refusal(ClipboardAnswer.usePath(3, widget: widget))
        XCTAssertEqual(clipRefusal, .notAllowed)
        let steamRefusal = await refusal(SteamLibraryAnswer.launchPath("10", widget: widget))
        XCTAssertEqual(steamRefusal, .coded(code: "off", error: "Turn on \"Let the phone start games\" in this Steam library widget's settings"))

        // The running connection polls (or streams) the state and loads /api/push when pushVersion changes.
        connection.start()
        var pushed: JSONValue?
        for _ in 0..<40 {
            if let item = connection.session.push?.items["ndp-s9-check"] {
                pushed = item
                break
            }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        let item = try XCTUnwrap(pushed, "push ndp-s9-check to the agent while this test runs")
        let view = PushView(item: item)
        print("STOCK-S9 docker.available=\(docker.snapshot.available) mqtt=\(mqtt.state) calendar.updated=\(calendar.updated) "
              + "push=\(PushFormat.value(view.value)) level=\(view.shownLevel?.rawValue ?? "-")")
        connection.stop()
        connection.invalidate()
        #else
        throw XCTSkip("needs Security")
        #endif
    }
}
