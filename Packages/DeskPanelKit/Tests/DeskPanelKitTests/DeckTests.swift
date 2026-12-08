import Foundation
import XCTest
@testable import DeskPanelKit

// MARK: - Test doubles

/// A deck host that records every request and answers from a script. Answers can be held back with `gate` to test
/// what happens while a request is on its way.
@MainActor
final class FakeDeckHost: DeckHost {
    nonisolated let id: HostID
    private(set) var posts: [String] = []
    private(set) var reads: [String] = []
    /// Answers a POST path: a body, or a thrown `HostCommandError`.
    var answer: (String) throws -> Data = { _ in Data(#"{"ok":true}"#.utf8) }
    var readAnswer: (String) throws -> (Int, Data) = { _ in (200, Data("{}".utf8)) }
    /// While set, POSTs whose path contains the key wait until `open(_:)`.
    private var gates: [String: [CheckedContinuation<Void, Never>]] = [:]
    private var held: Set<String> = []

    init(id: HostID = HostID(String(repeating: "d", count: 64))) { self.id = id }

    func hold(_ fragment: String) { held.insert(fragment) }

    func open(_ fragment: String) {
        held.remove(fragment)
        for continuation in gates.removeValue(forKey: fragment) ?? [] { continuation.resume() }
    }

    func waiting(_ fragment: String) -> Int { gates[fragment]?.count ?? 0 }

    func sendCommand(_ path: String) async throws -> Data {
        posts.append(path)
        if let fragment = held.first(where: { path.contains($0) }) {
            await withCheckedContinuation { gates[fragment, default: []].append($0) }
        }
        return try answer(path)
    }

    func deckRead(_ path: String) async throws -> (status: Int, body: Data) {
        reads.append(path)
        let (status, body) = try readAnswer(path)
        return (status, body)
    }

    func posts(containing fragment: String) -> [String] { posts.filter { $0.contains(fragment) } }
}

/// A sleep the test ends by hand.
final class ManualSleeper: @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [CheckedContinuation<Void, Error>] = []
    private(set) var asked: [TimeInterval] = []

    var sleep: @Sendable (TimeInterval) async throws -> Void {
        { [self] seconds in
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                lock.lock(); waiters.append(c); asked.append(seconds); lock.unlock()
            }
        }
    }

    var pending: Int { lock.lock(); defer { lock.unlock() }; return waiters.count }

    /// Ends every sleep now waiting.
    func fire() {
        lock.lock(); let now = waiters; waiters = []; lock.unlock()
        for c in now { c.resume() }
    }
}

private func result(_ json: String) -> Data { Data(json.utf8) }

// MARK: - Decoding

final class DeckDecodingTests: XCTestCase {
    func testStockLinuxStateWithoutAudioBackend() throws {
        let s = try JSONDecoder().decode(DeckSnapshot.self, from: Fixture.data("stock-0.10.19/deck/controls-state-linux.json"))
        XCTAssertEqual(s.platform, "linux")
        XCTAssertFalse(s.audio.available)
        XCTAssertEqual(s.audio.error, "Audio backend is unavailable")
        XCTAssertEqual(s.audio.defaults, [:], "null defaults decode as none")
        XCTAssertTrue(s.hardwareLoading)
        XCTAssertEqual(s.actions.map(\.id), ["dock-marker"])
        XCTAssertEqual(s.actions.first?.state, "Ready")
        XCTAssertEqual(s.shortcuts.count, 7)
        XCTAssertEqual(s.shortcuts.first { $0.id == "scenes" }?.kind, "shortcut")
        XCTAssertEqual(s.shortcuts.first { $0.id == "marker" }?.kind, "app")
        XCTAssertFalse(s.allowPower)
        XCTAssertEqual(s.equalizer?.available, false)
        XCTAssertEqual(s.equalizer?.freqs.count, 10)
        XCTAssertEqual(s.equalizer?.limit, 12)
        XCTAssertEqual(s.micsToUnmute, 0)
    }

    func testWindowsState() throws {
        let s = try JSONDecoder().decode(DeckSnapshot.self, from: Fixture.data("synthetic/deck/controls-state-windows.json"))
        XCTAssertEqual(s.platform, "windows")
        XCTAssertEqual(s.audio.devices.count, 4)
        let speakers = try XCTUnwrap(s.audio.devices.first)
        XCTAssertTrue(speakers.isDefault)
        XCTAssertEqual(speakers.channelVolumes, [42, 38])
        XCTAssertEqual(s.audio.sessions.first?.id, "application:Spotify")
        XCTAssertEqual(s.audio.defaults["output:2"], s.audio.devices[1].id)
        XCTAssertEqual(s.media.first?.repeatMode, "None")
        XCTAssertEqual(s.media.first?.duration, 241_000)
        XCTAssertEqual(s.monitors.map(\.brightness), [60, nil])
        XCTAssertEqual(s.powerPlans.first?.state, "Active")
        XCTAssertEqual(s.profiles.count, 2)
        XCTAssertTrue(s.allowPower)
        XCTAssertEqual(s.micsToUnmute, 1)
        XCTAssertEqual(s.sleep, [DeckSleepTimer(id: "Spotify.exe", at: 1_796_722_000_000)])
        XCTAssertEqual(s.actions.first { $0.kind == "radio" }?.rev, "3")
    }

    func testLinuxFullStateAndMacOS() throws {
        let linux = try JSONDecoder().decode(DeckSnapshot.self, from: Fixture.data("synthetic/deck/controls-state-linux-full.json"))
        XCTAssertEqual(linux.equalizer?.gains[1], 1.5)
        XCTAssertTrue(linux.equalizer?.enabled == true)
        XCTAssertEqual(linux.media.first?.repeatMode, "Track")
        let mac = try JSONDecoder().decode(DeckSnapshot.self, from: Fixture.data("synthetic/deck/controls-state-macos.json"))
        XCTAssertEqual(mac.audio.devices.map(\.id), ["default"])
        XCTAssertTrue(DeckRules.onlyOnWindows(mac, os: "macos"))
        XCTAssertFalse(DeckRules.onlyOnWindows(linux, os: "linux"))
    }

    func testMalformedPartsDoNotCostTheWholeState() throws {
        let json = #"""
        {"platform":"windows","audio":{"available":true,"devices":[{"id":"a","name":"A","direction":"output","volume":"40"},
         "junk",{"id":7,"direction":"input","default":true,"volume":12.6}],"sessions":null,"defaults":{"output:0":"a"}},
         "media":"nope","actions":[{"id":"x","name":"X","kind":"task"},null],"micsToUnmute":"2","sleep":[{"id":"p","at":"5"}]}
        """#
        let s = try JSONDecoder().decode(DeckSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(s.audio.devices.map(\.id), ["a", "7"])
        XCTAssertEqual(s.audio.devices.map(\.volume), [40, 13])
        XCTAssertEqual(s.audio.sessions, [])
        XCTAssertEqual(s.media, [])
        XCTAssertEqual(s.actions.map(\.id), ["x"])
        XCTAssertEqual(s.micsToUnmute, 2)
        XCTAssertEqual(s.sleep.first?.at, 5)
    }

    func testLevelsAndResults() throws {
        let levels = try JSONDecoder().decode(DeckLevels.self, from: Fixture.data("synthetic/deck/controls-levels-windows.json"))
        XCTAssertEqual(levels.sessions["application:Spotify"], 0.25)
        let empty = try JSONDecoder().decode(DeckLevels.self, from: Fixture.data("stock-0.10.19/deck/controls-levels-empty.json"))
        XCTAssertEqual(empty, DeckLevels())
        let refused = try JSONDecoder().decode(DeckResult.self, from: Fixture.data("stock-0.10.19/deck/command-power-arm-refused.json"))
        XCTAssertEqual(refused, DeckResult(ok: false, error: "Enable power controls in desktop settings"))
        let ok = try JSONDecoder().decode(DeckResult.self, from: Fixture.data("stock-0.10.19/deck/command-action-200.json"))
        XCTAssertTrue(ok.ok)
        let mics = try JSONDecoder().decode(DeckResult.self, from: Data(#"{"ok":false,"error":"x","mics":"muted","camera":"not-connected"}"#.utf8))
        XCTAssertEqual(DeckRules.micsCameraText(mics), "Microphones muted · Camera not turned off: OBS is not connected")
    }

    func testToggleAndCycleStatesInAgentState() throws {
        let json = #"{"ts":1,"toggles":{"lamp":true,"mute":false,"bad":"yes"},"cycles":{"scenes":"scene-a","bad":3}}"#
        let state = try AgentStateDecoder.decode(AgentState.self, from: Data(json.utf8))
        XCTAssertEqual(state.toggles, ["lamp": true, "mute": false])
        XCTAssertEqual(state.cycles, ["scenes": "scene-a"])
        let plain = try AgentStateDecoder.decode(AgentState.self, from: Fixture.data("stock-0.10.19/state-200.json"))
        XCTAssertEqual(plain.toggles, [:])
        XCTAssertEqual(plain.cycles, [:])
    }
}

// MARK: - Routes

final class DeckRouteTests: XCTestCase {
    func testCommandPaths() {
        XCTAssertEqual(DeckCommand.device(id: "{0.0.0}.{a b}", volume: 40).path,
                       "/api/controls/command/device?id=%7B0.0.0%7D.%7Ba%20b%7D&value=40")
        XCTAssertEqual(DeckCommand.device(id: "d", muted: true).path, "/api/controls/command/device?id=d&muted=true")
        XCTAssertEqual(DeckCommand.device(id: "d", volume: 30, channel: .right).path,
                       "/api/controls/command/device?id=d&op=right&value=30")
        XCTAssertEqual(DeckCommand.session(id: "application:Google Chrome", muted: false).path,
                       "/api/controls/command/session?id=application%3AGoogle%20Chrome&muted=false")
        XCTAssertEqual(DeckCommand.defaultDevice(id: "x", role: "communications").path,
                       "/api/controls/command/default?id=x&op=communications")
        XCTAssertEqual(DeckCommand.media(player: "Spotify.exe", op: "seek", value: 83000).path,
                       "/api/controls/command/media?id=Spotify.exe&op=seek&value=83000")
        XCTAssertEqual(DeckCommand.pttBegin(device: "mic").path, "/api/controls/command/ptt?id=mic&op=begin")
        XCTAssertEqual(DeckCommand.pttRenew(lease: "L1").path, "/api/controls/command/ptt?op=renew&lease=L1")
        XCTAssertEqual(DeckCommand.pttEnd(lease: "L1").path, "/api/controls/command/ptt?op=end&lease=L1")
        XCTAssertEqual(DeckCommand.powerArm(action: .shutdown).path, "/api/controls/command/power-arm?id=shutdown")
        XCTAssertEqual(DeckCommand.power(action: .sleep, nonce: "n0").path, "/api/controls/command/power?id=sleep&lease=n0")
        XCTAssertEqual(DeckCommand.action(id: "shortcut:marker", op: "focus").path,
                       "/api/controls/command/action?id=shortcut%3Amarker&op=focus")
        XCTAssertEqual(DeckCommand.action(id: "a&op=stop").path, "/api/controls/command/action?id=a%26op%3Dstop",
                       "an id never adds a parameter")
        XCTAssertEqual(DeckCommand.soundStop(id: nil).path, "/api/controls/command/sound-stop")
        XCTAssertEqual(DeckCommand.duck(on: true, level: 25).path, "/api/controls/command/duck?op=on&value=25")
        XCTAssertEqual(DeckCommand.sleep(player: "p", minutes: 30).path, "/api/controls/command/sleep?id=p&value=30")
        XCTAssertEqual(DeckCommand.desktop(step: -3).path, "/api/controls/command/desktop?value=-1")
        XCTAssertEqual(DeckCommand.equalizerBand(index: 3, tenthsDB: -15).path,
                       "/api/controls/command/equalizer?op=band&id=3&value=-15")
        XCTAssertEqual(DeckCommand.micsCameraOff.path, "/api/controls/command/mics-camera-off")
        XCTAssertEqual(DeckCommand.monitorOff.path, "/api/controls/command/monitor-off")
    }

    func testShortcutRunPaths() {
        XCTAssertEqual(ShortcutRun.tap(id: "marker").path, "/api/run/marker")
        XCTAssertEqual(ShortcutRun.hold(id: "marker").path, "/api/run/marker?hold=true")
        XCTAssertEqual(ShortcutRun.tap(id: "a/b?c").path, "/api/run/a%2Fb%3Fc")
        XCTAssertEqual(ShortcutRun.value(id: "level", value: 7).path, "/api/run/level?value=7")
        XCTAssertEqual(ShortcutRun.value(id: "level", value: 0.1 + 0.2).path, "/api/run/level?value=0.3")
        XCTAssertEqual(ShortcutRun.value(id: "level", value: -2.5).path, "/api/run/level?value=-2.5")
    }
}

// MARK: - Client: one host, sent once

@MainActor
final class DeckClientTests: XCTestCase {
    func testRefusalCarriesTheAgentsReason() async throws {
        let host = FakeDeckHost()
        host.answer = { _ in try Fixture.data("stock-0.10.19/deck/command-ptt-begin-refused.json") }
        let client = DeckClient(host: host)
        do {
            try await client.send(.pttBegin(device: "x"))
            XCTFail("refused")
        } catch let DeckError.refused(reason, _) {
            XCTAssertEqual(reason, "Microphone is unavailable")
        }
    }

    func testShortcutRunStatuses() async throws {
        let host = FakeDeckHost()
        let client = DeckClient(host: host)
        for (status, expected) in [(400, ShortcutRunError.refused), (429, .tooFast), (500, .failed), (403, .status(403))] {
            host.answer = { _ in throw HostCommandError.refused(status: status) }
            do {
                try await client.run(.value(id: "level", value: 70))
                XCTFail("status \(status)")
            } catch let error as ShortcutRunError {
                XCTAssertEqual(error, expected)
            }
        }
        host.answer = { _ in throw HostCommandError.noAnswer }
        do { try await client.run(.tap(id: "marker")); XCTFail() } catch let error as ShortcutRunError {
            XCTAssertEqual(error, .unknownOutcome)
        }
        XCTAssertEqual(host.posts.count, 5, "each run sent once")
    }

    /// Two paired computers: a control on A's page reaches A only, and a POST that got no answer is not sent again,
    /// neither to A's other address nor anywhere else.
    func testCommandsReachOnlyTheirHostAndAreNeverRetried() async throws {
        let pinA = String(repeating: "a", count: 64), pinB = String(repeating: "b", count: 64)
        let factory = FakeTransportFactory { _ in { _ in (200, Data(#"{"ok":true}"#.utf8)) } }
        let a = HostConnection(credentials: credentials(name: "A", fingerprint: pinA, hosts: ["10.0.0.1", "10.0.0.2"]),
                               makeTransport: factory.factory, identity: .test)
        let b = HostConnection(credentials: credentials(name: "B", fingerprint: pinB, hosts: ["10.0.1.1"]),
                               makeTransport: factory.factory, identity: .test)
        let transportA = try XCTUnwrap(factory.transports.first { $0.pin == pinA })
        let transportB = try XCTUnwrap(factory.transports.first { $0.pin == pinB })
        let clientA = DeckClient(host: a)

        try await clientA.send(.action(id: "shortcut:marker"))
        try await clientA.run(.tap(id: "marker"))
        XCTAssertEqual(transportA.sentRequests.map { $0.httpMethod }, ["POST", "POST"])
        XCTAssertEqual(transportA.sentRequests.map { $0.url?.host }, ["10.0.0.1", "10.0.0.1"])
        XCTAssertEqual(transportB.sentRequests.count, 0, "nothing reaches the other computer")
        XCTAssertEqual(clientA.hostID, a.id)

        transportA.setHandler { _ in throw TransportError.timedOut }
        do {
            try await clientA.send(.powerArm(action: .sleep))
            XCTFail("no answer")
        } catch let error as DeckError {
            XCTAssertEqual(error, .unknownOutcome)
        }
        let arms = transportA.sentRequests.filter { $0.url?.path == "/api/controls/command/power-arm" }
        XCTAssertEqual(arms.count, 1, "sent once, not tried on the second address")
        XCTAssertEqual(transportB.sentRequests.count, 0)
        XCTAssertNil(arms.first?.value(forHTTPHeaderField: "Origin"))
        XCTAssertEqual(arms.first?.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
    }

    func testReadsTryTheNextAddressAndDecode() async throws {
        let pin = String(repeating: "e", count: 64)
        let state = try Fixture.data("synthetic/deck/controls-state-windows.json")
        let factory = FakeTransportFactory { _ in { request in
            if request.url?.host == "10.0.0.1" { throw TransportError.cannotConnect }
            return (200, state)
        } }
        let a = HostConnection(credentials: credentials(fingerprint: pin, hosts: ["10.0.0.1", "10.0.0.2"]),
                               makeTransport: factory.factory, identity: .test)
        let snapshot = try await DeckClient(host: a).state(levels: true)
        XCTAssertEqual(snapshot.platform, "windows")
        let reads = factory.transports[0].sentRequests
        XCTAssertEqual(reads.map { $0.url?.host }, ["10.0.0.1", "10.0.0.2"])
        XCTAssertEqual(reads.last?.url?.query, "levels=true")
        XCTAssertEqual(reads.last?.httpMethod, "GET")
    }

    func testFeedsAreKeptPerHost() {
        let a = FakeDeckHost(id: HostID(String(repeating: "1", count: 64)))
        let b = FakeDeckHost(id: HostID(String(repeating: "2", count: 64)))
        let feedA = DeckFeed.for(a)
        XCTAssertTrue(DeckFeed.for(a) === feedA)
        XCTAssertFalse(DeckFeed.for(b) === feedA)
        XCTAssertTrue(DeckFeed.for(b).client.host === b)
        let again = FakeDeckHost(id: a.id)
        XCTAssertFalse(DeckFeed.for(again) === feedA, "a host paired again gets its own feed")
    }

    func testFeedReadsWhileWatchedAndAgainAfterACommand() async throws {
        let host = FakeDeckHost()
        let state = try Fixture.data("synthetic/deck/controls-state-windows.json")
        let levels = try Fixture.data("synthetic/deck/controls-levels-windows.json")
        host.readAnswer = { path in (200, path.contains("levels") && !path.contains("state") ? levels : state) }
        let sleeper = ManualSleeper()
        let feed = DeckFeed(client: DeckClient(host: host), sleep: sleeper.sleep)
        let token = feed.watch(levels: false)
        await waitUntil("first read") { feed.snapshot != nil }
        XCTAssertEqual(host.reads, ["/api/controls/state"])
        try await feed.client.send(.lock)
        await waitUntil("read after the command") { feed.stateReads == 2 }
        XCTAssertEqual(host.posts, ["/api/controls/command/lock"])

        let meters = feed.watch(levels: true)
        await waitUntil("levels") { feed.peaks["s:application:Spotify"] == 0.25 }
        XCTAssertTrue(host.reads.contains("/api/controls/state?levels=true"))
        let speakers = try XCTUnwrap(feed.snapshot?.audio.devices.first)
        XCTAssertEqual(feed.peak(device: speakers), 0.5)
        feed.unwatch(meters)
        feed.unwatch(token)
        XCTAssertFalse(feed.isWatched)
        let count = host.reads.count
        sleeper.fire()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(host.reads.count, count, "no reads once nobody watches")
    }
}

// MARK: - Push-to-talk leases

@MainActor
final class PushToTalkTests: XCTestCase {
    private func host() -> FakeDeckHost {
        let host = FakeDeckHost()
        host.answer = { path in
            if path.contains("op=begin") { return result(#"{"ok":true,"lease":"L1"}"#) }
            return result(#"{"ok":true}"#)
        }
        return host
    }

    func testHoldRenewsEverySecondAndReleaseEndsOnce() async {
        let host = host()
        let sleeper = ManualSleeper()
        let ptt = PushToTalkController(client: DeckClient(host: host), sleep: sleeper.sleep)
        ptt.press(device: "mic-1")
        await waitUntil("talking") { ptt.phase == .talking }
        XCTAssertEqual(host.posts, ["/api/controls/command/ptt?id=mic-1&op=begin"])
        await waitUntil("renew timer") { sleeper.pending == 1 }
        XCTAssertEqual(sleeper.asked, [1])
        sleeper.fire()
        await waitUntil("renewed") { host.posts(containing: "op=renew").count == 1 }
        await waitUntil("next renew timer") { sleeper.pending == 1 }
        sleeper.fire()
        await waitUntil("renewed twice") { host.posts(containing: "op=renew").count == 2 }
        XCTAssertEqual(host.posts(containing: "op=renew").first, "/api/controls/command/ptt?op=renew&lease=L1")

        ptt.release()
        XCTAssertEqual(ptt.phase, .idle)
        await waitUntil("ended") { host.posts(containing: "op=end").count == 1 }
        XCTAssertEqual(host.posts.last, "/api/controls/command/ptt?op=end&lease=L1")
        sleeper.fire()
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(host.posts(containing: "op=renew").count, 2, "no renewal after the release")
        ptt.release()
        try? await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertEqual(host.posts(containing: "op=end").count, 1, "ended once")
    }

    /// A widget removed right after the release still ends the lease (the controller is gone, the end is not).
    func testReleaseEndsTheLeaseEvenWhenTheWidgetIsGone() async {
        let host = host()
        let sleeper = ManualSleeper()
        defer { sleeper.fire() } // lets the cancelled renewal wait finish
        var ptt: PushToTalkController? = PushToTalkController(client: DeckClient(host: host), sleep: sleeper.sleep)
        ptt?.press(device: "mic-1")
        await waitUntil("talking") { ptt?.phase == .talking }
        await waitUntil("renew timer") { sleeper.pending == 1 }
        weak var gone = ptt
        ptt?.release()
        ptt = nil
        XCTAssertNil(gone, "nothing keeps the controller alive after the widget is gone")
        await waitUntil("ended") { host.posts(containing: "op=end&lease=L1").count == 1 }
    }

    /// Letting go (or the app going to the background) before the lease arrives ends the lease as soon as it does.
    func testReleaseBeforeTheLeaseArrivesEndsIt() async {
        let host = host()
        host.hold("op=begin")
        let sleeper = ManualSleeper()
        let ptt = PushToTalkController(client: DeckClient(host: host), sleep: sleeper.sleep)
        ptt.press(device: "mic-1")
        await waitUntil("begin on its way") { host.waiting("op=begin") == 1 }
        ptt.release()
        XCTAssertEqual(ptt.phase, .opening)
        host.open("op=begin")
        await waitUntil("ended") { host.posts(containing: "op=end&lease=L1").count == 1 }
        await waitUntil("idle") { ptt.phase == .idle }
        XCTAssertEqual(host.posts(containing: "op=renew"), [])
        XCTAssertEqual(sleeper.pending, 0, "never started renewing")
    }

    func testRefusedRenewalEndsTheHold() async {
        let host = host()
        let sleeper = ManualSleeper()
        let ptt = PushToTalkController(client: DeckClient(host: host), sleep: sleeper.sleep)
        ptt.press(device: "mic-1")
        await waitUntil("talking") { ptt.phase == .talking }
        host.answer = { path in path.contains("renew") ? result(#"{"ok":false,"error":"This control is unavailable on the selected device"}"#) : result(#"{"ok":true}"#) }
        await waitUntil("renew timer") { sleeper.pending == 1 }
        sleeper.fire()
        await waitUntil("idle") { ptt.phase == .idle }
        XCTAssertNotNil(ptt.message)
        await waitUntil("ended") { host.posts(containing: "op=end").count == 1 }
    }

    func testRefusedBeginShowsTheReasonAndSendsNothingMore() async throws {
        let host = FakeDeckHost()
        host.answer = { _ in try Fixture.data("stock-0.10.19/deck/command-ptt-begin-refused.json") }
        let ptt = PushToTalkController(client: DeckClient(host: host), sleep: ManualSleeper().sleep)
        ptt.press(device: "x")
        await waitUntil("refused") { ptt.message != nil }
        XCTAssertEqual(ptt.message, "Microphone is unavailable")
        XCTAssertEqual(ptt.phase, .idle)
        ptt.release()
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertEqual(host.posts.count, 1)
    }

    func testUnknownBeginIsNotSentAgain() async throws {
        let host = FakeDeckHost()
        host.answer = { _ in throw HostCommandError.noAnswer }
        let ptt = PushToTalkController(client: DeckClient(host: host), sleep: ManualSleeper().sleep)
        ptt.press(device: "x")
        await waitUntil("failed") { ptt.message != nil }
        XCTAssertEqual(host.posts.count, 1)
    }
}

// MARK: - Power arm then confirm

@MainActor
final class PowerConfirmTests: XCTestCase {
    private func host() -> FakeDeckHost {
        let host = FakeDeckHost()
        host.answer = { path in
            path.contains("power-arm") ? result(#"{"ok":true,"lease":"N1"}"#) : result(#"{"ok":true}"#)
        }
        return host
    }

    func testHeldThroughTheDelayConfirmsWithTheNonce() async {
        let host = host()
        let sleeper = ManualSleeper()
        let power = PowerConfirmController(action: .restart, client: DeckClient(host: host), sleep: sleeper.sleep)
        power.press()
        await waitUntil("holding") { if case .holding = power.phase { return true }; return false }
        XCTAssertEqual(host.posts, ["/api/controls/command/power-arm?id=restart"])
        XCTAssertEqual(sleeper.asked, [PowerConfirmController.standardDelay])
        XCTAssertTrue(PowerConfirmController.window.contains(PowerConfirmController.standardDelay),
                      "confirmed inside the agent's 1.5–6 s window")
        sleeper.fire()
        await waitUntil("confirmed") { power.succeeded }
        XCTAssertEqual(host.posts.last, "/api/controls/command/power?id=restart&lease=N1")
        XCTAssertEqual(power.phase, .idle)
    }

    func testReleasedBeforeTheDelaySendsNoPowerCommand() async throws {
        let host = host()
        let sleeper = ManualSleeper()
        let power = PowerConfirmController(action: .shutdown, client: DeckClient(host: host), sleep: sleeper.sleep)
        power.press()
        await waitUntil("holding") { if case .holding = power.phase { return true }; return false }
        power.release()
        XCTAssertEqual(power.phase, .idle)
        sleeper.fire()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(host.posts, ["/api/controls/command/power-arm?id=shutdown"])
        XCTAssertFalse(power.succeeded)
    }

    func testReleasedWhileArmingSendsNoPowerCommand() async throws {
        let host = host()
        host.hold("power-arm")
        let sleeper = ManualSleeper()
        let power = PowerConfirmController(action: .sleep, client: DeckClient(host: host), sleep: sleeper.sleep)
        power.press()
        await waitUntil("arming") { host.waiting("power-arm") == 1 }
        power.release()
        host.open("power-arm")
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(sleeper.pending, 0)
        XCTAssertEqual(host.posts(containing: "command/power?"), [])
    }

    func testRefusedArmShowsTheAgentsReason() async throws {
        let host = FakeDeckHost()
        host.answer = { _ in try Fixture.data("stock-0.10.19/deck/command-power-arm-refused.json") }
        let power = PowerConfirmController(action: .sleep, client: DeckClient(host: host), sleep: ManualSleeper().sleep)
        power.press()
        await waitUntil("refused") { power.message != nil }
        XCTAssertEqual(power.message, "Enable power controls in desktop settings")
        XCTAssertEqual(host.posts.count, 1)
    }
}

// MARK: - Widget rules

final class DeckRuleTests: XCTestCase {
    private func windows() throws -> DeckSnapshot {
        try JSONDecoder().decode(DeckSnapshot.self, from: Fixture.data("synthetic/deck/controls-state-windows.json"))
    }

    private func options(_ json: String) throws -> DeckOptions {
        DeckOptions(try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)))
    }

    func testEveryOwnedTypeHasAKind() {
        let owned = WidgetCatalog.types(of: .s6).map(\.type)
        XCTAssertEqual(owned.count, 51)
        for type in owned where type != "shortcuts" && type != "button" {
            XCTAssertNotNil(DeckWidgetKind.forType(type), type)
        }
        XCTAssertNil(DeckWidgetKind.forType("playlists"), "S10")
    }

    func testActionGroups() throws {
        let s = try windows()
        let dock = DeckRules.actionItems(type: "app-dock", kinds: DeckWidgetKind.actionGroups["app-dock"]!, snapshot: s, options: try options("{}"))
        XCTAssertEqual(dock.map(\.id), ["dock-code", "shortcut:terminal", "shortcut:mute"])
        XCTAssertEqual(DeckRules.actionCommand(type: "app-dock", item: dock[0]), .action(id: "dock-code", op: "focus"))
        let focus = DeckRules.actionItems(type: "focus-profile", kinds: ["focus", "macro"], snapshot: s, options: try options("{}"))
        XCTAssertEqual(focus.map(\.id), ["macro-standup", "focus-deep", "shortcut:standup", "profile-meeting", "profile-music"])
        XCTAssertEqual(DeckRules.actionCommand(type: "focus-profile", item: focus[3]), .profile(id: "profile-meeting"))
        let picked = DeckRules.actionItems(type: "hotkeys", kinds: ["keys"], snapshot: s, options: try options(#"{"ids":["shortcut:copy-keys"]}"#))
        XCTAssertEqual(picked.map(\.id), ["shortcut:copy-keys"])
        let radio = DeckRules.actionItems(type: "radio", kinds: ["radio"], snapshot: s, options: try options("{}"))
        XCTAssertEqual(DeckRules.actionCommand(type: "radio", item: radio[0]), .action(id: "radio-jazz", op: "toggle"))
        let servers = DeckRules.actionItems(type: "dev-servers", kinds: ["server"], snapshot: s, options: try options("{}"))
        XCTAssertEqual(DeckRules.stopCommand(type: "dev-servers", item: servers[0]), .action(id: "server-web", op: "stop"))
        XCTAssertEqual(DeckRules.stopCommand(type: "soundboard", item: servers[0]), .soundStop(id: "server-web"))
        XCTAssertNil(DeckRules.stopCommand(type: "task-runner", item: servers[0]))
        XCTAssertEqual(DeckRules.mixerItems(s, options: try options("{}")).map(\.kind), ["mixer", "mixer-mute"])
    }

    func testAudioContent() throws {
        let s = try windows()
        guard case let .rows(apps) = DeckRules.audioContent(.apps, snapshot: s, options: try options("{}"), os: "windows") else { return XCTFail() }
        XCTAssertEqual(apps.map(\.name), ["Spotify", "Discord", "Google Chrome"])
        XCTAssertEqual(apps[0].setVolume(130), .session(id: "application:Spotify", volume: 100))
        XCTAssertEqual(apps[2].toggleMute, .session(id: "application:Google Chrome", muted: false))
        guard case let .rows(app) = DeckRules.audioContent(.app, snapshot: s, options: try options(#"{"application":"chrome"}"#), os: nil) else { return XCTFail() }
        XCTAssertEqual(app.map(\.name), ["Google Chrome"])
        XCTAssertEqual(DeckRules.audioContent(.app, snapshot: s, options: try options(#"{"application":"obs"}"#), os: nil),
                       .message("Start the selected application and play audio."))
        guard case let .rows(mic) = DeckRules.audioContent(.microphone, snapshot: s, options: try options("{}"), os: nil) else { return XCTFail() }
        XCTAssertEqual(mic.map(\.name), ["Microphone (USB Audio)"], "the default microphone")
        guard case let .rows(balance) = DeckRules.audioContent(.balance, snapshot: s, options: try options("{}"), os: nil) else { return XCTFail() }
        XCTAssertEqual(balance.map(\.name), ["Speakers (Realtek(R) Audio)"])
        guard case let .rows(outputs) = DeckRules.audioContent(.output, snapshot: s, options: try options("{}"), os: nil) else { return XCTFail() }
        XCTAssertEqual(outputs.count, 2)

        let mac = try JSONDecoder().decode(DeckSnapshot.self, from: Fixture.data("synthetic/deck/controls-state-macos.json"))
        XCTAssertEqual(DeckRules.audioContent(.apps, snapshot: mac, options: try options("{}"), os: "macos"),
                       .message("Per-app volume is only on Windows for now."))
        XCTAssertEqual(DeckRules.audioContent(.microphone, snapshot: mac, options: try options("{}"), os: "macos"),
                       .message("Microphone control is only on Windows for now."))
        let stock = try JSONDecoder().decode(DeckSnapshot.self, from: Fixture.data("stock-0.10.19/deck/controls-state-linux.json"))
        XCTAssertEqual(DeckRules.audioContent(.output, snapshot: stock, options: try options("{}"), os: "linux"),
                       .message("Audio backend is unavailable"))
        XCTAssertEqual(DeckRules.pushToTalkUnavailable(stock, options: try options("{}"), os: "linux"), "Audio backend is unavailable")
        XCTAssertEqual(DeckRules.pushToTalkDevice(s, options: try options("{}")), s.audio.devices[2].id)
        XCTAssertNil(DeckRules.pushToTalkUnavailable(s, options: try options("{}"), os: "windows"))
    }

    func testChoosers() throws {
        let s = try windows()
        XCTAssertEqual(DeckRules.chooserLabels("Speakers (Realtek(R) Audio) = Desk\nHeadphones (USB Audio)=Cans\nnope\n = x"),
                       ["Speakers (Realtek(R) Audio)": "Desk", "Headphones (USB Audio)": "Cans"])
        XCTAssertEqual(DeckRules.chooserLabels("a = b = c"), ["a = b": "c"], "the last spaced separator splits")
        let opts = try options(#"{"role":"communications","labels":"Headphones (USB Audio) = Cans"}"#)
        guard case let .entries(outputs) = DeckRules.chooserContent(.output, snapshot: s, options: opts, os: "windows", storedPlayer: nil) else { return XCTFail() }
        XCTAssertEqual(outputs.map(\.label), ["Speakers (Realtek(R) Audio)", "Cans"])
        XCTAssertEqual(outputs.map(\.selected), [false, true], "the communications default")
        XCTAssertEqual(DeckRules.chooserCommand(.output, entry: outputs[0].id, options: opts), .defaultDevice(id: outputs[0].id, role: "communications"))
        let picked = try options(#"{"devices":["missing"]}"#)
        XCTAssertEqual(DeckRules.chooserContent(.input, snapshot: s, options: picked, os: nil, storedPlayer: nil),
                       .message("None of the picked devices is connected."))
        guard case let .entries(players) = DeckRules.chooserContent(.media, snapshot: s, options: try options("{}"), os: nil, storedPlayer: "Chrome") else { return XCTFail() }
        XCTAssertEqual(players.map(\.selected), [false, true])
        XCTAssertNil(DeckRules.chooserCommand(.media, entry: "Chrome", options: try options("{}")))
        guard case let .entries(plans) = DeckRules.chooserContent(.plans, snapshot: s, options: try options("{}"), os: nil, storedPlayer: nil) else { return XCTFail() }
        XCTAssertEqual(plans.map(\.selected), [true, false])
        XCTAssertEqual(DeckRules.chooserCommand(.plans, entry: plans[1].id, options: try options("{}")), .powerPlan(id: plans[1].id))
    }

    func testMediaRules() throws {
        let s = try windows()
        XCTAssertEqual(DeckRules.selectedPlayer(s, options: try options("{}"), stored: nil)?.id, "Spotify.exe")
        XCTAssertEqual(DeckRules.selectedPlayer(s, options: try options("{}"), stored: "Chrome")?.id, "Chrome")
        XCTAssertEqual(DeckRules.selectedPlayer(s, options: try options("{}"), stored: "gone")?.id, "Spotify.exe")
        XCTAssertNil(DeckRules.selectedPlayer(s, options: try options(#"{"player":"vlc"}"#), stored: "Chrome"), "a pinned player that is not running")
        XCTAssertEqual([DeckRules.nextRepeat("None"), DeckRules.nextRepeat("Track"), DeckRules.nextRepeat("List")], [1, 2, 0])
        XCTAssertEqual(DeckRules.sleepMinutesLeft(s, player: "Spotify.exe", now: 1_796_722_000_000 - 90_000), 2)
        XCTAssertNil(DeckRules.sleepMinutesLeft(s, player: "Chrome", now: 0))
    }

    func testPowerButtons() throws {
        XCTAssertEqual(DeckRules.powerActions(options: try options("{}")), [.sleep, .restart, .shutdown])
        XCTAssertEqual(DeckRules.powerActions(options: try options(#"{"showRestart":false,"showHibernate":true}"#)), [.sleep, .shutdown, .hibernate])
    }

    func testMetersAndSmallRules() {
        XCTAssertEqual(DeckRules.meterLevel(0), 0)
        XCTAssertEqual(DeckRules.meterLevel(1), 1)
        XCTAssertEqual(DeckRules.meterLevel(0.1), 2.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(DeckRules.meterLevel(0.0001), 0, accuracy: 1e-9)
        var hold = DeckRules.PeakHold()
        hold.update(level: 0.8, now: 0)
        hold.update(level: 0.2, now: 1)
        XCTAssertEqual(hold.shown, 0.8, "held")
        hold.update(level: 0.2, now: 2.5)
        XCTAssertEqual(hold.shown, 0.3, accuracy: 1e-9, "falling half the scale a second after 1.5 s")
        hold.update(level: 0.5, now: 2.6)
        XCTAssertEqual(hold.shown, 0.5)
        XCTAssertEqual(DeckRules.radioInitials("Jazz Radio (FR)"), "JR")
        XCTAssertEqual(DeckRules.radioInitials("kexp"), "KE")
        XCTAssertEqual(DeckRules.radioInitials(""), "FM")
        XCTAssertEqual(DeckRules.halfSteps(1.5), 3)
        XCTAssertEqual(DeckRules.tenths(halfSteps: -3), -15)
        XCTAssertEqual([DeckRules.gainText(halfSteps: 3), DeckRules.gainText(halfSteps: -4), DeckRules.gainText(halfSteps: 0)], ["+1.5", "-2", "0"])
        XCTAssertEqual([DeckRules.frequencyText(31), DeckRules.frequencyText(1000), DeckRules.frequencyText(16000)], ["31", "1k", "16k"])
        XCTAssertEqual(DeckRules.micsOnText(DeckResult(ok: true, mics: "unmuted")), "Microphones unmuted")
    }
}

// MARK: - Shortcut keys

final class ShortcutKeyTests: XCTestCase {
    func testKeysFromTheStockConfig() throws {
        let config = try JSONDecoder().decode(AgentConfig.self, from: Fixture.data("stock-0.10.19/state/config.json"))
        let keys = ShortcutKeys.all(in: config.config)
        XCTAssertEqual(keys.first?.id, "terminal")
        XCTAssertEqual(keys.first?.label, "Terminal")
        XCTAssertEqual(keys.first?.iconRev, -336_556_028)
        XCTAssertFalse(keys.first?.hold ?? true)
        XCTAssertNotNil(keys.first?.rgb)
    }

    func testGridButtonTogglesAndCycles() throws {
        let json = #"""
        {"shortcuts":[{"id":"marker","label":"Write marker","icon":"📝","color":"#2f80ed","hold":true},
          {"id":"lamp","label":"Lamp","toggle":true,"iconSize":"huge"},
          {"id":"scene-a","label":"Scene A"},{"id":"scenes","label":"","cycle":true},{"label":"no id"}]}
        """#
        let config = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
        let all = ShortcutKeys.all(in: config)
        XCTAssertEqual(all.map(\.id), ["marker", "lamp", "scene-a", "scenes"])
        XCTAssertNil(all[1].iconSize, "only m, l and max")
        XCTAssertEqual(all[3].spokenName, "scenes")
        let ids = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"ids":["scenes","gone","marker"],"columns":12}"#.utf8))
        XCTAssertEqual(ShortcutKeys.gridKeys(options: ids, all: all).map(\.id), ["scenes", "marker"])
        XCTAssertEqual(ShortcutKeys.columns(options: ids, keyCount: 2), 2)
        XCTAssertEqual(ShortcutKeys.columns(options: .null, keyCount: 9), 4)
        XCTAssertEqual(ShortcutKeys.buttonKey(options: .null, all: all)?.id, "marker")
        XCTAssertEqual(ShortcutKeys.buttonKey(options: .object(["id": .string("lamp")]), all: all)?.id, "lamp")
        XCTAssertTrue(ShortcutKeys.isOn(all[1], toggles: ["lamp": true]))
        XCTAssertFalse(ShortcutKeys.isOn(all[0], toggles: ["marker": true]), "only toggle keys light up")
        XCTAssertEqual(ShortcutKeys.face(of: all[3], cycles: ["scenes": "scene-a"], all: all).id, "scene-a")
        XCTAssertEqual(ShortcutKeys.face(of: all[3], cycles: [:], all: all).id, "scenes")
        XCTAssertEqual(ShortcutKeys.face(of: all[3], cycles: ["scenes": "unknown"], all: all).id, "scenes")
    }
}

// MARK: - Value keys

@MainActor
final class ShortcutValueRunnerTests: XCTestCase {
    final class Clock: @unchecked Sendable {
        var now: TimeInterval = 100
    }

    func testNewestValueWinsAndTooFastIsTriedOnceMore() async throws {
        let host = FakeDeckHost()
        host.hold("value=")
        let clock = Clock()
        let sleeper = ManualSleeper()
        let runner = ShortcutValueRunner(client: DeckClient(host: host), clock: { clock.now }, sleep: sleeper.sleep)
        runner.send(1, to: "level")
        await waitUntil("first out") { host.waiting("value=") == 1 }
        runner.send(2, to: "level")
        runner.send(3, to: "level")
        host.open("value=")
        await waitUntil("gap timer") { sleeper.pending == 1 }
        XCTAssertEqual(host.posts, ["/api/run/level?value=1"])
        clock.now += 0.3
        host.answer = { _ in throw HostCommandError.refused(status: 429) }
        sleeper.fire()
        await waitUntil("newest sent") { host.posts.count == 2 }
        XCTAssertEqual(host.posts.last, "/api/run/level?value=3", "2 was replaced before it went out")
        await waitUntil("retry wait") { sleeper.pending == 1 }
        XCTAssertEqual(sleeper.asked.last, 1)
        var problems: [ShortcutRunError] = []
        runner.onProblem = { _, error in problems.append(error) }
        clock.now += 1
        sleeper.fire()
        await waitUntil("tried once more") { host.posts.count == 3 }
        XCTAssertEqual(host.posts.last, "/api/run/level?value=3")
        await waitUntil("reported") { problems == [.tooFast] }
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertEqual(host.posts.count, 3, "not a third time")
    }
}

// MARK: - Listen, meeting timer

final class DeckListenAndTimerTests: XCTestCase {
    func testDecodes16BitAndFloatPackets() throws {
        var pcm = Data()
        for v: Int16 in [16384, -16384, 0, 32767] { withUnsafeBytes(of: v.littleEndian) { pcm.append(contentsOf: $0) } }
        let packet = ListenPacket(rate: 48000, channels: 2, bits: 16, encoding: "Pcm", data: pcm.base64EncodedString())
        let samples = try XCTUnwrap(try packet.decode())
        XCTAssertEqual(samples[0], [0.5, 0])
        XCTAssertEqual(samples[1][0], -0.5)
        var floats = Data()
        for v: Float in [0.25, -1] { withUnsafeBytes(of: v.bitPattern.littleEndian) { floats.append(contentsOf: $0) } }
        let f = ListenPacket(rate: 48000, channels: 1, bits: 32, encoding: "IeeeFloat", data: floats.base64EncodedString())
        XCTAssertEqual(try f.decode(), [[0.25, -1]])
        XCTAssertNil(try ListenPacket(rate: 48000, channels: 2, bits: 16, encoding: "Pcm", data: nil).decode(), "silence")
        XCTAssertThrowsError(try ListenPacket(rate: 48000, channels: 2, bits: 24, encoding: "Pcm", data: pcm.base64EncodedString()).decode())

        var reader = ListenLineReader()
        let line = #"{"rate":48000,"channels":1,"bits":16,"encoding":"Pcm","data":null}"#
        XCTAssertEqual(try reader.append(Data((line + "\n" + line.prefix(10)).utf8)).count, 1)
        XCTAssertEqual(try reader.append(Data((line.dropFirst(10) + "\r\n").utf8)).count, 1)
        XCTAssertThrowsError(try reader.append(Data("not json\n".utf8)))
        XCTAssertEqual(ListenError.from(status: 403), .notAllowed)
    }

    func testMeetingTimer() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var timer = MeetingTimerState()
        timer = timer.toggled(at: t0)
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.elapsed(at: t0.addingTimeInterval(65)), 65)
        timer = timer.toggled(at: t0.addingTimeInterval(65))
        XCTAssertEqual(timer.elapsed(at: t0.addingTimeInterval(500)), 65, "paused")
        XCTAssertEqual(MeetingTimerState.format(65), "1:05")
        XCTAssertEqual(MeetingTimerState.format(3723), "1:02:03")
        let key = WidgetKey(hostID: HostID(String(repeating: "f", count: 64)), pageID: "deck", widgetID: "timer")
        XCTAssertEqual(MeetingTimerState.storageKey(widget: key, options: .null), "meeting-timer/deck/timer")
        XCTAssertEqual(MeetingTimerState.storageKey(widget: key, options: .object(["timerId": .string("standup")])), "meeting-timer/standup")
        XCTAssertEqual(MeetingTimerState.limit(options: .null), 1800)
    }
}
