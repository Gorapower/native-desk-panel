import Foundation
import XCTest
@testable import DeskPanelKit

private let pinA = String(repeating: "a", count: 64)
private let pinB = String(repeating: "b", count: 64)
private let pinC = String(repeating: "c", count: 64)
private let idA = HostID(pinA)
private let idB = HostID(pinB)
private let idC = HostID(pinC)

/// The All Computers overview (P2): each card's summary, the per-host phone-side settings, and targeted actions.
@MainActor
final class OverviewSummaryTests: XCTestCase {
    func testMetricsComeFromTheHostsOwnSnapshot() {
        let pc = PCSnapshot(cpu: 42, cpuTemp: 61, ramUsedGb: 12, ramTotalGb: 32,
                            gpus: [GPUInfo(name: "GPU", util: 77, temp: 70)], netDownBps: 2_000, netUpBps: 300,
                            disks: [DiskInfo(name: "/", usedGb: 50, totalGb: 100), DiskInfo(name: "/data", usedGb: 900, totalGb: 1_000)],
                            uptimeSec: 3_600)
        let metrics = HostOverview.Metrics(pc)
        XCTAssertEqual(metrics.cpu, 42)
        XCTAssertEqual(metrics.memoryFraction, 0.375)
        XCTAssertEqual(metrics.gpu, 77)
        XCTAssertEqual(metrics.temperature, 70, "the hottest of CPU and GPU")
        XCTAssertEqual(metrics.disk?.name, "/data", "the fullest disk")
        XCTAssertEqual(metrics.diskFraction, 0.9)
        XCTAssertTrue(OverviewMetric.allCases.allSatisfy(metrics.has))

        let bare = HostOverview.Metrics(PCSnapshot(cpu: 5))
        XCTAssertEqual(OverviewMetric.allCases.filter(bare.has), [.cpu], "a computer without a GPU gets no GPU tile")
        XCTAssertEqual(OverviewMetric.allCases.filter(HostOverview.Metrics(nil).has), [])
    }

    func testSessionsThatNeedTheUser() throws {
        let work = try AgentStateDecoder.decode(JSONValue.self, from: Data("""
        {"sessions":[
          {"id":"a","tool":"claude","project":"api","status":"waiting","since":5,"startedAt":1},
          {"id":"b","tool":"codex","project":"web","status":"busy","since":4,"startedAt":1},
          {"id":"c","tool":"claude","project":"cli","status":"waiting","since":9,"startedAt":1},
          {"id":"d","tool":"claude","project":"ops","status":"failed","since":3,"startedAt":1}
        ]}
        """.utf8))
        let sessions = HostOverview.Sessions(work)
        XCTAssertTrue(sessions.available)
        XCTAssertEqual(sessions.waiting.map(\.id), ["c", "a"], "waiting ones, newest first")
        XCTAssertEqual(sessions.running, 1)
        XCTAssertEqual(sessions.failed, 1)
        XCTAssertFalse(HostOverview.Sessions(nil).available)

        let overview = HostOverview(id: idA, name: "A", phase: .online, promptsWaiting: 2, sessions: sessions)
        XCTAssertEqual(overview.attentionCount, 4)
    }

    func testStaleOfflineAndRefusedShowTheirTimeAndTakeNoActions() {
        let cases: [(HostPhase, Bool, Bool)] = [
            (.online, false, true), (.stale, true, true), (.offline, true, false),
            (.unauthorized, true, false), (.connecting, false, false),
        ]
        for (phase, stale, accepts) in cases {
            let overview = HostOverview(id: idA, name: "A", phase: phase, updatedAt: Date())
            XCTAssertEqual(overview.isStale, stale, "\(phase)")
            XCTAssertEqual(overview.acceptsActions, accepts, "\(phase)")
        }
    }

    func testAConnectionsOverviewIsItsOwnAndAgesWhenItStopsUpdating() async throws {
        let clock = TestClock()
        let down = LockedFlag()
        let factory = FakeTransportFactory { pin in
            { request in
                if pin == pinA, down.value { throw TransportError.cannotConnect }
                guard request.url?.path == "/api/state" else { return (404, Data()) }
                return (200, stateJSON(seq: Int64(clock.now.timeIntervalSince1970), cpu: pin == pinA ? 11 : 88))
            }
        }
        let registry = HostRegistry(store: InMemoryCredentialStore(), makeTransport: factory.factory, identity: .test,
                                    policy: RetryPolicy(streamEnabled: false), now: clock.closure,
                                    sleep: { _ in try await Task.sleep(nanoseconds: 3_600_000_000_000) })
        let a = try registry.add(credentials(name: "Studio", fingerprint: pinA))
        let b = try registry.add(credentials(name: "Mac", fingerprint: pinB, hosts: ["192.168.1.30"]))
        await a.pollOnce(); await b.pollOnce()
        let fresh = clock.now
        XCTAssertEqual(a.overview(at: clock.now).metrics.cpu, 11)
        XCTAssertEqual(b.overview(at: clock.now).metrics.cpu, 88)
        XCTAssertEqual(a.overview(at: clock.now).route, .network("192.168.1.20"))
        XCTAssertEqual(b.overview(at: clock.now).route, .network("192.168.1.30"))

        down.set(true)
        for _ in 0..<3 {
            clock.advance(5)
            await a.pollOnce(); await b.pollOnce()
        }
        let staleA = a.overview(at: clock.now)
        XCTAssertEqual(staleA.phase, .offline)
        XCTAssertTrue(staleA.isStale)
        XCTAssertEqual(staleA.updatedAt, fresh, "the card shows when its data last changed")
        XCTAssertEqual(staleA.metrics.cpu, 11, "the last numbers stay, marked stale")
        let liveB = b.overview(at: clock.now)
        XCTAssertEqual(liveB.phase, .online, "the other computer keeps updating")
        XCTAssertEqual(liveB.updatedAt, clock.now)
    }
}

@MainActor
final class OverviewSettingsTests: XCTestCase {
    private let keys = [PanelShortcut(id: "lamp", label: "Lamp"), PanelShortcut(id: "mute", label: "Mute"),
                        PanelShortcut(id: "scene", label: "Scene")]

    func testNoFavoritesUntilTheUserPicksThem() {
        var settings = OverviewHostSettings()
        XCTAssertEqual(settings.favoriteKeys(in: keys), [], "a computer's shortcuts are never offered on their own")
        settings.toggleFavorite("scene")
        settings.toggleFavorite("lamp")
        XCTAssertEqual(settings.favoriteKeys(in: keys).map(\.id), ["scene", "lamp"], "in the order they were added")
        settings.toggleFavorite("scene")
        XCTAssertEqual(settings.favorites, ["lamp"])
        settings.toggleFavorite("gone")
        XCTAssertEqual(settings.favoriteKeys(in: keys).map(\.id), ["lamp"], "a shortcut the computer dropped is not shown")
    }

    func testFavoritesTheComputerDroppedDoNotKeepSlots() {
        var settings = OverviewHostSettings(favorites: (0..<OverviewHostSettings.maxFavorites).map { "gone\($0)" })
        XCTAssertFalse(settings.toggleFavorite("lamp"), "without the offered list the six stale ids fill the list")
        XCTAssertTrue(settings.toggleFavorite("lamp", offered: keys.map(\.id)))
        XCTAssertEqual(settings.favorites, ["lamp"], "ids the computer no longer offers are dropped on the next edit")
    }

    func testAtMostSixFavorites() {
        var settings = OverviewHostSettings()
        for i in 0..<OverviewHostSettings.maxFavorites { XCTAssertTrue(settings.toggleFavorite("k\(i)")) }
        XCTAssertFalse(settings.toggleFavorite("one-more"))
        XCTAssertEqual(settings.favorites.count, OverviewHostSettings.maxFavorites)
    }

    func testMetricTilesKeepTheirOrder() {
        var settings = OverviewHostSettings(metrics: [.memory])
        settings.toggleMetric(.uptime)
        settings.toggleMetric(.cpu)
        XCTAssertEqual(settings.metrics, [.cpu, .memory, .uptime])
        settings.toggleMetric(.memory)
        XCTAssertEqual(settings.metrics, [.cpu, .uptime])
    }

    func testDecodingIsForgiving() throws {
        let decoded = try JSONDecoder().decode(OverviewHostSettings.self, from: Data(#"{"metrics":["cpu","future","disk"]}"#.utf8))
        XCTAssertEqual(decoded.metrics, [.cpu, .disk])
        XCTAssertEqual(decoded.favorites, [])
        XCTAssertFalse(decoded.hidden)
        XCTAssertNil(decoded.position)
        XCTAssertEqual(try JSONDecoder().decode(OverviewHostSettings.self, from: Data("{}".utf8)), OverviewHostSettings())
    }

    func testSettingsArePerHostAndGoWithAForgottenHost() throws {
        let backend = InMemoryHostLocalState()
        let factory = FakeTransportFactory { _ in { _ in (200, stateJSON(seq: 1)) } }
        let registry = HostRegistry(store: InMemoryCredentialStore(), makeTransport: factory.factory, identity: .test,
                                    localState: backend)
        let a = try registry.add(credentials(name: "A", fingerprint: pinA))
        let b = try registry.add(credentials(name: "B", fingerprint: pinB))
        var settings = a.localStore.overviewSettings
        settings.toggleFavorite("lamp")
        a.localStore.overviewSettings = settings
        XCTAssertEqual(a.localStore.overviewSettings.favorites, ["lamp"])
        XCTAssertEqual(b.localStore.overviewSettings.favorites, [], "B's favorites are its own")
        XCTAssertNotNil(backend.load(idA)[OverviewHostSettings.storeKey])
        XCTAssertNil(backend.load(idB)[OverviewHostSettings.storeKey])

        try registry.remove(idA)
        XCTAssertNil(backend.load(idA)[OverviewHostSettings.storeKey])
        let again = try registry.add(credentials(name: "A", fingerprint: pinA))
        XCTAssertEqual(again.localStore.overviewSettings, OverviewHostSettings(), "pairing again starts clean")
    }

    func testCardOrderHiddenCardsAndMoves() throws {
        let hosts: [(id: HostID, settings: OverviewHostSettings)] = [
            (idA, OverviewHostSettings()), (idB, OverviewHostSettings()), (idC, OverviewHostSettings()),
        ]
        XCTAssertEqual(OverviewArrangement.order(hosts), [idA, idB, idC], "pairing order by default")
        let moved = OverviewArrangement.move(idC, by: -1, in: hosts)
        XCTAssertEqual(moved, [idA: 0, idC: 1, idB: 2])
        XCTAssertEqual(OverviewArrangement.move(idA, by: -1, in: hosts), [:], "the first card cannot move earlier")

        var hidden = hosts
        hidden[0].settings.hidden = true
        XCTAssertEqual(OverviewArrangement.order(hidden), [idB, idC])
        XCTAssertEqual(OverviewArrangement.move(idA, by: 1, in: hidden), [:], "a hidden card does not move")

        let factory = FakeTransportFactory { _ in { _ in (200, stateJSON(seq: 1)) } }
        let registry = HostRegistry(store: InMemoryCredentialStore(), makeTransport: factory.factory, identity: .test)
        try registry.add(credentials(name: "A", fingerprint: pinA))
        try registry.add(credentials(name: "B", fingerprint: pinB))
        try registry.add(credentials(name: "C", fingerprint: pinC))
        registry.moveInOverview(idB, by: 1)
        XCTAssertEqual(registry.overviewOrder, [idA, idC, idB])
        XCTAssertEqual(registry.connection(for: idB)?.localStore.overviewSettings.position, 2,
                       "each host keeps its own place in its own store")
        let c = try XCTUnwrap(registry.connection(for: idC))
        var settings = c.localStore.overviewSettings
        settings.hidden = true
        c.localStore.overviewSettings = settings
        XCTAssertEqual(registry.overviewOrder, [idA, idB])
        XCTAssertEqual(registry.overviewHidden, [idC])
    }

    func testTheOverviewFollowsALanguageOnlyWhenEveryComputerAsksForIt() {
        XCTAssertEqual(Localization.commonLanguage(["de", "de"]), "de")
        XCTAssertNil(Localization.commonLanguage(["de", "fr"]))
        XCTAssertNil(Localization.commonLanguage(["de", nil]))
        XCTAssertNil(Localization.commonLanguage([]))
    }
}

/// A host that records what it is sent; its phase is set by the test.
@MainActor
private final class RecordingHost: TargetedHost {
    nonisolated let id: HostID
    let displayName: String
    var currentPhase: HostPhase = .online
    var answer: Result<Int, HostCommandError> = .success(200)
    private(set) var sent: [String] = []
    private(set) var reads: [String] = []
    /// Holds the answer until the test lets it go.
    var gate: CheckedContinuation<Void, Never>?
    var holds = false

    init(id: HostID, name: String) {
        self.id = id
        displayName = name
    }

    func phase(at date: Date) -> HostPhase { currentPhase }

    func sendCommand(_ path: String) async throws -> Data {
        sent.append(path)
        if holds {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                MainActor.assumeIsolated { self.gate = continuation }
            }
        }
        switch answer {
        case let .success(status) where status == 200: return Data(#"{"ok":true}"#.utf8)
        case let .success(status): throw HostCommandError.refused(status: status)
        case let .failure(error): throw error
        }
    }

    func deckRead(_ path: String) async throws -> (status: Int, body: Data) {
        reads.append(path)
        return (200, Data("{}".utf8))
    }
}

@MainActor
final class TargetedActionTests: XCTestCase {
    func testAnActionRunsOnceOnItsOwnComputerAndSaysWhere() async {
        let studio = RecordingHost(id: idA, name: "Studio PC")
        let mac = RecordingHost(id: idB, name: "Mac Studio")
        let runner = TargetedActionRunner(host: studio)
        let result = await runner.run(TargetedAction(hostID: idA, shortcutID: "lamp"))
        XCTAssertEqual(result, .ran)
        XCTAssertEqual(studio.sent, ["/api/run/lamp"])
        XCTAssertEqual(mac.sent, [])
        XCTAssertEqual(runner.feedback["lamp"]?.message, "Done on Studio PC")
        XCTAssertFalse(runner.feedback["lamp"]!.isError)
    }

    func testEachComputerKeepsOneRunnerThatDoesNotKeepItAlive() throws {
        let factory = FakeTransportFactory { _ in { _ in (200, stateJSON(seq: 1)) } }
        let registry = HostRegistry(store: InMemoryCredentialStore(), makeTransport: factory.factory, identity: .test)
        var a: HostConnection? = try registry.add(credentials(name: "A", fingerprint: pinA))
        let b = try registry.add(credentials(name: "B", fingerprint: pinB))
        XCTAssertTrue(a!.actions === a!.actions, "a card drawn again finds the same runner and its action still out")
        XCTAssertFalse(a!.actions === b.actions)
        XCTAssertEqual(a!.actions.hostID, idA)
        weak var gone = a
        try registry.remove(idA)
        a = nil
        XCTAssertNil(gone, "the runner holds its host weakly")
    }

    func testAnActionForAnotherComputerIsNeverSent() async {
        let studio = RecordingHost(id: idA, name: "Studio PC")
        let runner = TargetedActionRunner(host: studio)
        let result = await runner.run(TargetedAction(hostID: idB, shortcutID: "lamp"))
        XCTAssertEqual(result, .notSent(.wrongComputer))
        XCTAssertEqual(studio.sent, [])
    }

    func testAnOfflineConnectingOrRefusingComputerGetsNothingAndSaysSo() async {
        let studio = RecordingHost(id: idA, name: "Studio PC")
        let runner = TargetedActionRunner(host: studio)
        for (phase, reason) in [(HostPhase.offline, TargetedActionResult.NotSentReason.offline),
                                (.connecting, .offline), (.unauthorized, .unauthorized)] {
            studio.currentPhase = phase
            let result = await runner.run(TargetedAction(hostID: idA, shortcutID: "lamp"))
            XCTAssertEqual(result, .notSent(reason), "\(phase)")
            XCTAssertTrue(runner.feedback["lamp"]!.isError)
            XCTAssertTrue(runner.feedback["lamp"]!.message.contains("Studio PC"), "the failure names the computer")
        }
        XCTAssertEqual(studio.sent, [], "nothing is sent to a computer that does not answer")
        XCTAssertEqual(runner.feedback["lamp"]?.message, "Studio PC refuses this phone. Nothing was sent; pair it again.")
        studio.currentPhase = .offline
        await runner.run(TargetedAction(hostID: idA, shortcutID: "lamp"))
        XCTAssertEqual(runner.feedback["lamp"]?.message, "Studio PC is not answering. Nothing was sent.")
    }

    func testAStaleComputerStillGetsTheAction() async {
        let studio = RecordingHost(id: idA, name: "Studio PC")
        studio.currentPhase = .stale
        let result = await TargetedActionRunner(host: studio).run(TargetedAction(hostID: idA, shortcutID: "lamp"))
        XCTAssertEqual(result, .ran)
        XCTAssertEqual(studio.sent.count, 1)
    }

    func testNoAnswerIsReportedAndNotRetried() async {
        let studio = RecordingHost(id: idA, name: "Studio PC")
        studio.answer = .failure(.noAnswer)
        let runner = TargetedActionRunner(host: studio)
        let result = await runner.run(TargetedAction(hostID: idA, shortcutID: "lamp"))
        XCTAssertEqual(result, .noAnswer)
        XCTAssertEqual(studio.sent, ["/api/run/lamp"], "sent once")
        XCTAssertEqual(runner.feedback["lamp"]?.message, "No answer from Studio PC. It may still have run there.")
    }

    func testARefusalKeepsTheAgentsReasonForThatComputer() async {
        let studio = RecordingHost(id: idA, name: "Studio PC")
        studio.answer = .success(500)
        let runner = TargetedActionRunner(host: studio)
        let result = await runner.run(TargetedAction(hostID: idA, shortcutID: "lamp"))
        XCTAssertEqual(result, .refused(.failed))
        XCTAssertEqual(runner.feedback["lamp"]?.message,
                       "Studio PC: The shortcut failed. The computer's agent log has the details.")
    }

    func testASecondTapWhileTheFirstIsOutSendsNothing() async {
        let studio = RecordingHost(id: idA, name: "Studio PC")
        studio.holds = true
        let runner = TargetedActionRunner(host: studio)
        let first = Task { await runner.run(TargetedAction(hostID: idA, shortcutID: "lamp")) }
        await waitUntil("first out") { studio.gate != nil }
        let second = await runner.run(TargetedAction(hostID: idA, shortcutID: "lamp"))
        XCTAssertEqual(second, .notSent(.busy))
        studio.gate?.resume()
        let firstResult = await first.value
        XCTAssertEqual(firstResult, .ran)
        XCTAssertEqual(studio.sent.count, 1)
    }

    func testFeedbackFades() async {
        let clock = TestClock()
        let studio = RecordingHost(id: idA, name: "Studio PC")
        let runner = TargetedActionRunner(host: studio, now: clock.closure)
        await runner.run(TargetedAction(hostID: idA, shortcutID: "lamp"))
        XCTAssertNotNil(runner.visibleFeedback(for: "lamp", at: clock.now))
        XCTAssertNil(runner.visibleFeedback(for: "lamp", at: clock.now.addingTimeInterval(TargetedActionRunner.doneShownFor)))
        studio.currentPhase = .offline
        await runner.run(TargetedAction(hostID: idA, shortcutID: "lamp"))
        XCTAssertNotNil(runner.visibleFeedback(for: "lamp", at: clock.now.addingTimeInterval(10)), "a failure stays longer")
    }
}

/// Two real connections live at once: each keeps its own credentials, transport, stream, refresh, cable and health,
/// and an action reaches only the computer it names.
@MainActor
final class SimultaneousHostsTests: XCTestCase {
    let fast = RetryPolicy(pollInterval: 0.05, initialBackoff: 0.1, maxBackoff: 0.2, streamLiveWindow: 0.4,
                           streamReopenDelay: 0.05, streamInitialBackoff: 0.1, streamMaxBackoff: 0.2,
                           refreshIntervals: [.config: 60, .approvals: 60, .quotas: 60, .work: 60],
                           streamingWorkInterval: 0.3)
    var pumps: [Task<Void, Never>] = []

    override func tearDown() async throws {
        pumps.forEach { $0.cancel() }
        pumps = []
    }

    /// Two computers with their own agent, transport and cable.
    private func twoHosts() throws -> (registry: HostRegistry, a: HostConnection, b: HostConnection,
                                       agents: [String: ScriptedAgent], transports: [String: FakeTransport],
                                       cables: FakeCableFactory) {
        let agents = [pinA: ScriptedAgent(), pinB: ScriptedAgent()]
        let transports = [pinA: FakeTransport(pin: pinA, handler: { try agents[pinA]!.handle($0) },
                                              streamHandler: { try agents[pinA]!.openStream($0) }),
                          pinB: FakeTransport(pin: pinB, handler: { try agents[pinB]!.handle($0) },
                                              streamHandler: { try agents[pinB]!.openStream($0) })]
        let cables = FakeCableFactory()
        let registry = HostRegistry(store: InMemoryCredentialStore(), makeTransport: { pin, _ in transports[pin]! },
                                    makeCableLink: cables.factory, identity: .test, policy: fast)
        let a = try registry.add(credentials(name: "Studio PC", fingerprint: pinA, hosts: ["192.168.1.20", "100.64.0.20"],
                                             token: "FIXTURE-TOKEN-studio"))
        let b = try registry.add(credentials(name: "Mac Studio", fingerprint: pinB, hosts: ["192.168.1.30"],
                                             token: "FIXTURE-TOKEN-mac"))
        return (registry, a, b, agents, transports, cables)
    }

    func testBothStreamRefreshAndRouteOnTheirOwn() async throws {
        let (registry, a, b, agents, transports, cables) = try twoHosts()
        let streamA = ScriptedStream(), streamB = ScriptedStream()
        agents[pinA]!.queue(streamA)
        agents[pinB]!.queue(streamB)
        registry.setActive(true)
        pumps = [agents[pinA]!.pump(streamA), agents[pinB]!.pump(streamB)]
        await waitUntil("both streaming") { a.isStreaming(at: Date()) && b.isStreaming(at: Date()) }

        // The 30-second work refresh beside a live stream (here 0.3 s) runs for each host on its own.
        let workA = transports[pinA]!.sent("/api/work").count, workB = transports[pinB]!.sent("/api/work").count
        await waitUntil("work read again on both", timeout: 3) {
            transports[pinA]!.sent("/api/work").count >= workA + 2 && transports[pinB]!.sent("/api/work").count >= workB + 2
        }

        // A's cable comes up: A's requests take it, B's stay on B's Wi-Fi address.
        cables.links[0].plug(50_010)
        await waitUntil("A on the cable") { a.activeRoute == .cable }
        let countB = transports[pinB]!.sentRequests.count
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(b.activeRoute, .network("192.168.1.30"))
        XCTAssertFalse(b.isCableConnected)
        XCTAssertTrue(transports[pinB]!.sentRequests.dropFirst(countB).allSatisfy { $0.url?.host == "192.168.1.30" })

        // A's stream breaks: B keeps streaming and stays online.
        streamA.breakConnection()
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(b.isStreaming(at: Date()))
        XCTAssertEqual(b.phase(at: Date()), .online)

        // Every request each transport carried was for its own computer: its own key, its own addresses.
        for request in transports[pinA]!.sentRequests + transports[pinA]!.streamRequests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer FIXTURE-TOKEN-studio")
            XCTAssertTrue(["192.168.1.20", "100.64.0.20", "127.0.0.1"].contains(request.url?.host ?? ""))
            XCTAssertNil(request.value(forHTTPHeaderField: "Origin"))
        }
        for request in transports[pinB]!.sentRequests + transports[pinB]!.streamRequests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer FIXTURE-TOKEN-mac")
            XCTAssertEqual(request.url?.host, "192.168.1.30")
        }
        registry.setActive(false)
    }

    func testOneOfflineTheOtherKeepsUpdatingAndActionsReachOnlyTheirComputer() async throws {
        var polling = fast
        polling.streamEnabled = false
        let clock = TestClock()
        let down = LockedFlag()
        let factory = FakeTransportFactory { pin in
            { request in
                if pin == pinA, down.value { throw TransportError.cannotConnect }
                if request.httpMethod == "POST" { return (200, Data(#"{"ok":true}"#.utf8)) }
                return request.url?.path == "/api/state" ? (200, stateJSON(seq: Int64(clock.now.timeIntervalSince1970)))
                    : (404, Data())
            }
        }
        let registry = HostRegistry(store: InMemoryCredentialStore(), makeTransport: factory.factory, identity: .test,
                                    policy: polling, now: clock.closure,
                                    sleep: { _ in try await Task.sleep(nanoseconds: 3_600_000_000_000) })
        let a = try registry.add(credentials(name: "Studio PC", fingerprint: pinA, hosts: ["192.168.1.20", "100.64.0.20"]))
        let b = try registry.add(credentials(name: "Mac Studio", fingerprint: pinB, hosts: ["192.168.1.30"]))
        let transportA = try XCTUnwrap(factory.transports.first { $0.pin == pinA })
        let transportB = try XCTUnwrap(factory.transports.first { $0.pin == pinB })
        let runA = TargetedActionRunner(host: a, now: clock.closure)
        let runB = TargetedActionRunner(host: b, now: clock.closure)
        let posts = { (t: FakeTransport) in t.sentRequests.filter { $0.httpMethod == "POST" }.compactMap(\.url?.path) }

        await a.pollOnce(); await b.pollOnce()
        // 2: one safe action per computer arrives only at that computer.
        let ranA = await runA.run(TargetedAction(hostID: a.id, shortcutID: "lamp"))
        let ranB = await runB.run(TargetedAction(hostID: b.id, shortcutID: "scene"))
        XCTAssertEqual(ranA, .ran)
        XCTAssertEqual(ranB, .ran)
        XCTAssertEqual(posts(transportA), ["/api/run/lamp"])
        XCTAssertEqual(posts(transportB), ["/api/run/scene"])

        // 3: A goes offline; B keeps updating and takes its own actions.
        down.set(true)
        for _ in 0..<4 {
            clock.advance(5)
            await a.pollOnce(); await b.pollOnce()
        }
        XCTAssertEqual(a.phase(at: clock.now), .offline)
        XCTAssertEqual(b.phase(at: clock.now), .online)
        XCTAssertEqual(b.overview(at: clock.now).updatedAt, clock.now, "B's data is current")
        let offlineA = await runA.run(TargetedAction(hostID: a.id, shortcutID: "lamp"))
        XCTAssertEqual(offlineA, .notSent(.offline))
        XCTAssertEqual(runA.feedback["lamp"]?.message, "Studio PC is not answering. Nothing was sent.")
        let stillB = await runB.run(TargetedAction(hostID: b.id, shortcutID: "scene"))
        XCTAssertEqual(stillB, .ran)
        XCTAssertEqual(posts(transportA), ["/api/run/lamp"], "nothing more reached A")
        XCTAssertEqual(posts(transportB), ["/api/run/scene", "/api/run/scene"], "A's action did not go to B")

        // A computer that looks online but does not answer the command: one POST to one address, not retried there,
        // on its other address or anywhere else.
        down.set(false)
        clock.advance(1)
        await a.pollOnce()
        XCTAssertEqual(a.phase(at: clock.now), .online)
        down.set(true)
        let lost = await runA.run(TargetedAction(hostID: a.id, shortcutID: "lamp"))
        XCTAssertEqual(lost, .noAnswer)
        XCTAssertEqual(posts(transportA), ["/api/run/lamp", "/api/run/lamp"])
        XCTAssertEqual(transportA.sentRequests.filter { $0.httpMethod == "POST" }.last?.url?.host, "192.168.1.20")
        XCTAssertEqual(posts(transportB), ["/api/run/scene", "/api/run/scene"])

        // A reconnects and takes its actions again.
        down.set(false)
        clock.advance(1)
        await a.pollOnce()
        XCTAssertEqual(a.phase(at: clock.now), .online)
        let back = await runA.run(TargetedAction(hostID: a.id, shortcutID: "lamp"))
        XCTAssertEqual(back, .ran)
        XCTAssertEqual(posts(transportA).count, 3)
        XCTAssertEqual(posts(transportB).count, 2)
    }

    func testTheOverviewNeverFailsOverAndASingleComputerWindowStillDoes() async throws {
        // The overview has no picker: each card stays bound to its computer. A window showing one computer keeps the
        // phase 1 failover rules (its own `HostPicker`), independent of the overview.
        let clock = TestClock()
        let down = LockedFlag()
        let factory = FakeTransportFactory { pin in
            { _ in
                if pin == pinA, down.value { throw TransportError.cannotConnect }
                return (200, stateJSON(seq: Int64(clock.now.timeIntervalSince1970)))
            }
        }
        let registry = HostRegistry(store: InMemoryCredentialStore(), makeTransport: factory.factory, identity: .test,
                                    policy: RetryPolicy(streamEnabled: false), now: clock.closure,
                                    sleep: { _ in try await Task.sleep(nanoseconds: 3_600_000_000_000) })
        let a = try registry.add(credentials(name: "A", fingerprint: pinA, pairedAt: Date(timeIntervalSince1970: 1)))
        let b = try registry.add(credentials(name: "B", fingerprint: pinB, hosts: ["192.168.1.30"], pairedAt: Date(timeIntervalSince1970: 2)))
        let overviewWindow = HostPicker()          // All Computers: nothing picked
        let singleWindow = HostPicker(pick: idA)   // another window showing A alone
        await a.pollOnce(); await b.pollOnce()
        down.set(true)
        for _ in 0..<4 {
            clock.advance(10)
            await a.pollOnce(); await b.pollOnce()
            overviewWindow.update(in: registry, at: clock.now)
            singleWindow.update(in: registry, at: clock.now)
        }
        XCTAssertNil(overviewWindow.shown, "the overview shows every card; nothing is substituted")
        XCTAssertEqual(registry.overviewOrder, [idA, idB], "A's card stays, offline")
        XCTAssertEqual(a.overview(at: clock.now).phase, .offline)
        XCTAssertEqual(singleWindow.shown, idB, "phase 1 failover in a single-computer window is unchanged")
        XCTAssertEqual(singleWindow.pick, idA)
    }
}
