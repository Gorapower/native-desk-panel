import XCTest
@testable import DeskPanelKit

/// The `goto` queue's timing rules (touch grace, dwell, countdown, Stay and Go), holds and `back`, the idle return,
/// rotation and the page pause.
final class PageSwitcherTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let layout = PanelLayout(pages: ["home", "ai", "music", "system", "world"].map { PanelPage(id: $0, title: $0.capitalized, widgets: []) })

    /// A panel that shows `current`, untouched for a long time.
    struct Panel {
        var switcher: PageSwitcher
        var context: PageSwitcher.Context
        var now: Date

        mutating func pump() -> PageSwitcher.Step {
            let step = switcher.pump(context, at: now)
            if let move = step.move {
                context.currentID = move.pageID
                switcher.pageShown(move.pageID, at: now)
            }
            return step
        }

        mutating func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }

        /// Pumps every quarter second for `seconds`; returns the first move.
        mutating func run(_ seconds: TimeInterval) -> PageSwitcher.Move? {
            var first: PageSwitcher.Move?
            for _ in 0..<Int(seconds * 4) {
                advance(0.25)
                if let move = pump().move, first == nil { first = move }
            }
            return first
        }
    }

    func panel(current: String = "home", settings: SwitchSettings = SwitchSettings()) -> Panel {
        let start = t0.addingTimeInterval(-3600)
        var context = PageSwitcher.Context(layout: layout, currentIndex: 0, settings: settings)
        context.currentID = current
        return Panel(switcher: PageSwitcher(now: start), context: context, now: t0)
    }

    func request(_ page: String, rule: String? = nil, priority: Int = 5, countdown: Double? = nil, hold: Bool = false,
                 now: Bool = false, into p: inout Panel) {
        p.switcher.request(PageRequest(page: page, rule: rule, name: rule, priority: priority, countdown: countdown, hold: hold, now: now),
                           layout: layout, context: p.context, at: p.now)
    }

    // MARK: - Countdown, Stay and Go

    func testCountsDownThenSwitches() {
        var p = panel()
        request("music", into: &p)
        let first = p.pump()
        XCTAssertTrue(first.buzz, "a short buzz when the countdown starts")
        guard case let .countdown(req, until, total, more)? = first.notice else { return XCTFail("\(first)") }
        XCTAssertEqual(req.pageID, "music")
        XCTAssertEqual(total, 3, "display.switchCountdownSec")
        XCTAssertEqual(until, p.now.addingTimeInterval(3))
        XCTAssertEqual(more, 0)
        p.advance(2.9)
        XCTAssertNil(p.pump().move)
        p.advance(0.1)
        XCTAssertEqual(p.pump().move, PageSwitcher.Move(pageID: "music", kind: .goto))
        XCTAssertEqual(p.context.currentID, "music")
        XCTAssertNil(p.pump().notice)
    }

    func testOwnCountdownAndZero() {
        var p = panel()
        request("music", countdown: 4, into: &p)
        guard case let .countdown(_, _, total, _)? = p.pump().notice else { return XCTFail() }
        XCTAssertEqual(total, 4)
        var q = panel()
        request("music", countdown: 0, into: &q)
        XCTAssertEqual(q.pump().move?.pageID, "music", "countdown 0 switches at once")
        var night = panel()
        night.context.night = true
        request("music", into: &night)
        XCTAssertEqual(night.pump().move?.pageID, "music", "at night there is nobody to warn")
    }

    func testStayDropsAndGoNowSwitches() {
        var p = panel()
        request("music", into: &p)
        guard case let .countdown(req, _, _, _)? = p.pump().notice else { return XCTFail() }
        p.switcher.dismiss(req.id)
        XCTAssertNil(p.run(5))
        XCTAssertEqual(p.context.currentID, "home")

        request("ai", into: &p)
        p.advance(20) // past the dwell of nothing (no automatic switch happened)
        guard case let .countdown(go, _, _, _)? = p.pump().notice else { return XCTFail() }
        let step = p.switcher.perform(go.id, p.context, at: p.now)
        XCTAssertEqual(step.move?.pageID, "ai")
    }

    func testUnknownPageIsIgnored() {
        var p = panel()
        request("nowhere", into: &p)
        XCTAssertTrue(p.switcher.queue.isEmpty)
        request("3", into: &p)
        XCTAssertEqual(p.switcher.queue.first?.pageID, "music", "a 1-based number")
        request("World", into: &p)
        XCTAssertEqual(p.switcher.queue.last?.pageID, "world", "a title, any case")
    }

    // MARK: - Waiting: touch grace, dwell, sheets, pause

    func testTouchGraceWaitsUntilTheUserIsDone() {
        var p = panel()
        p.switcher.touched(at: p.now)
        request("music", into: &p)
        guard case let .waiting(_, reason, _)? = p.pump().notice else { return XCTFail() }
        XCTAssertEqual(reason, .busy)
        p.advance(19.75)
        XCTAssertNil(p.pump().move)
        XCTAssertEqual(p.run(4)?.pageID, "music", "20 s after the touch it counts down 3 s and goes")
    }

    func testMinimumDwellBetweenAutomaticSwitches() {
        var p = panel()
        request("music", countdown: 0, into: &p)
        XCTAssertEqual(p.pump().move?.pageID, "music")
        p.advance(5)
        request("ai", countdown: 0, into: &p)
        guard case let .waiting(_, reason, _)? = p.pump().notice else { return XCTFail() }
        XCTAssertEqual(reason, .dwell(seconds: 10))
        p.advance(9.5)
        guard case .waiting(_, .dwell(seconds: 1), _)? = p.pump().notice else { return XCTFail() }
        p.advance(0.5)
        XCTAssertEqual(p.pump().move?.pageID, "ai")
    }

    func testMacroStepSkipsGraceAndDwellButNotAnOpenSheet() {
        var p = panel()
        p.switcher.touched(at: p.now)
        request("ai", now: true, into: &p)
        request("music", priority: 9, into: &p)
        p.context.overlayOpen = true
        guard case .waiting(let first, .busy, let more)? = p.pump().notice else { return XCTFail() }
        XCTAssertEqual(first.pageID, "ai", "a macro's page step goes before higher rules that wait for the user")
        XCTAssertEqual(more, 1)
        p.context.overlayOpen = false
        XCTAssertEqual(p.run(4)?.pageID, "ai")
    }

    func testPermissionPromptHoldsEverything() {
        var p = panel()
        p.context.promptShown = true
        request("ai", countdown: 0, into: &p)
        guard case .waiting(_, .prompt, _)? = p.pump().notice else { return XCTFail() }
    }

    func testPriorityThenAgeDecideTheOrder() {
        var p = panel()
        request("music", rule: "low", priority: 3, countdown: 0, into: &p)
        p.advance(0.1)
        request("ai", rule: "high", priority: 8, countdown: 0, into: &p)
        p.advance(0.1)
        request("system", rule: "high2", priority: 8, countdown: 0, into: &p)
        XCTAssertEqual(p.pump().move?.pageID, "ai")
        p.advance(15)
        XCTAssertEqual(p.pump().move?.pageID, "system", "same priority: the older first")
        p.advance(15)
        XCTAssertEqual(p.pump().move?.pageID, "music")
    }

    func testARulesNewRequestReplacesItsOldOne() {
        var p = panel()
        request("music", rule: "r", countdown: 0, into: &p)
        request("ai", rule: "r", countdown: 0, into: &p)
        XCTAssertEqual(p.switcher.queue.map(\.pageID), ["ai"])
    }

    // MARK: - Holds and back

    func testHeldRuleReturnsOnBack() {
        var p = panel(current: "music")
        request("world", rule: "focus", priority: 7, countdown: 2, hold: true, into: &p)
        XCTAssertEqual(p.run(2.5)?.pageID, "world")
        XCTAssertEqual(p.switcher.hold?.fromID, "music")
        XCTAssertTrue(p.switcher.holdsPage(p.context, at: p.now))
        p.advance(60)
        p.switcher.back(rule: "focus", at: p.now)
        guard case let .countdown(req, _, _, _)? = p.pump().notice else { return XCTFail() }
        XCTAssertEqual(req.kind, .back)
        XCTAssertEqual(p.run(3.25), PageSwitcher.Move(pageID: "music", kind: .back))
        XCTAssertNil(p.switcher.hold)
    }

    func testBackBeforeItsTurnDropsTheRequest() {
        var p = panel()
        p.switcher.touched(at: p.now)
        request("world", rule: "focus", hold: true, into: &p)
        p.switcher.back(rule: "focus", at: p.now)
        XCTAssertTrue(p.switcher.queue.isEmpty)
        XCTAssertNil(p.run(30))
    }

    func testRuleThatComesBackBeforeItsBackJustStays() {
        var p = panel(current: "music")
        request("world", rule: "focus", countdown: 0, hold: true, into: &p)
        _ = p.pump()
        p.advance(30)
        p.switcher.touched(at: p.now) // the user is busy: the back waits
        p.switcher.back(rule: "focus", at: p.now)
        _ = p.pump()
        XCTAssertEqual(p.switcher.queue.map(\.kind), [.back])
        request("world", rule: "focus", countdown: 0, hold: true, into: &p)
        XCTAssertTrue(p.switcher.queue.isEmpty)
        XCTAssertEqual(p.switcher.hold?.at, p.now, "the hold starts again")
        XCTAssertEqual(p.switcher.hold?.fromID, "music")
    }

    func testUserMovedOnSoBackDoesNothing() {
        var p = panel(current: "music")
        request("world", rule: "focus", countdown: 0, hold: true, into: &p)
        _ = p.pump()
        p.context.currentID = "ai" // a swipe
        p.switcher.pageShown("ai", at: p.now)
        p.advance(30)
        p.switcher.back(rule: "focus", at: p.now)
        XCTAssertNil(p.run(5))
        XCTAssertEqual(p.context.currentID, "ai")
        XCTAssertNil(p.switcher.hold, "its hold ended without a move")
    }

    func testStayAfterBackEndsTheHold() {
        var p = panel(current: "music")
        request("world", rule: "focus", countdown: 0, hold: true, into: &p)
        _ = p.pump()
        p.advance(30)
        p.switcher.back(rule: "focus", at: p.now)
        guard case let .countdown(req, _, _, _)? = p.pump().notice else { return XCTFail() }
        p.switcher.dismiss(req.id)
        XCTAssertNil(p.switcher.hold)
        XCTAssertEqual(p.context.currentID, "world")
    }

    func testLowerRuleWaitsBehindAHeldPageHigherOneTakesOver() {
        var p = panel(current: "home")
        request("world", rule: "focus", priority: 7, countdown: 0, hold: true, into: &p)
        _ = p.pump()
        p.advance(20)
        request("music", rule: "media", priority: 3, countdown: 0, into: &p)
        XCTAssertNil(p.run(30), "a lower rule does not take a held page")
        request("ai", rule: "session", priority: 9, countdown: 0, hold: true, into: &p)
        XCTAssertEqual(p.run(1)?.pageID, "ai")
        XCTAssertEqual(p.switcher.hold?.rule, "session")
        XCTAssertEqual(p.switcher.hold?.fromID, "home", "it inherits where the first rule came from")
        // The first rule ends: nothing to undo on a page it no longer holds.
        p.switcher.back(rule: "focus", at: p.now)
        XCTAssertEqual(p.switcher.queue.filter { $0.kind == .back }.count, 0)
    }

    func testAlreadyOnThePageARuleTakesItOver() {
        var p = panel(current: "world")
        request("world", rule: "focus", hold: true, into: &p)
        XCTAssertNil(p.pump().notice)
        XCTAssertEqual(p.switcher.hold, PageSwitcher.Hold(rule: "focus", name: "focus", pageID: "world", fromID: "world",
                                                         at: p.now, priority: 5))
    }

    func testMissedBackIsCaughtFromTheActiveRuleList() {
        var p = panel(current: "music")
        request("world", rule: "focus", countdown: 0, hold: true, into: &p)
        _ = p.pump()
        p.advance(5)
        p.switcher.activeRules([], at: p.now)
        XCTAssertTrue(p.switcher.queue.isEmpty, "a list younger than 8 s may predate the rule")
        p.advance(4)
        p.switcher.activeRules(["focus"], at: p.now)
        XCTAssertTrue(p.switcher.queue.isEmpty)
        p.switcher.activeRules(nil, at: p.now)
        XCTAssertTrue(p.switcher.queue.isEmpty, "an agent without the list")
        p.switcher.activeRules(["other"], at: p.now)
        XCTAssertEqual(p.switcher.queue.map(\.kind), [.back])
        p.advance(20)
        XCTAssertEqual(p.run(4)?.pageID, "music")
    }

    func testHoldExpiresForIdleReturnAfterHoldMax() {
        var p = panel(current: "music", settings: SwitchSettings(holdMaxMinutes: 30))
        request("world", rule: "focus", countdown: 0, hold: true, into: &p)
        _ = p.pump()
        p.context.idleDue = true
        XCTAssertFalse(p.switcher.idleReturnAllowed(p.context, at: p.now))
        p.advance(30 * 60)
        XCTAssertTrue(p.switcher.idleReturnAllowed(p.context, at: p.now))
    }

    func testRulesPausedDropsWaitingRuleRequests() {
        var p = panel()
        p.switcher.touched(at: p.now)
        request("world", rule: "focus", into: &p)
        request("ai", into: &p)
        p.switcher.dropRuleRequests()
        XCTAssertEqual(p.switcher.queue.map(\.pageID), ["ai"], "a webhook's request stays")
    }

    // MARK: - Idle return

    func testIdleReturnGoesThroughTheQueue() {
        var p = panel(current: "music")
        p.context.idleDue = true
        p.switcher.requestHome(at: p.now)
        p.switcher.requestHome(at: p.now)
        XCTAssertEqual(p.switcher.queue.count, 1)
        let first = p.pump()
        guard case let .countdown(req, _, _, _)? = first.notice else { return XCTFail() }
        XCTAssertEqual(req.kind, .home)
        p.advance(3)
        let step = p.pump()
        XCTAssertEqual(step.move, PageSwitcher.Move(pageID: "home", kind: .home))
        XCTAssertTrue(step.closeOverlays)
        // A touch makes it no longer due: the request goes away.
        var q = panel(current: "music")
        q.context.idleDue = true
        q.switcher.requestHome(at: q.now)
        q.context.idleDue = false
        XCTAssertNil(q.pump().notice)
        XCTAssertTrue(q.switcher.queue.isEmpty)
    }

    // MARK: - Page pause

    func testPagePauseStopsSwitchesUntilThePageChanges() {
        var p = panel(current: "music")
        XCTAssertTrue(p.switcher.setPagePaused(true, context: p.context))
        request("ai", countdown: 0, into: &p)
        guard case .waiting(_, .paused, _)? = p.pump().notice else { return XCTFail() }
        p.context.idleDue = true
        XCTAssertFalse(p.switcher.idleReturnAllowed(p.context, at: p.now))
        p.switcher.pageShown("music", at: p.now)
        XCTAssertTrue(p.switcher.isPagePaused, "staying on the page keeps the pause")
        p.context.currentID = "system"
        p.switcher.pageShown("system", at: p.now)
        XCTAssertFalse(p.switcher.isPagePaused, "leaving the page by hand ends it")
        XCTAssertEqual(p.pump().move?.pageID, "ai")

        var single = panel()
        single.context.pageIDs = ["home"]
        XCTAssertFalse(single.switcher.setPagePaused(true, context: single.context), "needs two pages")
    }

    // MARK: - Rotation

    func testRotationStepsThroughChosenPages() {
        let settings = SwitchSettings(minDwell: 15, rotationEnabled: true, rotationSeconds: 20, rotationPages: ["music", "ai", "gone"])
        var p = panel(current: "home", settings: settings)
        p.switcher.pageShown("home", at: p.now)
        p.advance(19)
        XCTAssertNil(p.switcher.rotate(p.context, at: p.now))
        p.advance(1)
        XCTAssertEqual(p.switcher.rotate(p.context, at: p.now), "music", "from a page not in the list: the first one")
        p.context.currentID = "music"
        p.advance(20)
        XCTAssertEqual(p.switcher.rotate(p.context, at: p.now), "ai", "in the configured order")
        p.context.currentID = "ai"
        p.advance(20)
        XCTAssertEqual(p.switcher.rotate(p.context, at: p.now), "music", "wraps; ids that are gone are skipped")
    }

    func testRotationSkipsRatherThanWaits() {
        let settings = SwitchSettings(rotationEnabled: true, rotationSeconds: 5)
        var p = panel(current: "home", settings: settings)
        XCTAssertEqual(SwitchSettings(rotationSeconds: 1).rotationSeconds, 5)
        p.advance(15)
        p.switcher.touched(at: p.now)
        XCTAssertNil(p.switcher.rotate(p.context, at: p.now), "touch grace")
        p.advance(21)
        p.context.rulesPausedUntil = p.now.addingTimeInterval(60)
        XCTAssertNil(p.switcher.rotate(p.context, at: p.now), "rules paused")
        XCTAssertFalse(p.switcher.rotationArmed(p.context, at: p.now))
        p.context.rulesPausedUntil = nil
        p.context.overlayOpen = true
        XCTAssertNil(p.switcher.rotate(p.context, at: p.now))
        p.context.overlayOpen = false
        _ = p.switcher.setPagePaused(true, context: p.context)
        XCTAssertNil(p.switcher.rotate(p.context, at: p.now))
        _ = p.switcher.setPagePaused(false, context: p.context)
        request("music", into: &p)
        XCTAssertNil(p.switcher.rotate(p.context, at: p.now), "a waiting request")
        p.switcher.dismiss(p.switcher.queue[0].id)
        XCTAssertEqual(p.switcher.rotate(p.context, at: p.now), "ai", "the next page; dwell 15 s paces 5 s rotation")
        XCTAssertTrue(p.switcher.rotationArmed(p.context, at: p.now))
    }

    func testSettingsFromStockConfig() throws {
        let config = try AgentStateDecoder.decode(AgentConfig.self, from: Fixture.data("stock-0.10.19/state/config.json"))
        XCTAssertEqual(SwitchSettings(config: config.config), SwitchSettings())
        let custom = SwitchSettings(config: .object(["display": .object([
            "switchCountdownSec": .number(5), "touchGraceSec": .number(0), "minDwellSec": .string("7"),
            "holdMaxMin": .number(0), "rotationEnabled": .bool(true), "rotationSec": .number(9000),
            "rotationPages": .array([.string("a"), .string("b")]),
        ])]))
        XCTAssertEqual(custom, SwitchSettings(countdown: 5, touchGrace: 0, minDwell: 7, holdMaxMinutes: 0, rotationEnabled: true,
                                              rotationSeconds: 3600, rotationPages: ["a", "b"]))
    }
}
