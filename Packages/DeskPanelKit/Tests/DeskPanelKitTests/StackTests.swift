import XCTest
@testable import DeskPanelKit

/// Smart Stack cards and rotation, page buttons, and the rules widget's list.
final class StackTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func json(_ text: String) throws -> JSONValue {
        try AgentStateDecoder.decode(JSONValue.self, from: Data(text.utf8))
    }

    // MARK: - Cards

    func testCardsFromTheEditorsList() throws {
        let stack = SmartStack(options: try json("""
        {"interval":20,"widgets":[
          {"id":"c1","type":"clock","options":{"seconds":true}},
          {"type":"weather"},
          {"id":"off","type":"media","enabled":false},
          {"id":"nested","type":"stack"},
          {"type":"command"},
          "stat",
          "{\\"id\\":\\"g\\",\\"type\\":\\"gauge\\"}",
          {"id":"x"},
          null
        ]}
        """))
        XCTAssertEqual(stack.cards.map(\.id), ["c1", "card-1", "card-5", "g"])
        XCTAssertEqual(stack.cards.map(\.type), ["clock", "weather", "stat", "gauge"])
        XCTAssertEqual(stack.cards[0].options["seconds"], .bool(true))
        XCTAssertEqual(stack.interval, 20)
        XCTAssertTrue(stack.showsDots)
        XCTAssertEqual(stack.identity, SmartStack.Identity(cards: [["c1", "clock"], ["card-1", "weather"], ["card-5", "stat"], ["g", "gauge"]], interval: 20))
        XCTAssertNotEqual(SmartStack(options: try json(#"{"widgets":[{"id":"a","type":"clock"},{"id":"b","type":"media"}]}"#)).identity,
                          SmartStack(options: try json(#"{"widgets":[{"id":"a=clock,b","type":"media"}]}"#)).identity)
        XCTAssertNotEqual(SmartStack(options: try json(#"{"widgets":["clock"]}"#)).identity,
                          SmartStack(options: try json(#"{"widgets":["clock","media"]}"#)).identity)
    }

    func testCardsFromTextAndDefaults() throws {
        XCTAssertEqual(SmartStack(options: try json(#"{"widgets":"clock, weather\nmedia"}"#)).cards.map(\.type), ["clock", "weather", "media"])
        XCTAssertEqual(SmartStack(options: try json(#"{"widgets":"[\"clock\",\"stat\"]"}"#)).cards.map(\.type), ["clock", "stat"])
        XCTAssertEqual(SmartStack(options: .null).cards.map(\.type), SmartStack.defaultTypes, "no list: the default three")
        XCTAssertEqual(SmartStack(options: try json(#"{"widgets":""}"#)).cards.map(\.type), SmartStack.defaultTypes)
        XCTAssertTrue(SmartStack(options: try json(#"{"widgets":[]}"#)).cards.isEmpty, "an emptied list stays empty")
        let many = SmartStack(options: .object(["widgets": .array(Array(repeating: .string("clock"), count: 20))]))
        XCTAssertEqual(many.cards.count, SmartStack.maxCards)
        XCTAssertFalse(SmartStack(options: try json(#"{"showDots":false}"#)).showsDots)
    }

    func testIntervalRules() throws {
        func interval(_ value: String) throws -> TimeInterval { SmartStack(options: try json(#"{"interval":\#(value)}"#)).interval }
        XCTAssertEqual(SmartStack(options: .null).interval, 10)
        XCTAssertEqual(try interval("0"), 0, "manual only")
        XCTAssertEqual(try interval("-4"), 0)
        XCTAssertEqual(try interval("1"), 3)
        XCTAssertEqual(try interval("5000"), 600)
        XCTAssertEqual(try interval(#""15""#), 15)
        XCTAssertEqual(try interval(#""""#), 10)
        XCTAssertEqual(try interval(#""soon""#), 10)
        XCTAssertEqual(try interval("null"), 10)
    }

    func testProofLayoutStacks() throws {
        let config = try AgentStateDecoder.decode(AgentConfig.self, from: Fixture.data("synthetic/config/smart-stack-events.json"))
        let layout = PanelLayout(config)
        let home = try XCTUnwrap(layout.pages.first { $0.id == "home" })
        let stack = SmartStack(options: try XCTUnwrap(home.widgets.first { $0.type == "stack" }).options)
        XCTAssertEqual(stack.cards.map(\.id), ["time", "sky", "tunes"])
        XCTAssertEqual(stack.interval, 6)
        let music = try XCTUnwrap(layout.pages.first { $0.id == "music" })
        let manual = SmartStack(options: try XCTUnwrap(music.widgets.first { $0.type == "stack" }).options)
        XCTAssertEqual(manual.cards.map(\.type), ["lyrics", "volume"])
        XCTAssertEqual(manual.interval, 0)
        let focus = try XCTUnwrap(layout.pages.first { $0.id == "focus" })
        XCTAssertEqual(PageButtons.pages(layout, options: try XCTUnwrap(focus.widgets.last).options), [0, 1, 4])
        XCTAssertEqual(RuleList(config: config.config, state: AgentState(rules: ["meeting"])).rows.map(\.id),
                       ["meeting", "focus", "alert", "night"])
    }

    func testCardKeysAreThePanelsReference() {
        let key = WidgetKey(hostID: HostID("h"), pageID: "home", widgetID: "st").card("c1")
        XCTAssertEqual(key.agentReference, "home/st:c1")
    }

    // MARK: - Rotation

    func testRotationTurnsOnItsIntervalAndWraps() {
        var r = StackRotation(count: 3, interval: 10, now: t0)
        XCTAssertFalse(r.tick(at: t0.addingTimeInterval(9)))
        XCTAssertTrue(r.tick(at: t0.addingTimeInterval(10)))
        XCTAssertEqual(r.index, 1)
        XCTAssertTrue(r.tick(at: t0.addingTimeInterval(20)))
        XCTAssertTrue(r.tick(at: t0.addingTimeInterval(30)))
        XCTAssertEqual(r.index, 0)
    }

    func testOffScreenPausedOrBusyWaitsAFullInterval() {
        var r = StackRotation(count: 2, interval: 10, now: t0)
        XCTAssertFalse(r.tick(at: t0.addingTimeInterval(15), visible: false))
        XCTAssertFalse(r.tick(at: t0.addingTimeInterval(24)), "counted again from when it showed")
        XCTAssertTrue(r.tick(at: t0.addingTimeInterval(25)))
        r.togglePause(at: t0.addingTimeInterval(25))
        XCTAssertTrue(r.isPaused)
        XCTAssertFalse(r.tick(at: t0.addingTimeInterval(100)))
        r.togglePause(at: t0.addingTimeInterval(100))
        XCTAssertFalse(r.tick(at: t0.addingTimeInterval(109)))
        XCTAssertFalse(r.tick(at: t0.addingTimeInterval(111), busy: true), "a card in use is not turned away")
        XCTAssertTrue(r.tick(at: t0.addingTimeInterval(112)))
    }

    func testSwipeDotsAndManualStacks() {
        var r = StackRotation(count: 3, interval: 0, now: t0)
        XCTAssertFalse(r.tick(at: t0.addingTimeInterval(1000)), "interval 0: only by hand")
        r.swipe(next: false, at: t0)
        XCTAssertEqual(r.index, 2, "down from the first shows the last")
        r.swipe(next: true, at: t0)
        XCTAssertEqual(r.index, 0)
        r.show(1, at: t0)
        XCTAssertEqual(r.index, 1)
        r.show(7, at: t0)
        XCTAssertEqual(r.index, 1)
        var single = StackRotation(count: 1, interval: 10, now: t0)
        single.togglePause(at: t0)
        XCTAssertFalse(single.isPaused, "nothing to pause with one card")

        XCTAssertEqual(StackRotation.swipeDirection(dx: 5, dy: -40, duration: 0.3), true, "up: next")
        XCTAssertEqual(StackRotation.swipeDirection(dx: 5, dy: 40, duration: 0.3), false, "down: previous")
        XCTAssertNil(StackRotation.swipeDirection(dx: 60, dy: 40, duration: 0.3), "mostly sideways turns the page")
        XCTAssertNil(StackRotation.swipeDirection(dx: 0, dy: 25, duration: 0.3))
        XCTAssertNil(StackRotation.swipeDirection(dx: 0, dy: 90, duration: 0.7), "too slow")
    }

    // MARK: - Page buttons

    func testPageButtonsListAndColumns() throws {
        let layout = PanelLayout(pages: ["home", "ai", "music"].map { PanelPage(id: $0, title: $0, widgets: []) })
        XCTAssertEqual(PageButtons.pages(layout, options: .null), [0, 1, 2])
        XCTAssertEqual(PageButtons.pages(layout, options: try json(#"{"ids":["music","home"]}"#)), [0, 2], "panel order")
        XCTAssertEqual(PageButtons.pages(layout, options: try json(#"{"ids":["gone"]}"#)), [0, 1, 2], "all when the ticked pages are gone")
        XCTAssertEqual(PageButtons.columns(count: 4, width: 400, height: 50), 4, "a wide strip: one row")
        XCTAssertEqual(PageButtons.columns(count: 4, width: 100, height: 200), 1, "a tall column")
        XCTAssertEqual(PageButtons.columns(count: 4, width: 200, height: 100), 2)
        XCTAssertEqual(PageButtons.columns(count: 0, width: 200, height: 100), 1)
    }

    // MARK: - Rules

    func testRuleListActiveFirstAndPause() throws {
        let config = try json("""
        {"rules":[
          {"id":"focus","name":"Focus mode","enabled":true,"when":"push","then":"goto"},
          {"id":"off","name":"Off","enabled":false,"when":"idle","then":"night"},
          {"id":"alert","name":"","enabled":true,"when":"ci-failed","then":"notify"},
          {"name":"no id"}
        ]}
        """)
        let active = try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/events/state-rule-active.json"))
        var state = active
        state.rules = ["alert"]
        let list = RuleList(config: config, state: state, now: t0)
        XCTAssertEqual(list.rows.map(\.id), ["alert", "focus"])
        XCTAssertEqual(list.rows.map(\.active), [true, false])
        XCTAssertEqual(list.rows[0].rule.title, "ci-failed", "a rule without a name shows its trigger")
        XCTAssertFalse(list.isPaused)

        let paused = try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/events/state-rules-paused-rule-listed.json"))
        let until = Date(timeIntervalSince1970: TimeInterval(paused.rulesPaused!) / 1000)
        let pausedList = RuleList(config: config, state: paused, now: until.addingTimeInterval(-60))
        XCTAssertEqual(pausedList.pausedUntil, until)
        XCTAssertEqual(pausedList.rows.map(\.id), ["alert", "focus"], "still listed first")
        XCTAssertEqual(pausedList.rows.map(\.active), [false, false], "nothing is active while paused")
        XCTAssertFalse(RuleList(config: config, state: paused, now: until.addingTimeInterval(1)).isPaused, "the pause ran out")
        XCTAssertTrue(RuleList(config: nil, state: nil).rows.isEmpty)
    }
}
