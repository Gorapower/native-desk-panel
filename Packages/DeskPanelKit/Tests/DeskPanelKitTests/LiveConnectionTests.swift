import XCTest
@testable import DeskPanelKit

/// A scripted agent behind a `FakeTransport`: GETs are answered from its current values, and each `/api/stream`
/// request takes the next queued `ScriptedStream` (none queued = the stream cannot connect).
final class ScriptedAgent: @unchecked Sendable {
    private let lock = NSLock()
    private var _evSeq: Int64 = 0
    private var _cfgVersion = "cfg-1"
    private var _streams: [ScriptedStream] = []
    private var _override: (@Sendable (URLRequest) throws -> (Int, Data)?)?
    private var _sample: Int64 = 0

    var evSeq: Int64 {
        get { lock.lock(); defer { lock.unlock() }; return _evSeq }
        set { lock.lock(); _evSeq = newValue; lock.unlock() }
    }

    var cfgVersion: String {
        get { lock.lock(); defer { lock.unlock() }; return _cfgVersion }
        set { lock.lock(); _cfgVersion = newValue; lock.unlock() }
    }

    /// Answers a GET before the defaults; return nil to fall through.
    func override(_ handler: (@Sendable (URLRequest) throws -> (Int, Data)?)?) {
        lock.lock(); _override = handler; lock.unlock()
    }

    func queue(_ stream: ScriptedStream) {
        lock.lock(); _streams.append(stream); lock.unlock()
    }

    func nextSample() -> Int64 {
        lock.lock(); defer { lock.unlock() }; _sample += 1; return _sample
    }

    static func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    /// A state as the agent would send it now.
    func state(events: [String] = [], evSeq: Int64? = nil) -> Data {
        liveStateJSON(ts: Self.nowMs(), evSeq: evSeq ?? self.evSeq, seq: nextSample(), cfgVersion: cfgVersion, events: events)
    }

    func handle(_ request: URLRequest) throws -> (Int, Data) {
        lock.lock(); let override = _override; lock.unlock()
        if let override, let answer = try override(request) { return answer }
        switch request.url?.path {
        case "/api/state": return (200, state())
        case "/api/config": return (200, Data(#"{"version":"\#(cfgVersion)","config":{"pages":[]}}"#.utf8))
        case "/api/push": return (200, Data(#"{"version":1,"items":{}}"#.utf8))
        case "/api/approvals": return (200, Data(#"{"items":[],"now":1}"#.utf8))
        case "/api/quotas": return (200, Data(#"{"providers":[],"overview":null}"#.utf8))
        case "/api/work": return (200, Data(#"{"sessions":[]}"#.utf8))
        default: return (404, Data())
        }
    }

    func openStream(_ request: URLRequest) throws -> (Int, AsyncThrowingStream<Data, Error>) {
        lock.lock(); defer { lock.unlock() }
        guard !_streams.isEmpty else { throw TransportError.cannotConnect }
        return (200, _streams.removeFirst().body)
    }

    /// Sends a state on `stream` every 40 ms until cancelled.
    func pump(_ stream: ScriptedStream, evSeq: Int64? = nil) -> Task<Void, Never> {
        Task.detached { [self] in
            while !Task.isCancelled {
                stream.state(self.state(evSeq: evSeq))
                try? await Task.sleep(nanoseconds: 40_000_000)
            }
        }
    }
}

@MainActor
final class LiveConnectionTests: XCTestCase {
    /// The standard rules on a fast clock: polls every 50 ms, the stream counts as down after 400 ms of silence.
    let fast = RetryPolicy(pollInterval: 0.05, initialBackoff: 0.1, maxBackoff: 0.2, streamLiveWindow: 0.4,
                           streamReopenDelay: 0.05, streamInitialBackoff: 0.1, streamMaxBackoff: 0.2,
                           refreshIntervals: [.config: 60, .approvals: 60, .quotas: 60, .work: 60])
    var pumps: [Task<Void, Never>] = []

    override func tearDown() async throws {
        pumps.forEach { $0.cancel() }
        pumps = []
    }

    func connect(_ agent: ScriptedAgent, fingerprint: String = Fixture.stockFingerprint,
                 identity: ClientIdentity = .test) -> (HostConnection, FakeTransport) {
        let transport = FakeTransport(pin: fingerprint, handler: { try agent.handle($0) },
                                      streamHandler: { try agent.openStream($0) })
        let connection = HostConnection(credentials: credentials(fingerprint: fingerprint), makeTransport: { _, _ in transport },
                                        identity: identity, policy: fast)
        return (connection, transport)
    }

    func pump(_ agent: ScriptedAgent, _ stream: ScriptedStream, evSeq: Int64? = nil) {
        pumps.append(agent.pump(stream, evSeq: evSeq))
    }

    func sleep(_ seconds: TimeInterval) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

    func testTheStreamFeedsTheSessionAndPollingPauses() async {
        let agent = ScriptedAgent()
        let stream = ScriptedStream()
        agent.queue(stream)
        let identity = ClientIdentity(appVersion: "1.0", deviceID: "fixturedevice01", model: "iPhone17,3")
        let (connection, transport) = connect(agent, identity: identity)
        connection.start()
        pump(agent, stream)
        await waitUntil("streaming") { connection.isStreaming(at: Date()) }
        XCTAssertEqual(connection.phase(at: Date()), .online)
        let request = transport.streamRequests.first
        XCTAssertEqual(request?.url?.path, "/api/stream")
        XCTAssertEqual(request?.value(forHTTPHeaderField: "X-PhoneBox-Device"), "fixturedevice01")
        XCTAssertNil(request?.value(forHTTPHeaderField: "Origin"))

        let polls = transport.sent("/api/state").count
        let sample = connection.state?.pc?.seq ?? 0
        await sleep(0.6)
        XCTAssertLessThanOrEqual(transport.sent("/api/state").count, polls + 1, "no polling while the stream is live")
        XCTAssertGreaterThan(connection.state?.pc?.seq ?? 0, sample + 5, "the stream keeps the state moving")
        XCTAssertGreaterThan(connection.history.points.count, 5)
        // The first answer loaded the session's resources.
        await waitUntil("resources") { connection.session.config != nil && connection.session.approvals != nil && connection.session.quotas != nil && connection.session.push != nil }
        connection.stop()
    }

    func testADroppedStreamFallsBackToPollingAndReturns() async {
        let agent = ScriptedAgent()
        let first = ScriptedStream()
        agent.queue(first)
        let (connection, transport) = connect(agent)
        connection.start()
        pump(agent, first)
        await waitUntil("streaming") { connection.isStreaming(at: Date()) }

        // The stream breaks and cannot reconnect; the agent still answers polls.
        pumps.forEach { $0.cancel() }
        first.breakConnection()
        await waitUntil("stream down") { !connection.isStreaming(at: Date()) }
        let before = transport.sent("/api/state").count
        await sleep(0.5)
        XCTAssertGreaterThanOrEqual(transport.sent("/api/state").count - before, 4, "polls every 50 ms meanwhile")
        XCTAssertEqual(connection.phase(at: Date()), .online, "polling keeps the host online")
        XCTAssertGreaterThan(transport.streamRequests.count, 1, "the stream is retried")

        // The stream comes back: polling stops again.
        let second = ScriptedStream()
        agent.queue(second)
        pump(agent, second)
        await waitUntil("streaming again") { connection.isStreaming(at: Date()) }
        await sleep(0.1)
        let settled = transport.sent("/api/state").count
        await sleep(0.5)
        XCTAssertLessThanOrEqual(transport.sent("/api/state").count, settled + 1)
        connection.stop()
    }

    func testASilentStreamCountsAsDown() async {
        let agent = ScriptedAgent()
        let stream = ScriptedStream()
        agent.queue(stream)
        let (connection, transport) = connect(agent)
        connection.start()
        stream.state(agent.state())
        await waitUntil("streaming") { connection.isStreaming(at: Date()) }
        // Open but silent (no state frame): after the live window, polls take over.
        let before = transport.sent("/api/state").count
        await waitUntil("polling") { transport.sent("/api/state").count >= before + 3 }
        XCTAssertEqual(connection.streamStatus, .open)
        XCTAssertFalse(connection.isStreaming(at: Date()))
        connection.stop()
    }

    /// The agent restarts; a new stream is already live when its first state reveals the lower `evSeq`. The event
    /// the agent queued before the stream connected only comes through a `?ev=0` poll, sent while streaming.
    func testARestartReplaysEvenWhileTheNewStreamIsLive() async {
        let agent = ScriptedAgent()
        agent.evSeq = 5
        // Polls other than the replay fail, so only the new stream can reveal the restart.
        agent.override { request in
            guard request.url?.path == "/api/state" else { return nil }
            if request.url?.query == "ev=0" {
                return (200, agent.state(events: [eventJSON(1, title: "Queued before reconnect")]))
            }
            throw TransportError.cannotConnect
        }
        let first = ScriptedStream()
        agent.queue(first)
        let (connection, transport) = connect(agent)
        connection.start()
        pump(agent, first)
        await waitUntil("streaming") { connection.isStreaming(at: Date()) && connection.session.state?.evSeq == 5 }
        XCTAssertTrue(transport.sent("/api/state?ev=0").isEmpty)

        // Restart: the old stream ends, the new one counts from 1.
        pumps.forEach { $0.cancel() }
        agent.evSeq = 1
        first.end()
        let second = ScriptedStream()
        agent.queue(second)
        pump(agent, second)
        await waitUntil("replayed") { connection.session.recentEvents.contains { $0.seq == 1 } }
        XCTAssertTrue(connection.isStreaming(at: Date()), "the replay was polled while the new stream was live")
        XCTAssertFalse(connection.session.sequencer.isReplayArmed)
        XCTAssertEqual(connection.session.recentEvents.filter { $0.seq == 1 }.count, 1)
        // Disarmed: no more polls while streaming.
        await sleep(0.1)
        let replays = transport.sent("/api/state?ev=0").count
        await sleep(0.4)
        XCTAssertEqual(transport.sent("/api/state?ev=0").count, replays)
        connection.stop()
    }

    func testAFailedFirstReplayStaysArmedUntilOneApplies() async {
        let agent = ScriptedAgent()
        agent.evSeq = 5
        let replays = Counter()
        agent.override { request in
            guard request.url?.path == "/api/state", request.url?.query == "ev=0" else { return nil }
            replays.value += 1
            if replays.value == 1 { throw TransportError.timedOut } // the first replay fails
            return (200, agent.state(events: [eventJSON(1, title: "Queued before reconnect")]))
        }
        let first = ScriptedStream()
        agent.queue(first)
        let (connection, _) = connect(agent)
        connection.start()
        pump(agent, first)
        await waitUntil("streaming") { connection.isStreaming(at: Date()) && connection.session.state?.evSeq == 5 }

        pumps.forEach { $0.cancel() }
        agent.evSeq = 1
        let second = ScriptedStream()
        agent.queue(second)
        first.end()
        pump(agent, second)
        await waitUntil("replayed") { connection.session.recentEvents.contains { $0.seq == 1 } }
        XCTAssertGreaterThanOrEqual(replays.value, 2, "the failed replay was asked again")
        XCTAssertEqual(connection.phase(at: Date()), .online, "a failed replay poll while streaming is not an outage")
        XCTAssertFalse(connection.session.sequencer.isReplayArmed)
        connection.stop()
    }

    func testCfgVersionChangeReloadsTheConfigOnce() async {
        let agent = ScriptedAgent()
        let stream = ScriptedStream()
        agent.queue(stream)
        let (connection, transport) = connect(agent)
        connection.start()
        pump(agent, stream)
        await waitUntil("config loaded") { connection.session.config?.version == "cfg-1" }
        await sleep(0.3)
        let loads = transport.sent("/api/config").count
        XCTAssertEqual(loads, 1, "the same version asks for nothing")

        agent.cfgVersion = "cfg-2" // changed on the computer: states and /api/config now say cfg-2
        await waitUntil("config reloaded") { connection.session.config?.version == "cfg-2" }
        await sleep(0.3)
        XCTAssertEqual(transport.sent("/api/config").count, loads + 1)
        connection.stop()
    }

    func testStopEndsEverythingAndStartReloads() async {
        let agent = ScriptedAgent()
        let stream = ScriptedStream()
        agent.queue(stream)
        let (connection, transport) = connect(agent)
        connection.start()
        pump(agent, stream)
        await waitUntil("loaded") { connection.session.config != nil && connection.isStreaming(at: Date()) }
        connection.stop()
        XCTAssertEqual(connection.streamStatus, .closed)
        await sleep(0.1)
        let sent = transport.sentRequests.count
        let streams = transport.streamRequests.count
        await sleep(0.4)
        XCTAssertEqual(transport.sentRequests.count, sent, "nothing is sent in the background")
        XCTAssertEqual(transport.streamRequests.count, streams)

        // Back in the foreground: what may have changed is loaded again, and the stream reconnects.
        let configs = transport.sent("/api/config").count
        let next = ScriptedStream()
        agent.queue(next)
        pump(agent, next)
        connection.start()
        await waitUntil("reloaded") { transport.sent("/api/config").count > configs && transport.sent("/api/approvals").count >= 2 }
        await waitUntil("streaming") { connection.isStreaming(at: Date()) }
        connection.stop()
    }

    /// Phase 2 shows two computers at once: each has its own stream, state, events and sequence numbers.
    func testTwoHostsStreamSideBySide() async {
        let agentA = ScriptedAgent(), agentB = ScriptedAgent()
        let streamA = ScriptedStream(), streamB = ScriptedStream()
        agentA.queue(streamA)
        agentB.queue(streamB)
        agentB.evSeq = 40
        let (a, transportA) = connect(agentA, fingerprint: String(repeating: "a", count: 64))
        let (b, transportB) = connect(agentB, fingerprint: String(repeating: "b", count: 64))
        a.start()
        b.start()
        pump(agentA, streamA)
        pump(agentB, streamB)
        await waitUntil("both streaming") { a.isStreaming(at: Date()) && b.isStreaming(at: Date()) }
        streamA.event(eventJSON(1, title: "from A"))
        streamB.event(eventJSON(1, title: "from B"))
        await waitUntil("events") { a.session.recentEvents.count == 1 && b.session.recentEvents.count == 1 }
        XCTAssertEqual(a.session.recentEvents.first?.data?["title"], .string("from A"))
        XCTAssertEqual(b.session.recentEvents.first?.data?["title"], .string("from B"), "the same seq on another host is its own event")
        XCTAssertEqual(a.session.state?.evSeq, 0)
        XCTAssertEqual(b.session.state?.evSeq, 40)
        XCTAssertFalse(a.session === b.session)
        XCTAssertTrue(transportA.streamRequests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer secret-token" })

        // Host B's stream breaks: only B polls, A keeps streaming.
        pumps[1].cancel()
        streamB.breakConnection()
        let polledA = transportA.sent("/api/state").count
        await waitUntil("B polling") { !b.isStreaming(at: Date()) && transportB.sent("/api/state").count > 3 }
        await sleep(0.3)
        XCTAssertTrue(a.isStreaming(at: Date()))
        XCTAssertLessThanOrEqual(transportA.sent("/api/state").count, polledA + 1)
        a.stop()
        b.stop()
    }
}
