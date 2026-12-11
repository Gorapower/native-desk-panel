import Foundation
import XCTest
@testable import DeskPanelKit

// S9: agent-fed integrations. The fixtures under Fixtures/synthetic/{docker,homeassistant,mqtt,push,slack,clipboard,
// github,websites,printers,camera,photos,calendar,steam}/ are written from the agent 0.10.19 C# records and the web
// panel (no Docker, Home Assistant, MQTT broker, Slack, GitHub, printer, camera, Immich or Steam account was used);
// Fixtures/stock-0.10.19/integrations/ holds the answers a stock 0.10.19 agent gave with these integrations off.

private func decode<T: Decodable>(_ type: T.Type, _ path: String) throws -> T {
    try JSONDecoder().decode(T.self, from: Fixture.data(path))
}

private let widget = WidgetKey(hostID: HostID(String(repeating: "a", count: 64)), pageID: "home", widgetID: "w7")

/// Sends one command through a fresh client on `host`, returning the error it threw.
@MainActor
private func refusal(_ host: FakeServiceHost, _ path: String) async -> ServiceError? {
    do {
        try await ServiceClient(host: host).action(path)
        return nil
    } catch {
        return error as? ServiceError
    }
}

final class DockerTests: XCTestCase {
    func testDecodesContainersAndTheirReadings() throws {
        let answer = try decode(DockerAnswer.self, "synthetic/docker/docker.json")
        XCTAssertTrue(answer.control)
        XCTAssertEqual(answer.snapshot.containers.count, 7)
        let grafana = answer.snapshot.containers[0]
        XCTAssertEqual(grafana.reading, "0.4% · 92.3MiB")
        XCTAssertEqual(grafana.detail, "monitoring · grafana/grafana:11.3.0")
        XCTAssertEqual(grafana.tone, .good)
        XCTAssertEqual(grafana.actions, [.restart, .stop])
        let prometheus = answer.snapshot.containers[2]
        XCTAssertEqual(prometheus.reading, "Up 3 hours (health: starting)", "no stats yet: docker's status")
        XCTAssertEqual(prometheus.tone, .warning)
        XCTAssertEqual(answer.snapshot.containers[3].tone, .bad, "unhealthy")
        let backup = answer.snapshot.containers[4]
        XCTAssertEqual(backup.reading, "Exited (0) 5 hours", "trailing ago removed")
        XCTAssertEqual(backup.tone, .off)
        XCTAssertEqual(backup.actions, [.start])
        XCTAssertEqual(answer.snapshot.containers[5].tone, .warning, "paused")
    }

    func testFilterStoppedAndMessages() throws {
        let answer = try decode(DockerAnswer.self, "synthetic/docker/docker.json")
        let all = DockerOptions(.object([:]))
        XCTAssertEqual(all.count(answer), "4/7")
        let app = DockerOptions(.object(["filter": .string("APP"), "stopped": .bool(false)]))
        guard case let .rows(rows) = app.body(answer) else { return XCTFail("rows") }
        XCTAssertEqual(rows.map(\.name), ["postgres", "web"], "project match, running only")
        let none = DockerOptions(.object(["filter": .string("backup"), "stopped": .bool(false)]))
        XCTAssertEqual(none.body(answer), .message("No running containers (1 stopped)."))
        XCTAssertEqual(DockerOptions(.object(["filter": .string("zzz")])).body(answer), .message("No containers match “zzz”."))
        XCTAssertEqual(all.body(try decode(DockerAnswer.self, "synthetic/docker/docker-loading.json")), .loading)
        XCTAssertEqual(all.body(try decode(DockerAnswer.self, "synthetic/docker/docker-not-installed.json")),
                       .message("Docker is not installed (no docker or podman command found)"))
        XCTAssertEqual(all.body(try decode(DockerAnswer.self, "synthetic/docker/docker-empty.json")), .message("No containers."))
        XCTAssertFalse(try decode(DockerAnswer.self, "synthetic/docker/docker-control-off.json").control)
    }

    @MainActor
    func testActionsGoToTheirHostOnceAndKeepTheAgentsReason() async throws {
        let host = FakeServiceHost()
        host.answer = { _ in (400, try Fixture.data("synthetic/docker/docker-action-refused-400.json")) }
        let error = await refusal(host, DockerAction.stop.path(container: "3f2a9c1d7e44"))
        XCTAssertEqual(error, .refused("starting and stopping containers is turned off in the widget's settings"))
        XCTAssertEqual(host.posts, ["/api/docker/3f2a9c1d7e44/stop"])
        host.answer = { _ in throw HostCommandError.noAnswer }
        let lost = await refusal(host, DockerAction.restart.path(container: "a b"))
        XCTAssertEqual(lost, .unknownOutcome)
        XCTAssertEqual(host.posts.count, 2, "a command that got no answer is not sent again")
        XCTAssertEqual(host.posts.last, "/api/docker/a%20b/restart")
        host.answer = { _ in (403, Data()) }
        let gate = await refusal(host, DockerAction.start.path(container: "x"))
        XCTAssertEqual(gate, .notAllowed)
        XCTAssertEqual(gate?.message, "Not allowed on the computer.")
    }
}

final class HomeAssistantTests: XCTestCase {
    func testStatesAndTheirWords() throws {
        let states = try decode(HAStates.self, "synthetic/homeassistant/ha-states.json")
        XCTAssertTrue(states.configured)
        let byID = Dictionary(states.entities.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(byID["light.desk_lamp"]?.isOn, true)
        XCTAssertEqual(byID["sensor.office_temperature"]?.stateText, "21.5 °C")
        XCTAssertEqual(byID["sensor.office_power"]?.stateText, "144 W")
        XCTAssertEqual(byID["binary_sensor.front_door"]?.stateText, "Closed")
        XCTAssertEqual(byID["binary_sensor.hall_motion"]?.stateText, "Detected")
        XCTAssertEqual(byID["scene.movie_night"]?.stateText, "Run")
        XCTAssertEqual(byID["lock.front_door"]?.stateText, "Locked")
        XCTAssertEqual(byID["switch.garage_heater"]?.stateText, "Unavailable")
        XCTAssertEqual(byID["sensor.not_in_home_assistant"]?.stateText, "—")
        XCTAssertEqual(byID["climate.office"]?.isOn, true)
        let refused = try decode(HAStates.self, "synthetic/homeassistant/ha-states-not-configured.json")
        XCTAssertFalse(refused.configured)
        XCTAssertNotNil(refused.error)
    }

    func testItemsControlAndBatchedPaths() throws {
        let options: JSONValue = .object([
            "control": .bool(true),
            "items": .array([
                .object(["id": .string("light.desk_lamp"), "name": .string("Lamp")]),
                .object(["id": .string("sensor.office_temperature"), "control": .bool(false)]),
                .object(["id": .string("light.desk_lamp")]),
                .object(["id": .string("not-an-entity")]),
                .object(["id": .string("switch.garage_heater")]),
            ]),
        ])
        let o = HAOptions(options)
        XCTAssertEqual(o.items.map(\.id), ["light.desk_lamp", "sensor.office_temperature", "switch.garage_heater"])
        XCTAssertEqual(o.items[0].name, "Lamp")
        XCTAssertEqual(o.paths, ["/api/ha/states?ids=light.desk_lamp%2Csensor.office_temperature%2Cswitch.garage_heater"])
        let tiles = o.tiles(try decode(HAStates.self, "synthetic/homeassistant/ha-states.json"))
        XCTAssertTrue(HAOptions.canSwitch(tiles[0].item, tiles[0].entity))
        XCTAssertFalse(HAOptions.canSwitch(tiles[1].item, tiles[1].entity), "a sensor cannot be switched")
        XCTAssertFalse(HAOptions.canSwitch(tiles[2].item, tiles[2].entity), "unavailable")
        // A missing `control` is off, as the agent reads it; the legacy text list.
        let legacy = HAOptions(.object(["entities": .string("light.a, switch.b;\nnope")]))
        XCTAssertEqual(legacy.items.map(\.id), ["light.a", "switch.b"])
        XCTAssertFalse(legacy.items[0].control)
        let many = HAOptions.paths((0..<400).map { "sensor.entity_number_\($0)" })
        XCTAssertGreaterThan(many.count, 1)
        XCTAssertTrue(many.allSatisfy { $0.count < 6100 })
        XCTAssertEqual(HAOptions.togglePath("light.desk lamp"), "/api/ha/toggle/light.desk%20lamp")
    }

    @MainActor
    func testToggleRefusalKeepsTheAgentsText() async throws {
        let host = FakeServiceHost()
        host.answer = { _ in (400, try Fixture.data("synthetic/homeassistant/ha-toggle-refused-400.json")) }
        let error = await refusal(host, HAOptions.togglePath("lock.front_door"))
        XCTAssertEqual(error, .refused("switching this entity is not allowed in the widget's settings"))
        XCTAssertEqual(host.posts, ["/api/ha/toggle/lock.front_door"])
    }

    func testDashboardAddresses() throws {
        let config = try Fixture.json("synthetic/homeassistant/config-homeassistant.json")
        let data = try JSONSerialization.data(withJSONObject: config)
        let json = try JSONDecoder().decode(JSONValue.self, from: data)
        let dash = HADashboard(options: .object(["dashboard": .string("/energy/overview/")]), config: json)
        XCTAssertEqual(dash.bases.first?.absoluteString, "http://homeassistant.local:8123")
        XCTAssertEqual(dash.url(on: dash.bases[0])?.absoluteString, "http://homeassistant.local:8123/energy/overview?kiosk")
        let own = HADashboard(options: .object(["address": .string("https://ha.example.com/"), "kiosk": .bool(false),
                                                "dashboard": .string("bad path!")]), config: json)
        XCTAssertEqual(own.bases.map(\.absoluteString), ["https://ha.example.com"])
        XCTAssertEqual(own.url(on: own.bases[0])?.absoluteString, "https://ha.example.com/lovelace")
        let off = try JSONDecoder().decode(JSONValue.self, from: Fixture.data("synthetic/homeassistant/config-homeassistant-off.json"))
        XCTAssertTrue(HADashboard(options: .object([:]), config: off).bases.isEmpty)
    }
}

final class MQTTTests: XCTestCase {
    func testStatusLines() throws {
        XCTAssertEqual(try decode(MQTTStatus.self, "synthetic/mqtt/mqtt-status.json").text, "Connected")
        let error = try decode(MQTTStatus.self, "synthetic/mqtt/mqtt-status-error.json")
        XCTAssertEqual(error.tone, .bad)
        XCTAssertEqual(error.text, "The broker refused the user name or password.")
        XCTAssertEqual(error.lastMessageAt, 1_796_711_000_000)
        XCTAssertEqual(try decode(MQTTStatus.self, "synthetic/mqtt/mqtt-status-off.json").tone, .off)
    }

    func testActionsOnlyWithControlAndOnlyThoseTheComputerOffers() throws {
        let config = try JSONDecoder().decode(JSONValue.self, from: Fixture.data("synthetic/mqtt/config-mqtt-actions.json"))
        let on = MQTTOptions(.object(["control": .bool(true), "actions": .string("desk-dim, garage-door, gone"),
                                      "keys": .string("office-temp,desk-lamp-state")]))
        XCTAssertEqual(on.keys, ["office-temp", "desk-lamp-state"])
        let actions = on.actions(config: config)
        XCTAssertEqual(actions.map(\.id), ["desk-dim", "garage-door"])
        XCTAssertEqual(actions[0].kind, .slider)
        XCTAssertEqual(actions[0].snap(131), 130)
        XCTAssertEqual(actions[0].valueText(300), "255")
        XCTAssertTrue(actions[1].askFirst)
        XCTAssertTrue(MQTTOptions(.object(["actions": .string("desk-dim")])).actions(config: config).isEmpty, "control off")
        let none = try JSONDecoder().decode(JSONValue.self, from: Fixture.data("synthetic/mqtt/config-mqtt-actions-none.json"))
        XCTAssertTrue(on.actions(config: none).isEmpty)
        let fine = MQTTActionDefinition(.object(["id": .string("t"), "kind": .string("slider"),
                                                 "range": .object(["min": .number(-2.5), "max": .number(40), "step": .number(0.5)])]))!
        XCTAssertEqual(fine.decimals, 1)
        XCTAssertEqual(fine.valueText(37.26), "37.5")
        XCTAssertEqual(fine.valueText(-9), "-2.5")
        // The last step may not reach the maximum: the agent publishes the last step inside the range.
        let coarse = MQTTActionDefinition(.object(["id": .string("c"), "kind": .string("slider"),
                                                   "range": .object(["min": .number(0), "max": .number(100), "step": .number(60)])]))!
        XCTAssertEqual(coarse.valueText(100), "60")
        XCTAssertEqual(coarse.valueText(95), "60")
        XCTAssertEqual(coarse.top, 60)
        XCTAssertEqual(coarse.valueText(20), "0")
        let huge = MQTTActionDefinition(.object(["id": .string("h"), "kind": .string("slider"),
                                                 "range": .object(["min": .number(0), "max": .number(999_999_999.5),
                                                                   "step": .number(1_000_000_000)])]))!
        XCTAssertEqual(huge.top, 0, "decimal arithmetic, like the agent")
    }

    func testToggleStateAndActionPath() throws {
        let push = try decode(PushValues.self, "synthetic/mqtt/push-mqtt.json")
        XCTAssertEqual(MQTTState.isOn(push.items["desk-lamp-state"]), true, "\"ON\" is on")
        XCTAssertNil(MQTTState.isOn(push.items["missing"]))
        // The agent's DataIsOn: objects, arrays and null are off (it would send the on payload).
        XCTAssertEqual(MQTTState.isOn(.object(["data": .object(["power": .number(1)])])), false)
        XCTAssertEqual(MQTTState.isOn(.object(["data": .array([.number(1)])])), false)
        XCTAssertEqual(MQTTState.isOn(.object(["data": .null])), false)
        XCTAssertEqual(MQTTState.isOn(.object(["data": .object(["value": .string("on")])])), true)
        XCTAssertEqual(MQTTState.number(push.items["desk-brightness"]), 128)
        XCTAssertEqual(MQTTOptions.actionPath("desk-dim", widget: widget.card("c1"), value: "130"),
                       "/api/mqtt/action/desk-dim?widget=home%2Fw7%3Ac1&value=130")
    }

    @MainActor
    func testRefusalsByCodeAnd403IsNotAllowedOnTheComputer() async throws {
        let host = FakeServiceHost()
        let cases: [(Int, String, String)] = [
            (403, "mqtt-action-refused-403.json", "Not allowed on the computer: this widget may not send this action."),
            (409, "mqtt-action-state-unknown-409.json", "The state of this toggle is not known yet."),
            (409, "mqtt-action-not-connected-409.json", "MQTT is not connected on the computer."),
            (429, "mqtt-action-rate-429.json", "Too many taps. Try again in a moment."),
            (502, "mqtt-action-broker-refused-502.json", "The broker did not take the message."),
        ]
        for (status, file, sentence) in cases {
            host.answer = { _ in (status, try Fixture.data("synthetic/mqtt/" + file)) }
            let error = await refusal(host, MQTTOptions.actionPath("garage-door", widget: widget))
            XCTAssertEqual(error.map(MQTTOptions.describe), sentence, file)
        }
        XCTAssertEqual(host.posts.count, cases.count, "each sent once")
    }
}

final class PushViewTests: XCTestCase {
    func testValuesReadLikeThePanel() throws {
        let push = try decode(PushValues.self, "synthetic/push/push-values.json")
        XCTAssertFalse(push.items.isEmpty)
        let plain = PushView(item: .object(["data": .number(21.46), "at": .number(1000)]))
        XCTAssertEqual(PushFormat.value(plain.value), "21.5")
        XCTAssertEqual(plain.style(nil), .big)
        let status = PushView(item: .object(["data": .object(["status": .string("passed"), "label": .string("CI"),
                                                               "message": .string("main")])]))
        XCTAssertEqual(status.title, "CI")
        XCTAssertEqual(status.sub, "main")
        XCTAssertEqual(status.shownLevel, .ok)
        let gauge = PushView(item: .object(["data": .object(["value": .number(75), "max": .number(150)])]))
        XCTAssertEqual(gauge.gaugeFraction(min: nil, max: 100) ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(PushView(item: .object(["data": .object(["progress": .number(40)])])).progress ?? 0, 0.4, accuracy: 0.001)
        let list = PushView(item: .object(["data": .array([.object(["name": .string("api"), "status": .string("down")]),
                                                            .number(3)])]))
        XCTAssertEqual(list.style("auto"), .list)
        XCTAssertEqual(list.rows.map(\.label), ["api", nil])
        XCTAssertEqual(list.rows[0].level, .error)
        XCTAssertEqual(list.rows[1].value, "3")
        let object = PushView(item: .object(["data": .object(["b": .number(2), "a": .bool(true)])]))
        XCTAssertEqual(PushFormat.value(object.value), #"{"a":true,"b":2}"#)
        XCTAssertEqual(PushFormat.value(.bool(false)), "Off")
        XCTAssertEqual(PushFormat.value(.number(1234.5)), "1235")
        XCTAssertEqual(PushFormat.value(.number(1e30)), "1000000000000000019884624838656", "beyond Int: formatted, no crash")
        XCTAssertEqual(HAEntity(id: "sensor.big", state: "1e300").stateText.count, 301)
        XCTAssertEqual(PushFormat.ago(seconds: 30), "just now")
        XCTAssertEqual(PushFormat.ago(seconds: 7200), "2 h ago")
    }
}

final class SlackTests: XCTestCase {
    func testListAndTextRule() throws {
        let answer = try decode(SlackAnswer.self, "synthetic/slack/slack.json")
        guard case let .list(snapshot) = SlackRules.body(answer) else { return XCTFail("list") }
        XCTAssertEqual(snapshot.countText, "3 unread")
        XCTAssertEqual(snapshot.items[1].place, nil, "a one-to-one message repeats the sender")
        XCTAssertEqual(snapshot.items[0].place, "#general")
        let soon = Date(timeIntervalSince1970: Double(snapshot.updated!) / 1000 + 60)
        let late = Date(timeIntervalSince1970: Double(snapshot.updated!) / 1000 + 3700)
        XCTAssertNotNil(SlackRules.text(snapshot.items[0], snapshot: snapshot, showText: true, now: soon))
        XCTAssertNil(SlackRules.text(snapshot.items[0], snapshot: snapshot, showText: false, now: soon))
        XCTAssertNil(SlackRules.text(snapshot.items[0], snapshot: snapshot, showText: true, now: late), "an hour-old list hides text")
        XCTAssertEqual(SlackRules.body(try decode(SlackAnswer.self, "synthetic/slack/slack-off.json")),
                       .message("Connect Slack in the computer’s settings (General › Slack)."))
        XCTAssertEqual(try decode(SlackRefresh.self, "synthetic/slack/slack-refresh-retry.json").retryIn, 23)
        XCTAssertTrue(try decode(SlackRefresh.self, "synthetic/slack/slack-refresh-accepted.json").accepted)
    }
}

final class ClipboardHistoryTests: XCTestCase {
    func testWindowsOnlyAndRecording() throws {
        let windows = try decode(ClipboardAnswer.self, "synthetic/clipboard/clipboard-windows.json")
        guard case let .list(items) = windows.body else { return XCTFail("list") }
        XCTAssertEqual(items.first?.id, 14)
        XCTAssertEqual(items[1].chars, 456)
        XCTAssertEqual(try decode(ClipboardAnswer.self, "synthetic/clipboard/clipboard-linux.json").body,
                       .message("Clipboard history works on Windows computers."))
        XCTAssertEqual(try decode(ClipboardAnswer.self, "synthetic/clipboard/clipboard-not-recording.json").body,
                       .message("Turn on “Remember what is copied” in the widget’s settings on the computer."))
        XCTAssertEqual(ClipboardItem(id: 1, text: "a \n\t b", chars: 6, at: 0).line, "a b")
    }

    @MainActor
    func testUseNamesTheWidgetAnd403IsNotAllowed() async throws {
        let host = FakeServiceHost()
        host.answer = { _ in (403, try Fixture.data("synthetic/clipboard/clipboard-use-403.json")) }
        let error = await refusal(host, ClipboardAnswer.usePath(14, widget: widget))
        XCTAssertEqual(error, .notAllowed)
        XCTAssertEqual(host.posts, ["/api/clipboard/14?widget=home%2Fw7"])
        host.answer = { _ in (404, try Fixture.data("synthetic/clipboard/clipboard-use-404.json")) }
        let gone = await refusal(host, ClipboardAnswer.usePath(9, widget: widget))
        XCTAssertEqual(gone, .notOffered)
    }
}

final class GitHubTests: XCTestCase {
    func testPullRequestsChecksAndLinks() throws {
        let work = try JSONDecoder().decode(JSONValue.self, from: Fixture.data("synthetic/github/work-github.json"))
        let github = try XCTUnwrap(GitHubSnapshot.from(work: work))
        XCTAssertEqual(github.user, "fixture-user")
        XCTAssertEqual(github.reviewRequests.count, 2)
        XCTAssertEqual(github.myPrs.map(\.checks), [.passed, .failed, .pending, .none])
        XCTAssertEqual(github.myPrs.map(\.reviewText), ["approved", "changes", nil, nil])
        XCTAssertEqual(github.myPrs[0].label, "desk-tools#409")
        XCTAssertEqual(github.myPrs[0].url?.absoluteString, "https://github.com/example-org/desk-tools/pull/409")
        XCTAssertNil(github.myPrs[3].url, "no link without a repository and number")
        XCTAssertEqual(github.notificationItems[0].url?.absoluteString, "https://github.com/example-org/desk-tools/pull/412")
        XCTAssertNil(github.notificationItems[1].url, "only pull requests open")
        // The stock agent without `gh` signed in: its error, nothing listed.
        let stock = try JSONDecoder().decode(JSONValue.self, from: Fixture.data("stock-0.10.19/state/work.json"))
        let off = try XCTUnwrap(GitHubSnapshot.from(work: stock))
        XCTAssertTrue(off.myPrs.isEmpty)
        XCTAssertNotNil(off.error)
        XCTAssertNil(GitHubSnapshot.from(work: .object([:])))
    }
}

final class StarsAndSitesTests: XCTestCase {
    func testStarsRowsAndChanges() throws {
        let answer = try decode(GitHubStarsAnswer.self, "synthetic/github/github-stars.json")
        let rows = GitHubStars.rows(options: .object(["repos": .array([.string("https://github.com/Example-Org/desk-tools.git"),
                                                                       .string("not a repo")])]), answer: answer)
        XCTAssertEqual(rows[0].repo, "Example-Org/desk-tools")
        XCTAssertEqual(rows[0].found?.stars, 1284, "matched ignoring case")
        XCTAssertEqual(rows[0].owner, "Example-Org")
        XCTAssertNil(rows[1].repo)
        XCTAssertEqual(GitHubStars.change(12), "+12")
        XCTAssertEqual(GitHubStars.change(-1), "\u{2212}1")
        XCTAssertEqual(GitHubStars.change(0), "±0")
        let errors = try decode(GitHubStarsAnswer.self, "synthetic/github/github-stars-errors.json")
        let problems = errors.repos.map(GitHubStars.problem)
        XCTAssertTrue(problems.contains("Not found, or not public"))
        XCTAssertTrue(problems.contains("Over 8 repositories in all: not read"))
        XCTAssertTrue(errors.repos.contains { $0.error == "network" && $0.stars != nil && GitHubStars.problem($0) == nil },
                      "a known count stays when only GitHub could not be reached")
    }

    func testWebsitesDetailSelectionAndAutoHide() throws {
        let answer = try decode(WebsitesAnswer.self, "synthetic/websites/websites.json")
        XCTAssertEqual(answer.sites[0].detail(times: true), "184 ms")
        XCTAssertEqual(answer.sites[0].detail(times: false), "200")
        XCTAssertEqual(answer.sites[1].detail(times: true), "503 · unexpected status")
        XCTAssertEqual(answer.sites[2].detail(times: true), "no answer")
        let some = WebsitesOptions(.object(["sites": .string("shop, Blog")]))
        XCTAssertEqual(some.shown(answer.sites).map(\.id), ["blog", "shop"], "the computer's order")
        let hide = WebsitesOptions(.object(["autoHide": .bool(true)]))
        XCTAssertFalse(hide.hidden(answer))
        XCTAssertTrue(hide.hidden(try decode(WebsitesAnswer.self, "synthetic/websites/websites-all-up.json")))
        XCTAssertFalse(try decode(WebsitesAnswer.self, "synthetic/websites/websites-off.json").enabled)
    }
}

final class PrinterTests: XCTestCase {
    func testKlipperPrintingCard() throws {
        let answer = try decode(PrintersAnswer.self, "synthetic/printers/klipper-printing.json")
        let printer = answer.printers[0]
        let at = Date(timeIntervalSince1970: Double(printer.job!.remainingAt!) / 1000 + 130)
        let card = PrinterCard(printer, kind: .klipper, now: at)
        XCTAssertEqual(card.label, "Printing · 42%")
        XCTAssertEqual(card.progress ?? 0, 0.42, accuracy: 0.001)
        XCTAssertEqual(card.remaining ?? 0, 5000, accuracy: 0.5, "counts down from when the agent computed it")
        XCTAssertEqual(card.layer, "Layer 87/210")
        XCTAssertEqual(card.temperatures.map(\.label), ["T0", "T1", "T2", "T3", "Bed", "Chamber"])
        XCTAssertEqual(card.temperatures[0].text, "220/220°")
        XCTAssertEqual(card.temperatures[2].text, "26°", "no target when it is 0")
        XCTAssertEqual(PrinterCard.duration(5000), "1 h 23 min")
    }

    func testStatesErrorsAndOtherPrinters() throws {
        let klipper = try decode(PrintersAnswer.self, "synthetic/printers/klipper-idle-paused-error.json")
        let cards = klipper.printers.map { PrinterCard($0, kind: .klipper, now: Date()) }
        XCTAssertTrue(cards.contains { $0.phase == .paused && $0.doneAt == nil && $0.remaining != nil })
        XCTAssertTrue(cards.contains { $0.phase == .offline && $0.note != nil })
        XCTAssertTrue(cards.contains { $0.phase == .failed && $0.note != nil }, "shutdown shows Klipper's message")
        let bambu = try decode(PrintersAnswer.self, "synthetic/printers/bambu-finished-failed-error.json")
        let failed = bambu.printers.map { PrinterCard($0, kind: .bambu, now: Date()) }.first { $0.phase == .failed }
        XCTAssertEqual(failed?.note, "Printer error 300400C")
        let running = try decode(PrintersAnswer.self, "synthetic/printers/bambu-printing.json")
        XCTAssertEqual(running.printers[0].job?.remainingSec, 84 * 60, "remainingMin in seconds")
        XCTAssertEqual(PrinterCard(running.printers[0], kind: .bambu, now: Date()).temperatures.first?.label, "Nozzle")
        let octo = try decode(PrintersAnswer.self, "synthetic/printers/octoprint-offline-complete-error.json")
        let octoCards = octo.printers.map { PrinterCard($0, kind: .octoprint, now: Date()) }
        XCTAssertTrue(octoCards.contains { $0.phase == .notConnected && $0.progress == nil })
        XCTAssertTrue(octoCards.contains { $0.phase == .finished && $0.progress == 1 })
        let disabled = try decode(PrintersAnswer.self, "synthetic/printers/klipper-disabled.json")
        XCTAssertEqual(PrinterOptions(.object([:])).body(disabled, kind: .klipper), .message(PrinterKind.klipper.turnOn))
        let printing = try decode(PrintersAnswer.self, "synthetic/printers/klipper-printing.json")
        XCTAssertEqual(PrinterOptions(.object(["printer": .string("nope")])).body(printing, kind: .klipper),
                       .message("No printer with this name."))
        guard case .printers(let one) = PrinterOptions(.object(["printer": .string("snapmaker u1")])).body(printing, kind: .klipper)
        else { return XCTFail("matched ignoring case") }
        XCTAssertEqual(one.count, 1)
    }
}

final class CameraAndPhotosTests: XCTestCase {
    func testCamerasFromConfigAndAnswers() throws {
        let config = try JSONDecoder().decode(JSONValue.self, from: Fixture.data("synthetic/camera/config-cameras.json"))
        let options = CameraOptions(.object(["camera": .string("d04e7b6a1f28"), "fit": .string("contain")]))
        XCTAssertEqual(options.source(config: config)?.screen, true)
        XCTAssertFalse(options.fill)
        XCTAssertEqual(CameraOptions.path(widget: widget, fresh: true, screen: true), "/api/camera?widget=home%2Fw7&fresh=1&screen=1")
        XCTAssertEqual(CameraAnswer(status: 204, body: Data()), .same)
        XCTAssertEqual(CameraAnswer(status: 200, body: Data([0xFF, 0xD8])), .frame(Data([0xFF, 0xD8])))
        let wifi = CameraAnswer(status: 403, body: try Fixture.data("synthetic/camera/camera-screen-wifi-403.json"))
        XCTAssertEqual(wifi, .state("screen-wifi"))
        XCTAssertEqual(wifi.delay(fps: 5), 5)
        XCTAssertEqual(CameraAnswer(status: 403, body: Data()).message, "Not allowed on the computer.")
        let changed = CameraAnswer(status: 409, body: try Fixture.data("synthetic/camera/camera-screen-changed-409.json"))
        XCTAssertTrue(changed.needsConfig)
        XCTAssertEqual(CameraAnswer.frame(Data()).delay(fps: 2), 0.5)
        XCTAssertEqual(CameraAnswer(status: 404, body: try Fixture.data("synthetic/camera/camera-pick-404.json")).message,
                       "Choose a camera in this widget’s settings on the computer.")
    }

    func testPhotoListOrderAndOptions() throws {
        let list = try decode(PhotoFrameList.self, "synthetic/photos/photos-list.json")
        XCTAssertNil(list.message)
        XCTAssertEqual(try decode(PhotoFrameList.self, "synthetic/photos/photos-scanning.json").message, "Looking for photos…")
        XCTAssertEqual(try decode(PhotoFrameList.self, "synthetic/photos/photos-not-set-up.json").message,
                       "Choose a photo folder in the computer’s settings (General).")
        XCTAssertNotNil(try decode(PhotoFrameList.self, "synthetic/photos/photos-empty-folder.json").message)
        var rng = SystemRandomNumberGenerator()
        var inOrder = PhotoFrameOrder(shuffle: false)
        inOrder.update(list.ids, using: &rng)
        let first = (0..<list.ids.count + 1).compactMap { _ in inOrder.next(using: &rng) }
        XCTAssertEqual(Array(first.prefix(list.ids.count)), list.ids)
        XCTAssertEqual(first.last, list.ids.first, "wraps")
        var shuffled = PhotoFrameOrder(shuffle: true)
        shuffled.update(list.ids, using: &rng)
        let pass = (0..<list.ids.count).compactMap { _ in shuffled.next(using: &rng) }
        XCTAssertEqual(Set(pass), Set(list.ids), "every picture once per pass")
        let o = PhotoFrameOptions(.object(["interval": .number(2), "filename": .bool(true)]))
        XCTAssertEqual(o.interval, 5)
        XCTAssertTrue(o.shuffle)
        XCTAssertEqual(PhotoFrameList.namePath("0c5e2f91a7b3d468", widget: widget), "/api/photos/0c5e2f91a7b3d468/name?widget=home%2Fw7")
    }
}

final class CalendarTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    func testAllDayEventsKeepTheirDateAndNextUpSkipsThem() throws {
        let answer = try decode(CalendarAnswer.self, "synthetic/calendar/calendar.json")
        let allDay = try XCTUnwrap(answer.events.first { $0.allDay })
        let parts = Calendar.current.dateComponents([.hour, .minute], from: allDay.start)
        XCTAssertEqual(parts.hour, 0, "local midnight")
        XCTAssertEqual(parts.minute, 0)
        // 2026-12-08 08:05 UTC, before the 09:00 stand-up.
        let now = Date(timeIntervalSince1970: 1_796_720_400 - 55 * 60)
        let next = try XCTUnwrap(NextUp.pick(answer, filter: CalendarFilter(.object([:])), now: now, calendar: utc))
        XCTAssertFalse(next.event.allDay)
        XCTAssertEqual(next.event.title, "Daily stand-up")
        XCTAssertEqual(next.when, "in 55 min")
        XCTAssertNil(next.progress)
        let during = try XCTUnwrap(NextUp.pick(answer, filter: CalendarFilter(.object([:])),
                                               now: Date(timeIntervalSince1970: 1_796_720_400 + 300), calendar: utc))
        XCTAssertTrue(during.isNow)
        XCTAssertEqual(during.when, "now · 10 min left")
        XCTAssertEqual(during.progress ?? 0, 1.0 / 3, accuracy: 0.01)
        let personal = NextUp.pick(answer, filter: CalendarFilter(.object(["calendars": .string("personal")])), now: now, calendar: utc)
        XCTAssertEqual(personal?.event.calendar, "Personal")
    }

    func testAgendaGroupsByDayAndEmptyRules() throws {
        let answer = try decode(CalendarAnswer.self, "synthetic/calendar/calendar.json")
        let now = Date(timeIntervalSince1970: 1_796_720_400 + 300)
        let agenda = Agenda(answer, options: .object(["days": .number(3)]), now: now, calendar: utc)
        XCTAssertEqual(agenda.days.first?.title, "Today")
        XCTAssertTrue(agenda.days[0].rows.contains { $0.isNow && $0.trailing?.hasPrefix("until") == true })
        XCTAssertFalse(agenda.days.flatMap(\.rows).contains { $0.event.title == "Sprint retro" }, "already ended")
        XCTAssertLessThanOrEqual(agenda.days.count, 3)
        let empty = try decode(CalendarAnswer.self, "synthetic/calendar/calendar-empty.json")
        XCTAssertEqual(CalendarText.empty(empty, none: "No upcoming events."), "No upcoming events.")
        let notLoaded = try decode(CalendarAnswer.self, "synthetic/calendar/calendar-not-loaded.json")
        XCTAssertEqual(CalendarText.empty(notLoaded, none: "x"), "Add a calendar in the computer’s settings (General).")
        XCTAssertEqual(CalendarText.empty(nil, none: "x"), "Loading…")
        XCTAssertFalse(try decode(CalendarAnswer.self, "synthetic/calendar/calendar-feed-error.json").errors.isEmpty)
        XCTAssertEqual(CalendarText.minutes(90 * 60), "1 h 30 min")
    }
}

final class SteamTests: XCTestCase {
    func testFriendsOrderAndLines() throws {
        let answer = try decode(SteamAnswer.self, "synthetic/steam/steam.json")
        guard case let .friends(online) = SteamRules.friends(answer, offline: false) else { return XCTFail("friends") }
        XCTAssertTrue(online.allSatisfy(\.isOnline))
        XCTAssertNotNil(online.first?.game, "playing first")
        XCTAssertEqual(online.first.map { $0.line(now: Date()) }, "Playing \(online.first!.game!)")
        guard case let .friends(all) = SteamRules.friends(answer, offline: true) else { return XCTFail("friends") }
        XCTAssertGreaterThan(all.count, online.count)
        XCTAssertEqual(SteamFriend(id: "1", name: "A", state: nil, lastLogoff: 1000).line(now: Date(timeIntervalSince1970: 1000 + 7200)),
                       "Last seen 2 h ago")
        XCTAssertEqual(SteamRules.friends(try decode(SteamAnswer.self, "synthetic/steam/steam-off.json"), offline: false),
                       .message(SteamRules.turnOn))
        let stale = try decode(SteamAnswer.self, "synthetic/steam/steam-stale-error.json")
        XCTAssertNotNil(SteamRules.stale(stale))
        XCTAssertFalse(answer.snapshot.activity.isEmpty)
        XCTAssertEqual(SteamAnswer.avatarPath("76561198000000001"), "/api/steam/avatar?id=76561198000000001")
    }

    func testLibraryTilesFavouritesAndLaunchRules() throws {
        let answer = try decode(SteamLibraryAnswer.self, "synthetic/steam/steam-library.json")
        let fav = try XCTUnwrap(answer.games.last?.id)
        let options = SteamLibraryOptions(.object(["favorites": .array([.string(fav)]), "limit": .number(4)]))
        let tiles = options.tiles(answer)
        XCTAssertEqual(tiles.count, 4)
        XCTAssertEqual(tiles.first?.id, fav, "favourites first")
        XCTAssertTrue(tiles.contains { $0.running && $0.status == "Playing now" })
        XCTAssertEqual(options.refusal(tiles[0]),
                       "Turn on “Let the phone start games” in this widget’s settings on the computer.")
        let launch = SteamLibraryOptions(.object(["allowLaunch": .bool(true)]))
        let other = try XCTUnwrap(launch.tiles(answer).first { $0.other })
        XCTAssertNotNil(launch.refusal(other), "found games need their own switch")
        XCTAssertEqual(SteamLibraryAnswer.launchPath("1940340", widget: widget), "/api/steam/launch?id=1940340&widget=home%2Fw7")
        XCTAssertEqual(SteamLibraryAnswer.coverPath("x:0123456789abcdef"), "/api/steam/cover?id=x%3A0123456789abcdef")
        let notFound = try decode(SteamLibraryAnswer.self, "synthetic/steam/steam-library-not-found.json")
        XCTAssertEqual(options.message(notFound, tiles: options.tiles(notFound)), "Steam was not found on this computer.")
        let off = try decode(SteamLibraryAnswer.self, "synthetic/steam/steam-library-off.json")
        XCTAssertEqual(options.message(off, tiles: []), "Put this widget on an enabled page to read the library.")
    }

    /// F-2: your own games (`games`, shortcuts ticked in "Other games") as tiles next to Steam's (steam-library.js
    /// `ownGames`, `otherGames`, `foundTwins`, `pickGames`).
    func testOwnGameTiles() throws {
        let answer = try decode(SteamLibraryAnswer.self, "synthetic/steam/steam-library.json")
        let shortcuts = [
            PanelShortcut(id: "lamp", label: "Lamp"),
            PanelShortcut(id: "sc-rally", label: " Desert Rally ", iconRev: 3, iconUpload: true),
            PanelShortcut(id: "mod", label: "  "),
        ]
        // "gone" was removed from the computer's shortcuts; own games follow the shortcut list's order
        let options = SteamLibraryOptions(.object([
            "games": .array([.string("mod"), .string("sc-rally"), .string("gone")]),
            "favorites": .array([.string("x:8b20e6a4c1d93f07")]), "limit": .number(60), "allowLaunch": .bool(true),
        ]))
        let own = options.ownGames(shortcuts)
        XCTAssertEqual(own.map(\.id), ["sc:sc-rally", "sc:mod"])
        XCTAssertEqual(own.map(\.name), ["Desert Rally", "mod"])
        XCTAssertEqual(own.map(\.cover), [true, false], "an uploaded picture is the cover")
        XCTAssertEqual(own[0].coverPath, "/api/shortcuts/icon?id=sc-rally&upload=true&v=3", "a new upload is a new address")
        XCTAssertEqual(own[0].launchPath(widget: widget), "/api/run/sc-rally", "run like its key, never /api/steam/launch")
        XCTAssertEqual(SteamLibraryOptions.Tile(id: "1940340", name: "Harbor Lights", other: false, cover: true, favorite: false,
                                                running: false, state: "ready").launchPath(widget: widget),
                       "/api/steam/launch?id=1940340&widget=home%2Fw7")

        let tiles = options.tiles(answer, shortcuts: shortcuts)
        // the favourite found game Desert Rally is one of your own games (its shortcut starts it): shown first as
        // that game, and only there; then the other own game, then Steam's, then the other found games
        XCTAssertEqual(tiles.map(\.id), ["sc:sc-rally", "sc:mod", "1940340", "2215430", "1145360", "2379780", "413150",
                                         "x:3f9a1c0d72be4e15", "x:c47d2e91a0b5f368"])
        XCTAssertTrue(tiles[0].favorite)
        XCTAssertEqual(options.count(answer, shortcuts: shortcuts), 9)
        XCTAssertNil(options.refusal(tiles[1]), "own games need only “Let the phone start games”")
        XCTAssertNotNil(SteamLibraryOptions(.object(["games": .array([.string("mod")])])).refusal(tiles[1]))

        // a shortcut with a found game's name stands for it too
        let byName = SteamLibraryOptions(.object(["games": .array([.string("siege")])]))
        let named = byName.tiles(answer, shortcuts: [PanelShortcut(id: "siege", label: "castle siege")])
        XCTAssertEqual(named.first?.id, "sc:siege")
        XCTAssertFalse(named.contains { $0.id == "x:3f9a1c0d72be4e15" })

        // own games count as chosen: shown with "only favorites", and also while the library is unread, off or
        // without Steam
        let only = SteamLibraryOptions(.object(["games": .array([.string("mod")]), "onlyFavorites": .bool(true)]))
        XCTAssertEqual(only.tiles(answer, shortcuts: shortcuts).map(\.id), ["sc:mod"])
        XCTAssertEqual(only.tiles(nil, shortcuts: shortcuts).map(\.id), ["sc:mod"])
        XCTAssertEqual(only.tiles(.unread, shortcuts: shortcuts).map(\.id), ["sc:mod"])
        let off = try decode(SteamLibraryAnswer.self, "synthetic/steam/steam-library-off.json")
        XCTAssertNil(only.message(off, tiles: only.tiles(off, shortcuts: shortcuts), shortcuts: shortcuts))
        XCTAssertEqual(SteamLibraryOptions(.object([:])).message(nil, tiles: []), "Loading…")
    }

    @MainActor
    func testLaunchRefusalCodes() async throws {
        let host = FakeServiceHost()
        host.answer = { _ in (400, try Fixture.data("synthetic/steam/steam-launch-refused-400.json")) }
        let error = await refusal(host, SteamLibraryAnswer.launchPath("1940340", widget: widget))
        XCTAssertEqual(error, .coded(code: "off", error: "Turn on \"Let the phone start games\" in this Steam library widget's settings"))
        XCTAssertEqual(SteamLibraryOptions.describe(.coded(code: "notinstalled", error: nil), game: "Game"), "Game is no longer installed.")
        XCTAssertEqual(SteamLibraryOptions.describe(.coded(code: "unsafe", error: "x"), game: "Game"), "Could not start Game.")
        XCTAssertEqual(host.posts.count, 1)
    }
}

/// The answers a stock 0.10.19 agent gave with every integration off (Fixtures/stock-0.10.19/agent-fed/).
final class StockAgentFedAnswersTests: XCTestCase {
    private let dir = "stock-0.10.19/agent-fed/"

    func testOffAnswersDecodeToTheirMessages() throws {
        XCTAssertEqual(DockerOptions(.object([:])).body(try decode(DockerAnswer.self, dir + "docker-none.json")), .message("No containers."))
        XCTAssertFalse(try decode(HAStates.self, dir + "ha-states-not-configured.json").configured)
        XCTAssertEqual(try decode(MQTTStatus.self, dir + "mqtt-status-off.json").tone, .off)
        XCTAssertEqual(SlackRules.body(try decode(SlackAnswer.self, dir + "slack-off.json")),
                       .message("Connect Slack in the computer’s settings (General › Slack)."))
        XCTAssertEqual(try decode(ClipboardAnswer.self, dir + "clipboard-linux.json").body,
                       .message("Clipboard history works on Windows computers."))
        XCTAssertTrue(try decode(GitHubStarsAnswer.self, dir + "github-stars-no-widget.json").repos.isEmpty)
        XCTAssertFalse(try decode(WebsitesAnswer.self, dir + "websites-off.json").enabled)
        for kind in PrinterKind.allCases {
            let answer = try decode(PrintersAnswer.self, dir + "\(kind.rawValue)-off.json")
            XCTAssertEqual(PrinterOptions(.object([:])).body(answer, kind: kind), .message(kind.turnOn))
        }
        XCTAssertEqual(CameraAnswer(status: 404, body: try Fixture.data(dir + "camera-unknown-404.json")), .state("unknown"))
        XCTAssertNotNil(try decode(PhotoFrameList.self, dir + "photos-not-set-up.json").message)
        let calendar = try decode(CalendarAnswer.self, dir + "calendar-no-calendars.json")
        XCTAssertEqual(CalendarText.empty(calendar, none: "No upcoming events."), "No upcoming events.",
                       "an agent with no calendars has read them: nothing upcoming")
        XCTAssertEqual(SteamRules.friends(try decode(SteamAnswer.self, dir + "steam-off.json"), offline: false), .message(SteamRules.turnOn))
        let library = try decode(SteamLibraryAnswer.self, dir + "steam-library-no-widget.json")
        XCTAssertEqual(SteamLibraryOptions(.object([:])).message(library, tiles: []),
                       "Put this widget on an enabled page to read the library.")
        let push = try decode(PushValues.self, dir + "push-after-webhook.json")
        let build = PushView(item: try XCTUnwrap(push.items["build"]))
        XCTAssertEqual(PushFormat.value(build.value), "passed")
        XCTAssertEqual(build.sub, "main")
        XCTAssertEqual(build.shownLevel, .ok)
    }

    @MainActor
    func testStockRefusals() async throws {
        let host = FakeServiceHost()
        let cases: [(Int, String, ServiceError)] = [
            (400, "docker-stop-control-off-400.json", .refused("starting and stopping containers is turned off in the widget's settings")),
            (400, "ha-toggle-not-allowed-400.json", .refused("switching this entity is not allowed in the widget's settings")),
            (403, "mqtt-action-not-allowed-403.json", .notAllowed),
            (403, "clipboard-use-403.json", .notAllowed),
            (403, "clipboard-clear-403.json", .notAllowed),
            (400, "steam-launch-off-400.json",
             .coded(code: "off", error: "Turn on \"Let the phone start games\" in this Steam library widget's settings")),
        ]
        for (status, file, expected) in cases {
            host.answer = { _ in (status, try Fixture.data(self.dir + file)) }
            let error = await refusal(host, "/api/x")
            XCTAssertEqual(error, expected, file)
        }
        let refresh = try decode(SlackRefresh.self, dir + "slack-refresh-off.json")
        XCTAssertFalse(refresh.accepted)
        XCTAssertEqual(refresh.retryIn, 0)
    }
}
