import XCTest
@testable import DeskPanelKit

/// Events as the stock agent (0.10.19) sends them, read into commands and routed per host
/// (`Fixtures/stock-0.10.19/events/`: two streams of one agent, one per phone, and `?ev=0` answers for each).
@MainActor
final class EventsTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func frames(_ fixture: String) throws -> [SSEFrame] {
        var parser = SSEParser()
        return parser.feed(try Fixture.data(fixture))
    }

    func events(_ fixture: String) throws -> [PanelEvent] {
        try frames(fixture).filter { $0.event == "event" }.map {
            try AgentStateDecoder.decode(PanelEvent.self, from: Data($0.data.utf8))
        }
    }

    func connection(device: String, fingerprint: String = Fixture.stockFingerprint, name: String = "Desk",
                    local: InMemoryHostLocalState = InMemoryHostLocalState(), clock: TestClock = TestClock()) -> HostConnection {
        let factory = FakeTransportFactory { _ in { _ in (503, Data()) } }
        return HostConnection(credentials: credentials(name: name, fingerprint: fingerprint, token: "FIXTURE-TOKEN-events"),
                              makeTransport: factory.factory,
                              identity: ClientIdentity(appVersion: "0.0.0-test", deviceID: device, model: "test"),
                              localState: local, now: clock.closure)
    }

    func replay(_ fixture: String, into connection: HostConnection) throws {
        connection.session.streamOpened()
        for (i, frame) in try frames(fixture).enumerated() {
            _ = connection.session.applyStream(frame, at: t0.addingTimeInterval(Double(i)))
        }
    }

    // MARK: - Reading events

    func testStockEventsReadIntoCommands() throws {
        let commands = try events("stock-0.10.19/events/stream-phoneA1.sse").compactMap { PanelCommand($0, deviceID: "phoneA1") }
        XCTAssertEqual(commands, [
            .notify(PanelNotification(title: "Backup done", text: "412 files", level: "ok")),
            .notify(PanelNotification(title: "Disk almost full", text: "C: 95%", level: "warn", sound: true, vibrate: false,
                                      page: "system", countdown: 5)),
            .goto(PageRequest(page: "music", countdown: 4)),
            .goto(PageRequest(page: "ai")),
            .step(.next),
            .step(.prev),
            .refresh,
            .reload,
            .other(kind: "push"),
            .goto(PageRequest(page: "world", rule: "focus", name: "Focus mode", detail: "True", priority: 7, countdown: 2, hold: true)),
            .other(kind: "push"),
            .notify(PanelNotification(title: "Build broke", text: "CI failed on main", level: "error", wake: true, sound: true)),
            .other(kind: "push"),
            .other(kind: "push"),
            .goto(PageRequest(page: "world", rule: "focus", name: "Focus mode", detail: "True", priority: 7, countdown: 2, hold: true)),
            .other(kind: "push"),
            .back(rule: "focus"),
        ])
    }

    func testNotificationFields() {
        let error = PanelNotification(title: "x", level: "error")
        XCTAssertEqual(error.level, .error)
        XCTAssertEqual(error.vibration, .notifyError)
        XCTAssertEqual(PanelNotification(level: "success").level, .ok)
        XCTAssertEqual(PanelNotification(level: "nonsense").level, .info)
        XCTAssertEqual(PanelNotification(countdown: 99).countdown, 30, "a notification's countdown is 0–30 s")
        XCTAssertEqual(PanelNotification(seconds: 0).seconds, 1)
        let paged = PanelNotification(title: "Disk", page: "system", countdown: 5)
        XCTAssertEqual(paged.pageRequest, PageRequest(page: "system", name: "Disk", countdown: 5))
        XCTAssertNil(PanelNotification(title: "Plain").pageRequest)
        // A page given as a number, as a webhook may send it.
        let numeric = PanelEvent(seq: 1, kind: "notify", data: .object(["title": .string("n"), "page": .number(2)]))
        XCTAssertEqual(PanelCommand(numeric, deviceID: "a"), .notify(PanelNotification(title: "n", page: "2")))
        // A webhook body is passed through as sent: a huge number is a page that does not exist, not a crash.
        let huge = PanelEvent(seq: 2, kind: "goto", data: .object(["page": .number(1e300)]))
        XCTAssertEqual(PanelCommand(huge, deviceID: "a"), .goto(PageRequest(page: String(1e300))))
        let hugeNotify = PanelEvent(seq: 3, kind: "notify", data: .object(["title": .string("x"), "page": .number(-1e20)]))
        XCTAssertEqual(PanelCommand(hugeNotify, deviceID: "a"), .notify(PanelNotification(title: "x", page: String(-1e20))))
    }

    func testTargetedGotoReachesOnlyTheNamedPhone() throws {
        let targeted = PanelEvent(seq: 5, kind: "goto", data: .object([
            "page": .string("ai"), "countdown": .null, "devices": .array([.string("phoneA1")]),
        ]))
        XCTAssertEqual(PanelCommand(targeted, deviceID: "phoneA1"), .goto(PageRequest(page: "ai")))
        XCTAssertNil(PanelCommand(targeted, deviceID: "phoneB2"))
        XCTAssertNil(PanelCommand(targeted, deviceID: ""))
        // Other kinds and untargeted page switches reach every phone.
        XCTAssertNotNil(PanelCommand(PanelEvent(seq: 4, kind: "goto", data: .object(["page": .string("music")])), deviceID: "phoneB2"))
        // A "next" step is relative, a page called "next" is a page.
        let page = PanelEvent(seq: 6, kind: "goto", data: .object(["page": .string("next")]))
        XCTAssertEqual(PanelCommand(page, deviceID: "x"), .goto(PageRequest(page: "next")))
        // The agent already leaves the targeted event out of the other phone's stream and ?ev= answer.
        XCTAssertFalse(try events("stock-0.10.19/events/stream-phoneB2.sse").contains { $0.seq == 5 })
        let polled = try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/events/state-ev0-phoneB2.json"))
        XCTAssertFalse(polled.events.contains { $0.seq == 5 })
        let mine = try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/events/state-ev0-phoneA1.json"))
        XCTAssertTrue(mine.events.contains { $0.seq == 5 && $0.data?["devices"]?.arrayValue == [.string("phoneA1")] })
    }

    func testActiveRulesDecode() throws {
        let active = try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/events/state-rule-active.json"))
        XCTAssertEqual(active.rules, ["focus", "alert"])
        let paused = try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/events/state-rules-paused-rule-listed.json"))
        XCTAssertEqual(paused.rules, ["alert"])
        XCTAssertNotNil(paused.rulesPaused)
        XCTAssertNil(AgentState().rules)
    }

    // MARK: - Routing per host

    func testEventsRouteToTheirOwnHostAndInbox() throws {
        let local = InMemoryHostLocalState()
        let a = connection(device: "phoneA1", fingerprint: String(repeating: "a", count: 64), name: "A", local: local)
        let b = connection(device: "phoneA1", fingerprint: String(repeating: "b", count: 64), name: "B", local: local)
        var gotA: [PanelCommand] = []
        var gotB: [PanelCommand] = []
        let subA = a.events.subscribe { gotA.append($0) }
        let subB = b.events.subscribe { gotB.append($0) }

        try replay("stock-0.10.19/events/stream-phoneA1.sse", into: a)

        XCTAssertEqual(gotA.count, 17)
        XCTAssertTrue(gotB.isEmpty, "another computer's events never reach this one")
        XCTAssertEqual(a.events.inbox.entries.map(\.title), ["Build broke", "Disk almost full", "Backup done"],
                       "newest first")
        XCTAssertEqual(a.events.inbox.entries.first?.level, "error")
        XCTAssertTrue(b.events.inbox.isEmpty)
        XCTAssertEqual(a.localStore.value(NotificationInbox.self, for: NotificationInbox.storeKey), a.events.inbox,
                       "kept in this host's local store")
        XCTAssertNil(b.localStore.value(NotificationInbox.self, for: NotificationInbox.storeKey))

        // The inbox comes back with the host (a relaunch) and goes with it (forgotten).
        let again = connection(device: "phoneA1", fingerprint: String(repeating: "a", count: 64), name: "A", local: local)
        XCTAssertEqual(again.events.inbox.entries.count, 3)
        again.localStore.removeAll()
        XCTAssertNil(local.load(again.id)[NotificationInbox.storeKey])
        withExtendedLifetime((subA, subB)) {}
    }

    /// The computer's own desktop notifications (`source: "computer"`, agent 0.11.1) reach the panel and the inbox
    /// for this session, but never the phone's storage (upstream `www/main.js` handleNotify, `note.transient`).
    func testComputerNotificationsAreShownButNeverStored() throws {
        let local = InMemoryHostLocalState()
        let a = connection(device: "phoneA1", local: local)
        var got: [PanelNotification] = []
        let sub = a.events.subscribe { if case let .notify(n) = $0 { got.append(n) } }

        try replay("synthetic/events/computer-notifications.sse", into: a)

        XCTAssertEqual(got.map(\.title), ["Backup done", "New message", "4 more from Thunderbird", "Build broke"],
                       "every notification is delivered live")
        XCTAssertEqual(got.map(\.fromComputer), [false, true, true, false])
        XCTAssertEqual(a.events.inbox.entries.map(\.title),
                       ["Build broke", "4 more from Thunderbird", "New message", "Backup done"],
                       "listed in the inbox for this session")
        XCTAssertEqual(a.events.inbox.entries.map(\.sessionOnly), [false, true, true, false])

        let stored = try XCTUnwrap(local.load(a.id)[NotificationInbox.storeKey])
        XCTAssertEqual(try JSONDecoder().decode(NotificationInbox.self, from: stored).entries.map(\.title),
                       ["Build broke", "Backup done"], "only the other sources are stored")
        let text = String(decoding: stored, as: UTF8.self)
        for secret in ["Thunderbird", "New message", "lunch"] {
            XCTAssertFalse(text.contains(secret), "\(secret) reached the store")
        }

        // After a relaunch only the stored ones come back.
        let again = connection(device: "phoneA1", local: local)
        XCTAssertEqual(again.events.inbox.entries.map(\.title), ["Build broke", "Backup done"])
        withExtendedLifetime(sub) {}
    }

    func testComputerSummaryTitleNeedsAllItsFields() {
        func title(_ json: String) throws -> String? {
            let event = try AgentStateDecoder.decode(PanelEvent.self, from: Data(json.utf8))
            guard case let .notify(n)? = PanelCommand(event, deviceID: "p") else { return nil }
            return n.title
        }
        XCTAssertEqual(try title(#"{"seq":1,"kind":"notify","data":{"title":"sent","source":"computer","app":"Mail","more":2}}"#),
                       "2 more from Mail")
        XCTAssertEqual(try title(#"{"seq":1,"kind":"notify","data":{"title":"sent","source":"webhook","app":"Mail","more":2}}"#),
                       "sent", "only the computer's summary")
        XCTAssertEqual(try title(#"{"seq":1,"kind":"notify","data":{"title":"sent","source":"computer","app":"Mail","more":0}}"#),
                       "sent")
        XCTAssertEqual(try title(#"{"seq":1,"kind":"notify","data":{"title":"sent","source":"computer","app":"Mail","more":"2"}}"#),
                       "sent", "a count only as a number")
        XCTAssertEqual(try title(#"{"seq":1,"kind":"notify","data":{"title":"sent","source":"computer","more":2}}"#),
                       "sent", "and only with the app")
    }

    func testOtherPhonesTargetedGotoIsDropped() throws {
        let b = connection(device: "phoneB2")
        var got: [PanelCommand] = []
        let sub = b.events.subscribe { got.append($0) }
        // Even if a targeted event reached this phone (an older agent), it does not act on it.
        b.session.streamOpened()
        _ = b.session.applyStream(SSEFrame(event: "state", data: String(decoding: liveStateJSON(ts: 1, evSeq: 0), as: UTF8.self)), at: t0)
        _ = b.session.applyStream(SSEFrame(event: "event", data: #"{"seq":1,"kind":"goto","data":{"page":"ai","devices":["phoneA1"]},"at":1}"#), at: t0)
        XCTAssertTrue(got.isEmpty)
        XCTAssertEqual(b.session.recentEvents.count, 1, "delivered by the session, ignored by the router")
        withExtendedLifetime(sub) {}
    }

    func testSubscriptionEndsWhenCancelledOrReleased() async throws {
        let a = connection(device: "phoneA1")
        var count = 0
        let sub = a.events.subscribe { _ in count += 1 }
        var released: HostEventSubscription? = a.events.subscribe { _ in count += 100 }
        XCTAssertEqual(a.events.subscriberCount, 2)
        released = nil
        await waitUntil("the released subscription is gone") { a.events.subscriberCount == 1 }
        sub.cancel()
        XCTAssertEqual(a.events.subscriberCount, 0)
        try replay("stock-0.10.19/events/stream-phoneA1.sse", into: a)
        XCTAssertEqual(count, 0)
        XCTAssertNil(released)
    }

    func testStateRevisionCountsAppliedStatesOnly() {
        let session = HostSession(hostID: HostID("h"))
        _ = session.applyPolled(AgentState(ts: 2_000, evSeq: 0, rules: ["focus"]), ticket: session.pollTicket, at: t0)
        XCTAssertEqual(session.stateRevision, 1)
        _ = session.applyPolled(AgentState(ts: 1_000, evSeq: 0, rules: []), ticket: session.pollTicket, at: t0)
        XCTAssertEqual(session.stateRevision, 1, "an older answer is not shown, so its rule list is not news")
        XCTAssertEqual(session.state?.rules, ["focus"])
        _ = session.applyPolled(AgentState(evSeq: 0, rules: []), ticket: session.pollTicket, at: t0)
        XCTAssertEqual(session.stateRevision, 2, "a state without ts is applied")
    }

    func testInboxKeepsTheLastThirty() throws {
        var inbox = NotificationInbox()
        for i in 1...35 { inbox.add(PanelNotification(title: "n\(i)"), at: t0.addingTimeInterval(Double(i))) }
        XCTAssertEqual(inbox.entries.count, NotificationInbox.capacity)
        XCTAssertEqual(inbox.entries.first?.title, "n35")
        XCTAssertEqual(inbox.entries.last?.title, "n6")
        inbox.clear()
        XCTAssertTrue(inbox.isEmpty)

        // The computer's session-only notifications have their own 30, apart from the stored ones.
        for i in 1...35 {
            inbox.add(PanelNotification(title: "n\(i)"), at: t0.addingTimeInterval(Double(i)))
            inbox.add(PanelNotification(title: "c\(i)", fromComputer: true), at: t0.addingTimeInterval(Double(i)))
        }
        XCTAssertEqual(inbox.entries.filter(\.sessionOnly).map(\.title).first, "c35")
        XCTAssertEqual(inbox.entries.filter(\.sessionOnly).count, NotificationInbox.capacity)
        XCTAssertEqual(inbox.entries.filter { !$0.sessionOnly }.count, NotificationInbox.capacity)
        XCTAssertEqual(inbox.entries.last?.title, "n6")
        let decoded = try JSONDecoder().decode(NotificationInbox.self, from: JSONEncoder().encode(inbox))
        XCTAssertEqual(decoded.entries.map(\.title), (6...35).reversed().map { "n\($0)" })
        inbox.clear()
        XCTAssertTrue(inbox.isEmpty)
    }

    // MARK: - Feedback

    func testFeedbackSettingsAndChimeRule() throws {
        let config = try AgentStateDecoder.decode(AgentConfig.self, from: Fixture.data("stock-0.10.19/state/config.json"))
        let settings = FeedbackSettings(config: config.config)
        XCTAssertEqual(settings, FeedbackSettings(vibrate: true, notifySound: false, notifyTone: "beeps", volume: 70))
        XCTAssertNil(settings.notifySoundPath)
        XCTAssertFalse(settings.chimes(PanelNotification(title: "quiet")))
        XCTAssertTrue(settings.chimes(PanelNotification(title: "loud", sound: true)), "the notification's own sound wins")
        var on = settings
        on.notifySound = true
        XCTAssertFalse(on.chimes(PanelNotification(sound: false)))
        XCTAssertTrue(on.chimes(PanelNotification()))
        let custom = FeedbackSettings(config: .object(["soundRevs": .object(["notify": .number(17)])]))
        XCTAssertEqual(custom.notifySoundPath, "/api/sound/notify?v=17")

        var window = ChimeWindow()
        XCTAssertTrue(window.take(at: t0))
        XCTAssertFalse(window.take(at: t0.addingTimeInterval(1)), "one chime for notifications that come together")
        XCTAssertTrue(window.take(at: t0.addingTimeInterval(1.6)))
    }
}
