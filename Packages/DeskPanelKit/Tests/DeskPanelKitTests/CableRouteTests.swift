import XCTest
@testable import DeskPanelKit

/// A cable link the test plugs in and out by hand.
final class FakeCableLink: CableLink, @unchecked Sendable {
    let host: HostID
    let token: String
    private let lock = NSLock()
    private var onChange: (@Sendable (UInt16?) -> Void)?
    private(set) var starts = 0
    private(set) var stops = 0

    init(host: HostID, token: String) {
        self.host = host
        self.token = token
    }

    func start(onChange: @escaping @Sendable (UInt16?) -> Void) {
        lock.lock(); self.onChange = onChange; starts += 1; lock.unlock()
    }

    func stop() {
        lock.lock(); onChange = nil; stops += 1; lock.unlock()
    }

    /// The agent's relay came up on `port`, or (nil) the cable was unplugged.
    func plug(_ port: UInt16?) {
        lock.lock(); let callback = onChange; lock.unlock()
        callback?(port)
    }
}

final class FakeCableFactory: @unchecked Sendable {
    private let lock = NSLock()
    private var made: [FakeCableLink] = []

    var factory: CableLinkFactory {
        { [self] id, token in
            let link = FakeCableLink(host: id, token: token)
            lock.lock(); made.append(link); lock.unlock()
            return link
        }
    }

    var links: [FakeCableLink] { lock.lock(); defer { lock.unlock() }; return made }
}

@MainActor
final class CableRouteTests: XCTestCase {
    let fast = RetryPolicy(pollInterval: 0.05, initialBackoff: 0.1, maxBackoff: 0.2, streamLiveWindow: 0.4,
                           streamReopenDelay: 0.05, streamInitialBackoff: 0.1, streamMaxBackoff: 0.2,
                           refreshIntervals: [.config: 60, .approvals: 60, .quotas: 60, .work: 60])
    var pumps: [Task<Void, Never>] = []

    override func tearDown() async throws {
        pumps.forEach { $0.cancel() }
        pumps = []
    }

    func connect(_ agent: ScriptedAgent, policy: RetryPolicy) -> (HostConnection, FakeTransport, FakeCableLink) {
        let transport = FakeTransport(pin: Fixture.stockFingerprint, handler: { try agent.handle($0) },
                                      streamHandler: { try agent.openStream($0) })
        let cables = FakeCableFactory()
        let connection = HostConnection(credentials: credentials(token: "FIXTURE-TOKEN-cable"),
                                        makeTransport: { _, _ in transport }, makeCableLink: cables.factory,
                                        identity: .test, policy: policy)
        return (connection, transport, cables.links[0])
    }

    func testTheLinkIsMadeForThisHostWithItsOwnKey() {
        let (connection, _, cable) = connect(ScriptedAgent(), policy: fast)
        XCTAssertEqual(cable.host, connection.id)
        XCTAssertEqual(cable.token, "FIXTURE-TOKEN-cable")
        XCTAssertEqual(cable.starts, 0, "nothing listens until the connection starts")
    }

    func testRequestsUseTheCableFirstAndFallBackToWiFiWhenItIsUnplugged() async {
        let agent = ScriptedAgent()
        var polling = fast
        polling.streamEnabled = false
        let (connection, transport, cable) = connect(agent, policy: polling)
        connection.start()
        XCTAssertEqual(cable.starts, 1)
        await waitUntil("answer over Wi-Fi") { connection.activeRoute == .network("192.168.1.20") }
        XCTAssertFalse(connection.isCableConnected)

        cable.plug(50_001)
        await waitUntil("answer over the cable") { connection.activeRoute == .cable }
        XCTAssertTrue(connection.isCableConnected)
        XCTAssertEqual(connection.cablePort, 50_001)
        let viaCable = transport.sentRequests.last
        XCTAssertEqual(viaCable?.url?.host, "127.0.0.1")
        XCTAssertEqual(viaCable?.url?.port, 50_001)
        XCTAssertEqual(viaCable?.url?.scheme, "https", "TLS with the same pin runs through the cable")
        XCTAssertEqual(viaCable?.value(forHTTPHeaderField: "Authorization"), "Bearer FIXTURE-TOKEN-cable")
        XCTAssertNil(viaCable?.value(forHTTPHeaderField: "Origin"))
        XCTAssertEqual(connection.activeAddress, "192.168.1.20", "the Wi-Fi address that answered is kept")

        // While the cable is up nothing goes to Wi-Fi.
        let count = transport.sentRequests.count
        try? await Task.sleep(nanoseconds: 300_000_000)
        let later = transport.sentRequests.dropFirst(count)
        XCTAssertFalse(later.isEmpty)
        XCTAssertTrue(later.allSatisfy { $0.url?.host == "127.0.0.1" })

        cable.plug(nil)
        await waitUntil("back on Wi-Fi") { connection.activeRoute == .network("192.168.1.20") }
        XCTAssertFalse(connection.isCableConnected)
        XCTAssertEqual(connection.phase(at: Date()), .online)
        connection.stop()
    }

    func testACableThatFailsFallsBackToWiFiWithinTheSameRequest() async {
        let agent = ScriptedAgent()
        agent.override { request in
            if request.url?.host == "127.0.0.1" { throw TransportError.cannotConnect }
            return nil
        }
        var polling = fast
        polling.streamEnabled = false
        let (connection, transport, cable) = connect(agent, policy: polling)
        connection.start()
        cable.plug(50_002)
        await waitUntil("a cable attempt") { transport.sentRequests.contains { $0.url?.host == "127.0.0.1" } }
        await waitUntil("answered over Wi-Fi") { connection.activeRoute == .network("192.168.1.20") }
        XCTAssertEqual(connection.health.consecutiveFailures, 0, "the Wi-Fi answer counts, the cable miss does not")
        XCTAssertEqual(connection.phase(at: Date()), .online)
        connection.stop()
    }

    func testTheStreamMovesOntoTheCableAndBackToWiFi() async {
        let agent = ScriptedAgent()
        let wifi = ScriptedStream(), viaCable = ScriptedStream(), wifiAgain = ScriptedStream()
        agent.queue(wifi)
        agent.queue(viaCable)
        agent.queue(wifiAgain)
        let (connection, transport, cable) = connect(agent, policy: fast)
        connection.start()
        pumps.append(agent.pump(wifi))
        await waitUntil("streaming over Wi-Fi") { connection.isStreaming(at: Date()) && connection.activeRoute == .network("192.168.1.20") }
        XCTAssertEqual(transport.streamRequests.last?.url?.host, "192.168.1.20")

        cable.plug(50_003)
        pumps.append(agent.pump(viaCable))
        await waitUntil("stream reopened on the cable") { transport.streamRequests.count == 2 }
        XCTAssertEqual(transport.streamRequests.last?.url?.host, "127.0.0.1")
        XCTAssertEqual(transport.streamRequests.last?.url?.port, 50_003)
        await waitUntil("streaming over the cable") { connection.isStreaming(at: Date()) && connection.activeRoute == .cable }

        // Unplugged: the relay reports it before the pipe's read fails; the stream goes back to Wi-Fi at once.
        cable.plug(nil)
        pumps.append(agent.pump(wifiAgain))
        await waitUntil("stream reopened on Wi-Fi") { transport.streamRequests.count == 3 }
        XCTAssertEqual(transport.streamRequests.last?.url?.host, "192.168.1.20")
        await waitUntil("streaming over Wi-Fi again") { connection.isStreaming(at: Date()) && connection.activeRoute == .network("192.168.1.20") }
        connection.stop()
    }

    func testAStreamThatFellBackToWiFiTriesTheCableAgain() async {
        let agent = ScriptedAgent()
        let wifi = ScriptedStream(), wifiFallback = ScriptedStream(), viaCable = ScriptedStream()
        agent.queue(wifi)
        agent.queue(wifiFallback)
        agent.queue(viaCable)
        let failed = NSLock()
        final class Flag: @unchecked Sendable { var done = false }
        let firstFailed = Flag()
        var policy = fast
        policy.cableRetryInterval = 0.3
        let transport = FakeTransport(pin: Fixture.stockFingerprint, handler: { try agent.handle($0) }, streamHandler: { request in
            // The first stream over the cable fails (a bad pipe); the relay itself stays up.
            if request.url?.host == "127.0.0.1" {
                let first = failed.withLock { () -> Bool in
                    defer { firstFailed.done = true }
                    return !firstFailed.done
                }
                if first { throw TransportError.cannotConnect }
            }
            return try agent.openStream(request)
        })
        let cables = FakeCableFactory()
        let connection = HostConnection(credentials: credentials(token: "FIXTURE-TOKEN-cable"),
                                        makeTransport: { _, _ in transport }, makeCableLink: cables.factory,
                                        identity: .test, policy: policy)
        connection.start()
        pumps.append(agent.pump(wifi))
        await waitUntil("streaming over Wi-Fi") { connection.isStreaming(at: Date()) }

        func cableStreams() -> Int { transport.streamRequests.filter { $0.url?.host == "127.0.0.1" }.count }
        cables.links[0].plug(50_006)
        pumps.append(agent.pump(wifiFallback))
        await waitUntil("the cable attempt failed and Wi-Fi took the stream") {
            cableStreams() == 1 && transport.streamRequests.last?.url?.host == "192.168.1.20" && connection.isStreaming(at: Date())
        }
        pumps.append(agent.pump(viaCable))
        await waitUntil("the stream tried the cable again and stays on it") {
            connection.activeRoute == .cable && connection.isStreaming(at: Date()) && transport.streamRequests.last?.url?.host == "127.0.0.1"
        }
        XCTAssertEqual(cableStreams(), 2)
        connection.stop()
    }

    func testACableStreamThatEndsBeforeAnyStateFallsBackToWiFi() async {
        let agent = ScriptedAgent()
        let wifi = ScriptedStream(), wifiAfterCable = ScriptedStream()
        agent.queue(wifi)
        agent.queue(wifiAfterCable)
        var policy = fast
        policy.cableRetryInterval = 60
        let transport = FakeTransport(pin: Fixture.stockFingerprint, handler: { try agent.handle($0) }, streamHandler: { request in
            // The cable answers 200 but its stream closes at once (a pipe that dies after the headers).
            if request.url?.host == "127.0.0.1" {
                let ended = ScriptedStream()
                ended.end()
                return (200, ended.body)
            }
            return try agent.openStream(request)
        })
        let cables = FakeCableFactory()
        let connection = HostConnection(credentials: credentials(token: "FIXTURE-TOKEN-cable"),
                                        makeTransport: { _, _ in transport }, makeCableLink: cables.factory,
                                        identity: .test, policy: policy)
        func cableStreams() -> Int { transport.streamRequests.filter { $0.url?.host == "127.0.0.1" }.count }
        connection.start()
        pumps.append(agent.pump(wifi))
        await waitUntil("streaming over Wi-Fi") { connection.isStreaming(at: Date()) }

        cables.links[0].plug(50_007)
        pumps.append(agent.pump(wifiAfterCable))
        await waitUntil("the same attempt moved on to Wi-Fi") {
            cableStreams() == 1 && transport.streamRequests.last?.url?.host == "192.168.1.20" && connection.isStreaming(at: Date())
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(cableStreams(), 1, "the cable is not tried again before cableRetryInterval")
        XCTAssertTrue(connection.isStreaming(at: Date()))
        connection.stop()
    }

    func testACableThatKeepsFailingIsTriedLessOften() {
        let policy = RetryPolicy(cableRetryInterval: 10)
        XCTAssertEqual(policy.cableRetryDelay(afterFailures: 0), 10)
        XCTAssertEqual(policy.cableRetryDelay(afterFailures: 1), 10)
        XCTAssertEqual(policy.cableRetryDelay(afterFailures: 3), 40)
        XCTAssertEqual(policy.cableRetryDelay(afterFailures: 50), RetryPolicy.cableMaxRetryInterval)
    }

    func testRetryKeepsTheCableAndStopClosesIt() async {
        var polling = fast
        polling.streamEnabled = false
        let (connection, _, cable) = connect(ScriptedAgent(), policy: polling)
        connection.start()
        cable.plug(50_004)
        await waitUntil("cable up") { connection.isCableConnected }
        connection.refreshNow()
        XCTAssertEqual(cable.stops, 0, "Retry Now keeps the pipes")
        XCTAssertTrue(connection.isCableConnected)
        connection.stop()
        XCTAssertEqual(cable.stops, 1)
        XCTAssertFalse(connection.isCableConnected)
        // A report that was already on its way when the connection stopped is ignored.
        cable.plug(50_004)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(connection.isCableConnected)
        connection.start()
        XCTAssertEqual(cable.starts, 2)
        connection.stop()
    }

    func testEachHostHasItsOwnCableAndTheRegistryListsTheConnectedOnes() async throws {
        let cables = FakeCableFactory()
        let factory = FakeTransportFactory { _ in { _ in (200, stateJSON(seq: 1)) } }
        let registry = HostRegistry(store: InMemoryCredentialStore(), makeTransport: factory.factory,
                                    makeCableLink: cables.factory, identity: .test, policy: fast)
        let studio = try registry.add(credentials(name: "Studio", fingerprint: String(repeating: "a", count: 64), token: "FIXTURE-TOKEN-a"))
        let desk = try registry.add(credentials(name: "Desk", fingerprint: String(repeating: "b", count: 64), token: "FIXTURE-TOKEN-b"))
        XCTAssertEqual(cables.links.map(\.token), ["FIXTURE-TOKEN-a", "FIXTURE-TOKEN-b"])
        registry.setActive(true)
        XCTAssertEqual(cables.links.map(\.starts), [1, 1])

        cables.links[1].plug(50_005)
        await waitUntil("desk on the cable") { desk.isCableConnected }
        XCTAssertFalse(studio.isCableConnected)
        XCTAssertEqual(registry.cableConnectedIDs, [desk.id])

        registry.setActive(false)
        XCTAssertEqual(cables.links.map(\.stops), [1, 1])
        XCTAssertEqual(registry.cableConnectedIDs, [])
        try registry.remove(desk.id)
    }
}
