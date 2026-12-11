import CoreGraphics
import Foundation
import XCTest
@testable import DeskPanelKit

// MARK: - Messages and options

final class TrackpadMessageTests: XCTestCase {
    func testFramesAreTheStockPanelsJSON() {
        XCTAssertEqual(TrackpadMessage.move(dx: 12, dy: -3).json, #"{"type":"move","dx":12,"dy":-3}"#)
        XCTAssertEqual(TrackpadMessage.scroll(dx: 0, dy: -30).json, #"{"type":"scroll","dx":0,"dy":-30,"delta":-30}"#)
        XCTAssertEqual(TrackpadMessage.click.json, #"{"type":"click"}"#)
        XCTAssertEqual(TrackpadMessage.rightClick.json, #"{"type":"rightClick"}"#)
        XCTAssertEqual(TrackpadMessage.mouseDown.json, #"{"type":"mousedown"}"#)
        XCTAssertEqual(TrackpadMessage.mouseUp.json, #"{"type":"mouseup"}"#)
        XCTAssertEqual(TrackpadMessage.gesture(.swipe(fingers: 3, .up)).json, #"{"type":"swipe3up"}"#)
        XCTAssertEqual(TrackpadMessage.gesture(.swipe(fingers: 4, .left)).json, #"{"type":"swipe4left"}"#)
        XCTAssertEqual(TrackpadMessage.gesture(.spread).json, #"{"type":"spread"}"#)
        XCTAssertEqual(TrackpadMessage.gesture(.pinch).json, #"{"type":"pinch"}"#)
        // valid JSON
        for message in [TrackpadMessage.move(dx: 1, dy: 2), .scroll(dx: 3, dy: 4), .click, .gesture(.pinch)] {
            XCTAssertNotNil(try? JSONSerialization.jsonObject(with: message.data))
        }
    }

    func testOptionsDefaultsAndLimits() throws {
        let defaults = TrackpadOptions(.object([:]))
        XCTAssertFalse(defaults.control)
        XCTAssertEqual(defaults.sensitivity, 1)
        XCTAssertTrue(defaults.acceleration)
        XCTAssertTrue(defaults.inertialScroll)
        XCTAssertFalse(defaults.doubleTapDrag)
        XCTAssertEqual(defaults.holdDuration, 350)
        XCTAssertEqual(defaults.scrollBar, .right)
        XCTAssertEqual(defaults.scrollBarWidth, 36)
        XCTAssertEqual(defaults.haptics, .normal)
        XCTAssertFalse(defaults.scrollHaptics)
        XCTAssertTrue(defaults.hint.hasPrefix("Turn on control"))

        let odd = TrackpadOptions(.object(["control": .number(1), "sensitivity": .string("2.5"), "holdDuration": .number(20),
                                           "scrollBarWidth": .number(4), "scrollBar": .string("sideways"),
                                           "haptics": .string("off"), "scrollSpeed": .number(0)]))
        XCTAssertTrue(odd.control)
        XCTAssertEqual(odd.sensitivity, 2.5)
        XCTAssertEqual(odd.holdDuration, 100)
        XCTAssertEqual(odd.scrollBarWidth, 16)
        XCTAssertEqual(odd.scrollBar, .right)
        XCTAssertEqual(odd.hapticStrength, 0)
        XCTAssertEqual(odd.scrollSpeed, 1)
    }

    func testOptionsFromTheTrackpadFixture() throws {
        let config = try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("synthetic/config/trackpad.json"))
        let pages = try XCTUnwrap(config["config"]?["pages"]?.arrayValue)
        func options(_ page: Int, _ widget: Int) -> TrackpadOptions {
            TrackpadOptions(pages[page]["widgets"]?.arrayValue?[widget]["options"] ?? .null)
        }
        XCTAssertTrue(options(0, 0).control)
        XCTAssertEqual(options(0, 0).hint, "Drag to move · Tap to click · Hold to drag · Bar or 2 fingers to scroll")
        let left = options(1, 0)
        XCTAssertEqual(left.scrollBar, .left)
        XCTAssertEqual(left.scrollBarWidth, 48)
        XCTAssertTrue(left.doubleTapDrag)
        XCTAssertTrue(left.naturalScroll)
        XCTAssertEqual(left.holdDuration, 500)
        let plain = options(1, 1)
        XCTAssertEqual(plain.scrollBar, TrackpadOptions.ScrollBar.none)
        XCTAssertFalse(plain.acceleration)
        XCTAssertFalse(plain.inertialScroll)
        XCTAssertEqual(plain.hint, "Drag to move · Tap to click · Hold to drag · Two fingers to scroll")
        XCTAssertFalse(options(2, 0).control)
    }
}

// MARK: - Gestures

final class TrackpadEngineTests: XCTestCase {
    private func engine(_ options: [String: JSONValue] = [:], mac: Bool = false) -> TrackpadEngine {
        var raw = options
        raw["control"] = .bool(true)
        return TrackpadEngine(options: TrackpadOptions(.object(raw)), gesturesAct: mac)
    }

    private func sent(_ effects: [TrackpadEffect]) -> [TrackpadMessage] {
        effects.compactMap { if case let .send(m) = $0 { return m } else { return nil } }
    }

    private func feels(_ effects: [TrackpadEffect]) -> [TrackpadFeel] {
        effects.compactMap { if case let .feel(f) = $0 { return f } else { return nil } }
    }

    private func t(_ id: Int, _ x: CGFloat, _ y: CGFloat, bar: Bool = false) -> TrackpadTouch {
        TrackpadTouch(id: id, point: CGPoint(x: x, y: y), onBar: bar)
    }

    func testTapClicks() {
        let pad = engine()
        XCTAssertEqual(sent(pad.touchesBegan([t(1, 100, 100)], at: 1.0)), [])
        let up = pad.touchesEnded([t(1, 102, 101)], at: 1.1)
        XCTAssertEqual(sent(up), [.click])
        XCTAssertEqual(feels(up), [.click])
        XCTAssertFalse(pad.isBusy)
    }

    func testSlowTouchWithoutMovingIsNotATap() {
        let pad = engine(["holdDuration": .number(5000)])
        _ = pad.touchesBegan([t(1, 100, 100)], at: 1.0)
        XCTAssertEqual(sent(pad.touchesEnded([t(1, 100, 100)], at: 1.4)), [])
    }

    func testDragMovesThePointerAfterTheJitterThreshold() {
        let pad = engine(["acceleration": .bool(false)])
        _ = pad.touchesBegan([t(1, 100, 100)], at: 1.0)
        // 4 points: still a tap's jitter, held back
        XCTAssertEqual(sent(pad.touchesMoved([t(1, 104, 100)], at: 1.016)), [])
        // past 6 points and the landing grace: everything held back goes at once
        XCTAssertEqual(sent(pad.touchesMoved([t(1, 120, 90)], at: 1.060)), [.move(dx: 20, dy: -10)])
        XCTAssertEqual(sent(pad.touchesMoved([t(1, 125, 92)], at: 1.076)), [.move(dx: 5, dy: 2)])
        // moved: lifting is not a click
        XCTAssertEqual(sent(pad.touchesEnded([t(1, 125, 92)], at: 1.090)), [])
    }

    func testSensitivityAndAccelerationScaleTheMove() {
        let slow = engine(["sensitivity": .number(2), "acceleration": .bool(false)])
        _ = slow.touchesBegan([t(1, 0, 0)], at: 0)
        _ = slow.touchesMoved([t(1, 10, 0)], at: 0.05)
        XCTAssertEqual(sent(slow.touchesMoved([t(1, 20, 0)], at: 0.066)), [.move(dx: 20, dy: 0)])

        let fast = engine()
        _ = fast.touchesBegan([t(1, 0, 0)], at: 0)
        _ = fast.touchesMoved([t(1, 10, 0)], at: 0.05)
        let moves = sent(fast.touchesMoved([t(1, 20, 0)], at: 0.066))
        guard case let .move(dx, _)? = moves.first else { return XCTFail("no move") }
        XCTAssertGreaterThanOrEqual(dx, 35) // ≥ 3.5× gain
        XCTAssertEqual(TrackpadEngine.gain(0), 3.5)
        XCTAssertEqual(TrackpadEngine.gain(100), 3.5 + 1.6 * 10000 / 10002, accuracy: 1e-9)
    }

    func testLandingGraceHoldsTheFirstMovesWhenASecondFingerLands() {
        let pad = engine(["acceleration": .bool(false)])
        _ = pad.touchesBegan([t(1, 100, 100)], at: 1.0)
        XCTAssertEqual(sent(pad.touchesMoved([t(1, 110, 100)], at: 1.010)), [])
        XCTAssertTrue(pad.isBusy)
        // the second finger lands inside the grace: no pointer move at all
        _ = pad.touchesBegan([t(2, 200, 100)], at: 1.020)
        XCTAssertEqual(sent(pad.tick(at: 1.050)), [])
    }

    func testLandingGraceSendsWhenNoSecondFingerCame() {
        let pad = engine(["acceleration": .bool(false)])
        _ = pad.touchesBegan([t(1, 100, 100)], at: 1.0)
        _ = pad.touchesMoved([t(1, 110, 100)], at: 1.010)
        XCTAssertEqual(sent(pad.tick(at: 1.030)), [])
        XCTAssertEqual(sent(pad.tick(at: 1.041)), [.move(dx: 10, dy: 0)])
    }

    func testHoldDragsWithTheButtonDown() {
        let pad = engine(["acceleration": .bool(false)])
        _ = pad.touchesBegan([t(1, 50, 50)], at: 2.0)
        XCTAssertEqual(sent(pad.tick(at: 2.2)), [])
        let hold = pad.tick(at: 2.36)
        XCTAssertEqual(sent(hold), [.mouseDown])
        XCTAssertEqual(feels(hold), [.drag])
        XCTAssertTrue(pad.isDragging)
        XCTAssertEqual(sent(pad.touchesMoved([t(1, 60, 55)], at: 2.4)), [.move(dx: 10, dy: 5)])
        XCTAssertEqual(sent(pad.touchesEnded([t(1, 60, 55)], at: 2.5)), [.mouseUp])
        XCTAssertFalse(pad.isDragging)
    }

    func testLeavingTheScreenReleasesAHeldButton() {
        let pad = engine()
        _ = pad.touchesBegan([t(1, 50, 50)], at: 2.0)
        _ = pad.tick(at: 2.4)
        XCTAssertEqual(sent(pad.reset()), [.mouseUp])
        XCTAssertEqual(sent(pad.reset()), [])
    }

    func testDoubleTapDrag() {
        let pad = engine(["doubleTapDrag": .bool(true), "acceleration": .bool(false)])
        _ = pad.touchesBegan([t(1, 50, 50)], at: 1.0)
        XCTAssertEqual(sent(pad.touchesEnded([t(1, 50, 50)], at: 1.08)), []) // the click waits for a second tap
        XCTAssertTrue(pad.isBusy)
        XCTAssertEqual(sent(pad.touchesBegan([t(2, 52, 50)], at: 1.2)), [.mouseDown])
        XCTAssertEqual(sent(pad.touchesMoved([t(2, 80, 50)], at: 1.3)), [.move(dx: 28, dy: 0)])
        XCTAssertEqual(sent(pad.touchesEnded([t(2, 80, 50)], at: 1.4)), [.mouseUp])

        // a single tap clicks once the window has passed
        _ = pad.touchesBegan([t(3, 50, 50)], at: 3.0)
        _ = pad.touchesEnded([t(3, 50, 50)], at: 3.05)
        XCTAssertEqual(sent(pad.tick(at: 3.2)), [])
        XCTAssertEqual(sent(pad.tick(at: 3.41)), [.click])
    }

    func testTwoFingerTapRightClicks() {
        let pad = engine()
        _ = pad.touchesBegan([t(1, 100, 100), t(2, 160, 100)], at: 1.0)
        let up = pad.touchesEnded([t(1, 100, 100), t(2, 160, 100)], at: 1.15)
        XCTAssertEqual(sent(up), [.rightClick])
        XCTAssertEqual(feels(up), [.rightClick])
    }

    func testTwoFingerScrollLocksToTheAxis() {
        let pad = engine()
        _ = pad.touchesBegan([t(1, 100, 100), t(2, 160, 100)], at: 1.0)
        // both fingers 4 points down: ×5 each, reversed (not natural): -40 in all, and the axis locks to y
        var messages = sent(pad.touchesMoved([t(1, 100, 104), t(2, 160, 104)], at: 1.016))
        XCTAssertEqual(messages, [.scroll(dx: 0, dy: -40)])
        // locked to y: a little sideways drift is ignored
        messages = sent(pad.touchesMoved([t(1, 102, 110), t(2, 162, 110)], at: 1.032))
        XCTAssertEqual(messages, [.scroll(dx: 0, dy: -60)])
        XCTAssertEqual(sent(pad.touchesEnded([t(1, 102, 110), t(2, 162, 110)], at: 1.5)), []) // no right click
    }

    func testNaturalScrollFollowsTheFingers() {
        let pad = engine(["naturalScroll": .bool(true), "inertialScroll": .bool(false)])
        _ = pad.touchesBegan([t(1, 100, 100), t(2, 160, 100)], at: 1.0)
        XCTAssertEqual(sent(pad.touchesMoved([t(1, 100, 104), t(2, 160, 104)], at: 1.016)), [.scroll(dx: 0, dy: 40)])
    }

    func testAFlickCoastsAndStops() {
        let pad = engine()
        _ = pad.touchesBegan([t(1, 100, 300), t(2, 160, 300)], at: 1.0)
        var y: CGFloat = 300
        var time = 1.0
        for _ in 0..<5 {
            y -= 20; time += 0.016
            _ = pad.touchesMoved([t(1, 100, y), t(2, 160, y)], at: time)
        }
        _ = pad.touchesEnded([t(1, 100, y), t(2, 160, y)], at: time + 0.005)
        XCTAssertTrue(pad.isBusy)
        var coasted = 0
        var frames = 0
        while pad.isBusy && frames < 2000 {
            time += 1.0 / 60
            frames += 1
            for case let .scroll(_, dy) in sent(pad.tick(at: time)) { coasted += dy }
        }
        XCTAssertFalse(pad.isBusy)
        XCTAssertGreaterThan(coasted, 300) // up, away from the fingers' direction: positive wheel
        XCTAssertLessThan(frames, 2000)
    }

    func testNoCoastWhenInertiaIsOff() {
        let pad = engine(["inertialScroll": .bool(false)])
        _ = pad.touchesBegan([t(1, 100, 300), t(2, 160, 300)], at: 1.0)
        _ = pad.touchesMoved([t(1, 100, 260), t(2, 160, 260)], at: 1.016)
        _ = pad.touchesEnded([t(1, 100, 240), t(2, 160, 240)], at: 1.020)
        XCTAssertFalse(pad.isBusy)
    }

    func testScrollBar() {
        let pad = engine()
        _ = pad.touchesBegan([t(1, 300, 100, bar: true)], at: 1.0)
        XCTAssertEqual(sent(pad.touchesMoved([t(1, 300, 103)], at: 1.016)), [.scroll(dx: 0, dy: -30)])
        // the bar never clicks
        XCTAssertEqual(sent(pad.touchesEnded([t(1, 300, 103)], at: 1.05)), [])
    }

    func testThreeFingerSwipe() {
        let pad = engine(mac: true)
        let start = [t(1, 100, 300), t(2, 150, 300), t(3, 200, 300)]
        _ = pad.touchesBegan(start, at: 1.0)
        XCTAssertEqual(sent(pad.touchesMoved([t(1, 100, 260), t(2, 150, 260), t(3, 200, 260)], at: 1.02)), [])
        let swipe = pad.touchesMoved([t(1, 100, 220), t(2, 150, 220), t(3, 200, 220)], at: 1.04)
        XCTAssertEqual(sent(swipe), [.gesture(.swipe(fingers: 3, .up))])
        XCTAssertEqual(feels(swipe), [.swipe])
        // the fingers do nothing more until all lift
        XCTAssertEqual(sent(pad.touchesMoved([t(1, 100, 100), t(2, 150, 100), t(3, 200, 100)], at: 1.06)), [])
        XCTAssertEqual(sent(pad.touchesEnded([t(1, 100, 100), t(2, 150, 100), t(3, 200, 100)], at: 1.1)), [])
    }

    func testFourFingerSwipeSidewaysWithoutVibrationOnAnotherComputer() {
        let pad = engine(mac: false)
        _ = pad.touchesBegan([t(1, 100, 100), t(2, 150, 100), t(3, 200, 100), t(4, 250, 100)], at: 1.0)
        let swipe = pad.touchesMoved([t(1, 30, 100), t(2, 80, 100), t(3, 130, 100), t(4, 180, 100)], at: 1.03)
        XCTAssertEqual(sent(swipe), [.gesture(.swipe(fingers: 4, .left))])
        XCTAssertEqual(feels(swipe), [])
    }

    func testSpreadAndPinchAreJudgedWhenTheFingersRest() {
        let corners: [(CGFloat, CGFloat)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        func fingers(_ r: CGFloat) -> [TrackpadTouch] {
            corners.enumerated().map { t($0.offset + 1, 200 + $0.element.0 * r, 200 + $0.element.1 * r) }
        }
        let spread = engine(mac: true)
        _ = spread.touchesBegan(fingers(30), at: 1.0)
        XCTAssertEqual(sent(spread.touchesMoved(fingers(50), at: 1.02)), []) // not while moving
        let judged = spread.tick(at: 1.2)
        XCTAssertEqual(sent(judged), [.gesture(.spread)])
        XCTAssertEqual(feels(judged), [.spread])

        let pinch = engine(mac: true)
        _ = pinch.touchesBegan(fingers(60), at: 1.0)
        _ = pinch.touchesMoved(fingers(35), at: 1.02)
        // a finger lifting judges at once
        XCTAssertEqual(sent(pinch.touchesEnded([fingers(35)[0]], at: 1.05)), [.gesture(.pinch)])
    }

    func testHapticsFollowTheOptions() {
        let off = engine(["haptics": .string("off")])
        _ = off.touchesBegan([t(1, 10, 10)], at: 1)
        XCTAssertEqual(feels(off.touchesEnded([t(1, 10, 10)], at: 1.05)), [])

        let ticks = engine(["scrollHaptics": .bool(true), "inertialScroll": .bool(false)])
        _ = ticks.touchesBegan([t(1, 300, 100, bar: true)], at: 1.0)
        XCTAssertEqual(feels(ticks.touchesMoved([t(1, 300, 113)], at: 1.016)), [.scroll]) // 130 ≥ one notch
        XCTAssertEqual(feels(ticks.touchesMoved([t(1, 300, 126)], at: 1.032)), []) // within 45 ms
    }
}

// MARK: - The link: socket, POST fallback, 403

@MainActor
final class TrackpadLinkTests: XCTestCase {
    final class FakeSocket: AgentWebSocket, @unchecked Sendable {
        private let lock = NSLock()
        private var _sent: [String] = []
        private var _closed = false
        private var waiters: [CheckedContinuation<Void, Never>] = []
        var failSends = false

        var sent: [String] { lock.lock(); defer { lock.unlock() }; return _sent }
        var closed: Bool { lock.lock(); defer { lock.unlock() }; return _closed }

        func send(_ text: String) async throws {
            try lock.withLock {
                if _closed || failSends { throw TransportError.cannotConnect }
                _sent.append(text)
            }
        }

        func ping() async throws {
            if closed { throw TransportError.cannotConnect }
        }

        func waitForClose() async {
            await withCheckedContinuation { continuation in
                lock.lock()
                if _closed { lock.unlock(); continuation.resume(); return }
                waiters.append(continuation)
                lock.unlock()
            }
        }

        func close() {
            lock.lock()
            _closed = true
            let w = waiters
            waiters = []
            lock.unlock()
            w.forEach { $0.resume() }
        }
    }

    final class FakeHost: TrackpadHost {
        enum Open { case socket(FakeSocket), refuse(Int), fail }
        var opens: [Open]
        var opened = 0
        var posts: [Data] = []
        var postStatus = 200
        var postDelay: UInt64 = 0

        init(_ opens: [Open]) { self.opens = opens }

        func openTrackpadSocket() async throws -> any AgentWebSocket {
            opened += 1
            let next = opens.isEmpty ? .fail : opens.removeFirst()
            switch next {
            case let .socket(socket): return socket
            case let .refuse(status): throw WebSocketOpenError.refused(status: status)
            case .fail: throw TransportError.cannotConnect
            }
        }

        func postTrackpad(_ body: Data) async throws {
            if postDelay > 0 { try? await Task.sleep(nanoseconds: postDelay) }
            posts.append(body)
            if postStatus != 200 { throw HostCommandError.refused(status: postStatus) }
        }
    }

    /// Retries wait until the test ends: one open attempt per start.
    private let parked: @Sendable (TimeInterval) async throws -> Void = { _ in
        try await Task.sleep(nanoseconds: 60_000_000_000)
    }

    func testSendsOverTheSocketInOrder() async {
        let socket = FakeSocket()
        let host = FakeHost([.socket(socket)])
        let link = TrackpadLink(host: host, sleep: parked)
        link.start()
        await waitUntil("socket open") { link.status == .socket }
        link.send([.move(dx: 3, dy: 4), .click, .scroll(dx: 0, dy: -30), .gesture(.swipe(fingers: 3, .up))])
        await waitUntil("sent") { socket.sent.count == 4 }
        XCTAssertEqual(socket.sent, [#"{"type":"move","dx":3,"dy":4}"#, #"{"type":"click"}"#,
                                     #"{"type":"scroll","dx":0,"dy":-30,"delta":-30}"#, #"{"type":"swipe3up"}"#])
        XCTAssertTrue(host.posts.isEmpty)
        XCTAssertEqual(link.sentOverSocket, 4)
    }

    func testFallsBackToPostWithAJSONBodyWhenTheSocketCannotOpen() async throws {
        let host = FakeHost([.fail])
        let link = TrackpadLink(host: host, sleep: parked)
        link.start()
        await waitUntil("posting") { link.status == .posting }
        link.send(.move(dx: -7, dy: 2))
        link.send(.rightClick)
        await waitUntil("posted") { host.posts.count == 2 }
        let first = try JSONSerialization.jsonObject(with: host.posts[0]) as? [String: Any]
        XCTAssertEqual(first?["type"] as? String, "move")
        XCTAssertEqual(first?["dx"] as? Int, -7)
        XCTAssertEqual(first?["dy"] as? Int, 2)
        XCTAssertEqual(String(decoding: host.posts[1], as: UTF8.self), #"{"type":"rightClick"}"#)
        XCTAssertEqual(link.sentByPost, 2)
        XCTAssertEqual(link.status, .posting)
    }

    func testARefusedSocketShowsTurnOnControl() async {
        let host = FakeHost([.refuse(403)])
        let link = TrackpadLink(host: host, sleep: parked)
        link.start()
        await waitUntil("control off") { link.status == .controlOff }
    }

    func testARefusedPostShowsTurnOnControl() async {
        let host = FakeHost([.fail])
        host.postStatus = 403
        let link = TrackpadLink(host: host, sleep: parked)
        link.start()
        await waitUntil("posting") { link.status == .posting }
        link.send(.click)
        await waitUntil("control off") { link.status == .controlOff }
        XCTAssertEqual(host.posts.count, 1) // sent once, not again
    }

    /// The stock agent's answers with the trackpad's control off (`stock-0.10.19/trackpad/control-off.json`): the
    /// upgrade and the POST are both refused with 403, and the pad says how to turn control on.
    func testStockRefusalWithControlOff() async throws {
        let recorded = try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("stock-0.10.19/trackpad/control-off.json"))
        let widget = try XCTUnwrap(recorded["page"]?["widgets"]?.arrayValue?.first)
        XCTAssertEqual(widget["type"]?.stringValue, "trackpad")
        XCTAssertFalse(TrackpadOptions(widget["options"] ?? .null).control)
        let statuses = (recorded["answers"]?.arrayValue ?? []).compactMap { $0["status"]?.int64Value }
        XCTAssertEqual(statuses, [403, 403, 403, 403])

        let upgrade = FakeHost([.refuse(Int(statuses[1]))])
        let refusedSocket = TrackpadLink(host: upgrade, sleep: parked)
        refusedSocket.start()
        await waitUntil("upgrade refused") { refusedSocket.status == .controlOff }

        let post = FakeHost([.fail])
        post.postStatus = Int(statuses[0])
        let refusedPost = TrackpadLink(host: post, sleep: parked)
        refusedPost.start()
        await waitUntil("posting") { refusedPost.status == .posting }
        refusedPost.send(.click)
        await waitUntil("post refused") { refusedPost.status == .controlOff }
        refusedSocket.stop()
        refusedPost.stop()
    }

    func testMovesWaitingBehindASlowPostAreMerged() async {
        let host = FakeHost([.fail])
        host.postDelay = 50_000_000
        let link = TrackpadLink(host: host, sleep: parked)
        link.start()
        await waitUntil("posting") { link.status == .posting }
        link.send(.click)
        for _ in 0..<10 { link.send(.move(dx: 2, dy: -1)) }
        link.send(.mouseUp)
        await waitUntil("posted") { host.posts.count == 3 }
        XCTAssertEqual(host.posts.map { String(decoding: $0, as: UTF8.self) },
                       [#"{"type":"click"}"#, #"{"type":"move","dx":20,"dy":-10}"#, #"{"type":"mouseup"}"#])
    }

    func testStopClosesTheSocketAtOnceAndSendsNothingMore() async {
        let socket = FakeSocket()
        let host = FakeHost([.socket(socket)])
        let link = TrackpadLink(host: host, sleep: parked)
        link.start()
        await waitUntil("socket open") { link.status == .socket }
        link.send(.move(dx: 1, dy: 1))
        link.send(.mouseUp)
        link.stop() // a write in flight does not keep the socket open; the release still goes, by POST
        XCTAssertTrue(socket.closed)
        link.send(.click)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(socket.sent, [])
        XCTAssertEqual(host.posts.map { String(decoding: $0, as: UTF8.self) }, [#"{"type":"mouseup"}"#])
        XCTAssertEqual(link.status, .idle)
    }

    func testStopStillReleasesAHeldButtonBehindASlowPost() async {
        let host = FakeHost([.fail])
        host.postDelay = 100_000_000
        let link = TrackpadLink(host: host, sleep: parked)
        link.start()
        await waitUntil("posting") { link.status == .posting }
        link.send(.mouseDown)
        try? await Task.sleep(nanoseconds: 20_000_000) // mousedown is now in flight
        link.send(.move(dx: 5, dy: 5))
        link.send(.mouseUp)
        link.stop() // the pad leaves the screen: the move is dropped, the release still goes
        await waitUntil("released") { host.posts.count == 2 }
        XCTAssertEqual(host.posts.map { String(decoding: $0, as: UTF8.self) },
                       [#"{"type":"mousedown"}"#, #"{"type":"mouseup"}"#])
    }

    func testAClosedSocketIsOpenedAgainAndPostsMeanwhile() async {
        let first = FakeSocket(), second = FakeSocket()
        let host = FakeHost([.socket(first), .socket(second)])
        let link = TrackpadLink(host: host, timing: .init(reconnect: 0.05), sleep: HostConnection.taskSleep)
        link.start()
        await waitUntil("socket open") { link.status == .socket }
        first.close() // the agent restarted
        await waitUntil("reconnecting") { link.status != .socket }
        link.send(.click)
        await waitUntil("posted meanwhile") { host.posts.count == 1 }
        await waitUntil("open again") { link.status == .socket && host.opened == 2 }
        link.send(.click)
        await waitUntil("on the new socket") { second.sent.count == 1 }
        link.stop()
    }
}

// MARK: - The host's requests

@MainActor
final class TrackpadHostTests: XCTestCase {
    final class SocketTransport: AgentTransport, @unchecked Sendable {
        let lock = NSLock()
        var requests: [URLRequest] = []
        var socketRequests: [URLRequest] = []
        var status = 200

        func send(_ request: URLRequest) async throws -> (HTTPURLResponse, Data) {
            let status = lock.withLock { requests.append(request); return self.status }
            return (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data())
        }

        func openWebSocket(_ request: URLRequest) async throws -> any AgentWebSocket {
            lock.withLock { socketRequests.append(request) }
            throw WebSocketOpenError.refused(status: 403)
        }

        func invalidate() {}
    }

    func testPostCarriesTheJSONBodyAndTheKeyWithoutOrigin() async throws {
        let transport = SocketTransport()
        let connection = HostConnection(credentials: credentials(hosts: ["10.0.0.2"], token: "FIXTURE-TOKEN-pad"),
                                        makeTransport: { _, _ in transport }, identity: .test)
        try await connection.postTrackpad(TrackpadMessage.scroll(dx: 0, dy: -120).data)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://10.0.0.2:18766/api/trackpad")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer FIXTURE-TOKEN-pad")
        XCTAssertNil(request.value(forHTTPHeaderField: "Origin"))
        XCTAssertEqual(request.httpBody.map { String(decoding: $0, as: UTF8.self) },
                       #"{"type":"scroll","dx":0,"dy":-120,"delta":-120}"#)

        transport.status = 403
        do {
            try await connection.postTrackpad(TrackpadMessage.click.data)
            XCTFail("expected a refusal")
        } catch let error as HostCommandError {
            XCTAssertEqual(error, .refused(status: 403))
        }
    }

    func testSocketGoesToTheHostsOwnAddressWithItsKey() async throws {
        let transport = SocketTransport()
        let connection = HostConnection(credentials: credentials(hosts: ["10.0.0.9"], token: "FIXTURE-TOKEN-pad"),
                                        makeTransport: { _, _ in transport }, identity: .test)
        do {
            _ = try await connection.openTrackpadSocket()
            XCTFail("expected a refusal")
        } catch let error as WebSocketOpenError {
            XCTAssertEqual(error, .refused(status: 403))
        }
        let request = try XCTUnwrap(transport.socketRequests.first)
        XCTAssertEqual(request.url?.absoluteString, "wss://10.0.0.9:18766/api/trackpad")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer FIXTURE-TOKEN-pad")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-PhoneBox-Platform"), "ios")
        XCTAssertNil(request.value(forHTTPHeaderField: "Origin"))
    }

    func testEachHostHasItsOwnLink() async {
        let a = SocketTransport(), b = SocketTransport()
        let first = HostConnection(credentials: credentials(name: "A", hosts: ["10.0.0.1"]),
                                   makeTransport: { _, _ in a }, identity: .test)
        let second = HostConnection(credentials: credentials(name: "B", hosts: ["10.0.0.2"]),
                                    makeTransport: { _, _ in b }, identity: .test)
        let link = TrackpadLink(host: second, sleep: { _ in try await Task.sleep(nanoseconds: 60_000_000_000) })
        link.start()
        await waitUntil("refused") { link.status == .controlOff }
        _ = first
        XCTAssertTrue(a.socketRequests.isEmpty)
        XCTAssertEqual(b.socketRequests.count, 1)
        link.stop()
    }
}

// MARK: - Haptics

/// F-3: the pad's vibrations go through `PhoneHaptics`, so the computer's `display.vibrate` and the night screen keep
/// them quiet like every other vibration of the panel (controls.js `feel` → main.js `buzz`).
@MainActor
final class TrackpadHapticsTests: XCTestCase {
    func testFeelsFollowTheComputersVibrationSettingAndTheNight() throws {
        let iPhone = FakeHaptics(supportsHaptics: true)
        let haptics = PhoneHaptics(hardware: iPhone)
        let on = FeedbackSettings(config: .object(["display": .object([:])]))
        let off = FeedbackSettings(config: .object(["display": .object(["vibrate": .bool(false)])]))
        XCTAssertTrue(on.vibrate)
        XCTAssertFalse(off.vibrate)

        haptics.feel(.click, strength: 1, settings: off, night: false)
        haptics.feel(.drag, strength: 1.8, settings: off, night: false)
        XCTAssertEqual(iPhone.patterns, [], "display.vibrate off: the pad never vibrates")
        haptics.feel(.click, strength: 1, settings: on, night: true)
        XCTAssertEqual(iPhone.patterns, [], "quiet on the night screen")
        haptics.feel(.click, strength: 0, settings: on, night: false)
        XCTAssertEqual(iPhone.patterns, [], "the widget's haptics off")

        haptics.feel(.click, strength: 1, settings: on, night: false)
        haptics.feel(.rightClick, strength: 0.6, settings: on, night: false)
        XCTAssertEqual(iPhone.patterns, [VibrationPattern("0,14")!, VibrationPattern("0,8,70,8")!])
        XCTAssertEqual(iPhone.ticks, 0)

        let iPad = FakeHaptics(supportsHaptics: false)
        PhoneHaptics(hardware: iPad).feel(.click, strength: 1, settings: on, night: false)
        XCTAssertEqual(iPad.patterns, [])
    }

    func testStockPatternsScaleOnlyTheVibrations() throws {
        XCTAssertEqual(TrackpadFeel.click.vibration(strength: 1.8), VibrationPattern("0,25"))
        XCTAssertEqual(TrackpadFeel.swipe.vibration(strength: 1), VibrationPattern("0,20,45,20"))
        XCTAssertEqual(TrackpadFeel.pinch.vibration(strength: 0.6), VibrationPattern("0,27"))
        XCTAssertEqual(TrackpadFeel.scroll.vibration(strength: 0.3), VibrationPattern("0,4"), "never under 4 ms")
        XCTAssertNil(TrackpadFeel.drag.vibration(strength: 0))
    }
}
