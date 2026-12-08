import XCTest
@testable import DeskPanelKit

final class RetryPolicyTests: XCTestCase {
    func testStandardMatchesTheStockPanel() {
        let policy = RetryPolicy.standard
        XCTAssertEqual((0...5).map { policy.delay(afterConsecutiveFailures: $0) }, [1, 2, 4, 8, 10, 10])
        XCTAssertEqual((0...6).map { policy.streamDelay(afterConsecutiveFailures: $0) }, [0.3, 2, 4, 8, 16, 30, 30])
        XCTAssertEqual(policy.streamLiveWindow, 3)
        XCTAssertEqual(policy.refreshIntervals[.config], 60)
    }

    func testBacksOffExponentiallyUpToTheCap() {
        let policy = RetryPolicy(pollInterval: 2, initialBackoff: 1, maxBackoff: 30)
        XCTAssertEqual((0...7).map { policy.delay(afterConsecutiveFailures: $0) }, [2, 1, 2, 4, 8, 16, 30, 30])
        XCTAssertEqual(policy.delay(afterConsecutiveFailures: 10_000), 30)
    }
}

final class HostHealthTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000)
    let thresholds = HealthThresholds(staleAfter: 6, offlineAfter: 20, offlineAfterFailures: 3)

    func testConnectingUntilFirstAnswer() {
        var health = HostHealth(startedAt: t0)
        XCTAssertEqual(health.phase(at: t0.addingTimeInterval(1), thresholds: thresholds), .connecting)
        health.consecutiveFailures = 2
        XCTAssertEqual(health.phase(at: t0.addingTimeInterval(5), thresholds: thresholds), .connecting)
        health.consecutiveFailures = 3
        XCTAssertEqual(health.phase(at: t0.addingTimeInterval(5), thresholds: thresholds), .offline)
        XCTAssertEqual(HostHealth(startedAt: t0).phase(at: t0.addingTimeInterval(21), thresholds: thresholds), .offline,
                       "a request that hangs still turns offline")
    }

    func testOnlineStaleOffline() {
        let health = HostHealth(startedAt: t0, lastSuccessAt: t0, lastFreshSampleAt: t0)
        XCTAssertEqual(health.phase(at: t0.addingTimeInterval(2), thresholds: thresholds), .online)
        XCTAssertEqual(health.phase(at: t0.addingTimeInterval(6), thresholds: thresholds), .online)
        XCTAssertEqual(health.phase(at: t0.addingTimeInterval(7), thresholds: thresholds), .stale)
        XCTAssertEqual(health.phase(at: t0.addingTimeInterval(21), thresholds: thresholds), .offline)
    }

    func testAgentAnsweringWithAnOldSampleIsStale() {
        let health = HostHealth(startedAt: t0, lastSuccessAt: t0.addingTimeInterval(10), lastFreshSampleAt: t0)
        XCTAssertEqual(health.phase(at: t0.addingTimeInterval(10), thresholds: thresholds), .stale)
    }

    func testAFailureAfterSuccessIsStaleThenOffline() {
        var health = HostHealth(startedAt: t0, lastSuccessAt: t0, lastFreshSampleAt: t0, consecutiveFailures: 1)
        XCTAssertEqual(health.phase(at: t0.addingTimeInterval(1), thresholds: thresholds), .stale)
        health.consecutiveFailures = 3
        XCTAssertEqual(health.phase(at: t0.addingTimeInterval(1), thresholds: thresholds), .offline)
    }

    func testUnauthorizedWins() {
        let health = HostHealth(startedAt: t0, lastSuccessAt: t0, lastFreshSampleAt: t0, consecutiveFailures: 1, unauthorized: true)
        XCTAssertEqual(health.phase(at: t0, thresholds: thresholds), .unauthorized)
    }
}

final class MetricsHistoryTests: XCTestCase {
    func testKeepsTheWindowInOrder() {
        var history = MetricsHistory(window: 10, capacity: 100)
        let t0 = Date(timeIntervalSince1970: 0)
        for i in 0..<20 { history.append(MetricPoint(date: t0.addingTimeInterval(Double(i)), cpu: Double(i))) }
        XCTAssertEqual(history.points.first?.cpu, 9)
        XCTAssertEqual(history.points.last?.cpu, 19)
        history.append(MetricPoint(date: t0.addingTimeInterval(5), cpu: 99))
        XCTAssertEqual(history.points.last?.cpu, 19, "out-of-order points are dropped")
    }

    func testCapacity() {
        var history = MetricsHistory(window: 1_000, capacity: 3)
        for i in 0..<5 { history.append(MetricPoint(date: Date(timeIntervalSince1970: Double(i)), cpu: Double(i))) }
        XCTAssertEqual(history.points.map(\.cpu), [2, 3, 4])
    }

    func testPointFromSnapshot() {
        let pc = PCSnapshot(cpu: 50, ramUsedGb: 4, ramTotalGb: 16, gpus: [GPUInfo(name: "a", util: 10), GPUInfo(name: "b", util: 70)], netDownBps: 1, netUpBps: 2)
        let point = MetricPoint(date: Date(timeIntervalSince1970: 0), snapshot: pc)
        XCTAssertEqual(point.cpu, 50)
        XCTAssertEqual(point.gpu, 10, "the first GPU, the one the first GPU card shows")
        XCTAssertEqual(point.memory, 25)
        XCTAssertEqual(point.netDownBps, 1)
    }
}

@MainActor
final class HostConnectionTests: XCTestCase {
    let noSleep: @Sendable (TimeInterval) async throws -> Void = { _ in try await Task.sleep(nanoseconds: 50_000_000) }

    func makeConnection(_ creds: HostCredentials = credentials(), clock: TestClock, handler: @escaping FakeTransport.Handler) -> (HostConnection, FakeTransportFactory) {
        let factory = FakeTransportFactory { _ in handler }
        let connection = HostConnection(credentials: creds, makeTransport: factory.factory, identity: .test,
                                        now: clock.closure, sleep: noSleep)
        return (connection, factory)
    }

    func testOnlineWithFreshSamplesThenStaleWhenSeqStops() async {
        let clock = TestClock()
        let seq = Counter()
        let (connection, factory) = makeConnection(clock: clock) { _ in (200, stateJSON(seq: seq.value)) }
        XCTAssertEqual(factory.transports.first?.pin, Fixture.stockFingerprint)

        seq.value = 1
        let delay = await connection.pollOnce()
        XCTAssertEqual(delay, RetryPolicy.standard.pollInterval)
        XCTAssertEqual(connection.phase(at: clock.now), .online)
        XCTAssertEqual(connection.state?.pc?.seq, 1)
        XCTAssertEqual(connection.history.points.count, 1)
        XCTAssertEqual(connection.activeAddress, "192.168.1.20")

        clock.advance(2); seq.value = 2
        await connection.pollOnce()
        XCTAssertEqual(connection.history.points.count, 2)

        // The agent keeps answering, but with the same sample: stale after `staleAfter`.
        for _ in 0..<4 { clock.advance(2); await connection.pollOnce() }
        XCTAssertEqual(connection.history.points.count, 2, "a repeated sample is not charted twice")
        XCTAssertEqual(connection.phase(at: clock.now), .stale)

        clock.advance(2); seq.value = 3
        await connection.pollOnce()
        XCTAssertEqual(connection.phase(at: clock.now), .online)
    }

    func testFailuresBackOffAndGoOfflineThenRecover() async {
        let clock = TestClock()
        let up = Flag(true)
        let (connection, _) = makeConnection(clock: clock) { _ in
            if up.value { return (200, stateJSON(seq: Int64(Date().timeIntervalSince1970 * 1000))) }
            throw TransportError.cannotConnect
        }
        await connection.pollOnce()
        XCTAssertEqual(connection.phase(at: clock.now), .online)

        up.value = false
        var delays: [TimeInterval] = []
        for _ in 0..<4 { clock.advance(1); delays.append(await connection.pollOnce()) }
        XCTAssertEqual(delays, [2, 4, 8, 10], "1 s polls back off to 2/4/8/10 s like the stock panel")
        XCTAssertEqual(connection.phase(at: clock.now), .offline)
        XCTAssertEqual(connection.lastError, "Could not connect to 192.168.1.20.")
        XCTAssertNotNil(connection.state, "the last data is kept while offline")

        up.value = true
        clock.advance(1)
        let recovered = await connection.pollOnce()
        XCTAssertEqual(recovered, 1)
        XCTAssertEqual(connection.phase(at: clock.now), .online)
        XCTAssertNil(connection.lastError)
    }

    func testRefusedTokenIsUnauthorized() async {
        let clock = TestClock()
        let (connection, _) = makeConnection(clock: clock) { _ in (403, Data()) }
        let delay = await connection.pollOnce()
        XCTAssertEqual(connection.phase(at: clock.now), .unauthorized)
        XCTAssertEqual(delay, RetryPolicy.standard.maxBackoff)
    }

    func testRefusedHostThatStopsAnsweringGoesOffline() async {
        let clock = TestClock()
        let refuse = Flag(true)
        let (connection, _) = makeConnection(clock: clock) { _ in
            if refuse.value { return (403, Data()) }
            throw TransportError.cannotConnect
        }
        await connection.pollOnce()
        XCTAssertEqual(connection.phase(at: clock.now), .unauthorized)
        refuse.value = false
        for _ in 0..<3 { clock.advance(1); await connection.pollOnce() }
        XCTAssertEqual(connection.phase(at: clock.now), .offline)
        XCTAssertEqual(connection.lastError, "Could not connect to 192.168.1.20.")
    }

    func testTriesTheNextAddressAndRemembersIt() async {
        let clock = TestClock()
        let creds = credentials(hosts: ["10.0.0.1", "10.0.0.2"])
        let (connection, factory) = makeConnection(creds, clock: clock) { request in
            if request.url?.host == "10.0.0.1" { throw TransportError.timedOut }
            return (200, stateJSON(seq: 1))
        }
        await connection.pollOnce()
        XCTAssertEqual(connection.activeAddress, "10.0.0.2")
        await connection.pollOnce()
        let hosts = factory.transports[0].sentRequests.map { $0.url?.host }
        XCTAssertEqual(hosts, ["10.0.0.1", "10.0.0.2", "10.0.0.2"])
    }

    func testCertificateMismatchIsAFailureWithAClearMessage() async {
        let clock = TestClock()
        let (connection, _) = makeConnection(clock: clock) { _ in throw TransportError.certificateMismatch }
        await connection.pollOnce()
        XCTAssertEqual(connection.lastError, "The computer at 192.168.1.20 has a different certificate than the one paired.")
        XCTAssertEqual(connection.health.consecutiveFailures, 1)
    }

    func testBadPayloadIsAFailure() async {
        let clock = TestClock()
        let (connection, _) = makeConnection(clock: clock) { _ in (200, Data("nope".utf8)) }
        await connection.pollOnce()
        XCTAssertEqual(connection.health.consecutiveFailures, 1)
        XCTAssertNil(connection.state)
    }

    func testStartPollsUntilStopped() async throws {
        let clock = TestClock()
        let (connection, factory) = makeConnection(clock: clock) { _ in (200, stateJSON(seq: Int64.random(in: 0...1_000_000))) }
        connection.start()
        XCTAssertTrue(connection.isRunning)
        try await Task.sleep(nanoseconds: 300_000_000)
        connection.stop()
        let sent = factory.transports[0].sentRequests.count
        XCTAssertGreaterThanOrEqual(sent, 2)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(factory.transports[0].sentRequests.count, sent, "no requests after stop()")
        XCTAssertFalse(connection.isRunning)
    }
}

@MainActor
final class HostRegistryTests: XCTestCase {
    let fpA = String(repeating: "a", count: 64)
    let fpB = String(repeating: "b", count: 64)

    func testEachHostHasItsOwnCredentialsPinAndSchedule() async throws {
        let store = InMemoryCredentialStore()
        let clock = TestClock()
        let fpB = self.fpB
        let factory = FakeTransportFactory { pin in
            { request in
                // Host B is down; host A answers. Each transport only ever sees its own host's token.
                if pin == fpB { throw TransportError.cannotConnect }
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer token-a")
                return (200, stateJSON(seq: 1))
            }
        }
        let registry = HostRegistry(store: store, makeTransport: factory.factory, identity: .test, now: clock.closure)
        let a = try registry.add(credentials(name: "A", fingerprint: fpA, token: "token-a", pairedAt: Date(timeIntervalSince1970: 1)))
        let b = try registry.add(credentials(name: "B", fingerprint: fpB, hosts: ["10.9.9.9"], token: "token-b", pairedAt: Date(timeIntervalSince1970: 2)))
        XCTAssertEqual(registry.hostIDs, [HostID(fpA), HostID(fpB)])
        XCTAssertEqual(Set(factory.transports.map(\.pin)), [fpA, fpB])

        await a.pollOnce()
        for _ in 0..<3 { await b.pollOnce() }
        XCTAssertEqual(a.phase(at: clock.now), .online)
        XCTAssertEqual(b.phase(at: clock.now), .offline)
        XCTAssertEqual(a.health.consecutiveFailures, 0, "B's failures do not touch A")
        XCTAssertEqual(b.health.consecutiveFailures, 3)
        let bTransport = factory.transports.first { $0.pin == fpB }!
        XCTAssertEqual(bTransport.sentRequests.map { $0.value(forHTTPHeaderField: "Authorization") }, Array(repeating: "Bearer token-b", count: 3))
        XCTAssertTrue(registry.connection(for: HostID(fpB)) === b)
    }

    func testPersistsReloadsReplacesAndRemoves() throws {
        let store = InMemoryCredentialStore()
        let factory = FakeTransportFactory { _ in { _ in (200, stateJSON(seq: 1)) } }
        let registry = HostRegistry(store: store, makeTransport: factory.factory, identity: .test)
        let first = try registry.add(credentials(name: "A", fingerprint: fpA, token: "old", pairedAt: Date(timeIntervalSince1970: 1)))
        try registry.add(credentials(name: "B", fingerprint: fpB, pairedAt: Date(timeIntervalSince1970: 2)))

        // Pairing A again replaces its record and connection in place.
        let again = try registry.add(credentials(name: "A2", fingerprint: fpA.uppercased(), token: "new", pairedAt: Date(timeIntervalSince1970: 1)))
        XCTAssertEqual(registry.connections.count, 2)
        XCTAssertFalse(first === again)
        XCTAssertTrue(factory.transports[0].invalidated, "the replaced connection's session is closed")
        XCTAssertEqual(registry.connection(for: HostID(fpA))?.credentials.token, "new")

        let reloaded = HostRegistry(store: store, makeTransport: factory.factory, identity: .test)
        reloaded.load()
        XCTAssertEqual(reloaded.connections.map(\.credentials.name), ["A2", "B"])

        try reloaded.remove(HostID(fpA))
        XCTAssertEqual(reloaded.hostIDs, [HostID(fpB)])
        XCTAssertEqual(try store.loadAll().map(\.name), ["B"])
    }

    func testActivationStartsAndStopsEveryHost() throws {
        let factory = FakeTransportFactory { _ in { _ in (200, stateJSON(seq: 1)) } }
        let registry = HostRegistry(store: InMemoryCredentialStore(), makeTransport: factory.factory, identity: .test,
                                    sleep: { _ in try await Task.sleep(nanoseconds: 10_000_000_000) })
        let a = try registry.add(credentials(fingerprint: fpA))
        XCTAssertFalse(a.isRunning)
        registry.setActive(true)
        let b = try registry.add(credentials(fingerprint: fpB))
        XCTAssertTrue(a.isRunning)
        XCTAssertTrue(b.isRunning, "a host paired while active starts at once")
        registry.setActive(false)
        XCTAssertFalse(a.isRunning)
        XCTAssertFalse(b.isRunning)
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Int64 = 0
    var value: Int64 {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Bool
    init(_ value: Bool) { stored = value }
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}
