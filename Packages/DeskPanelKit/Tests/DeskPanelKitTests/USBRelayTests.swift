#if canImport(Network)
import Network
import XCTest
@testable import DeskPanelKit

/// A plain TCP client for driving the relay: the agent's side of a pipe, or a request on a host's proxy.
final class LoopbackSocket: @unchecked Sendable {
    let connection: NWConnection
    private let queue = DispatchQueue(label: "test.loopback")

    init(host: String = "127.0.0.1", port: UInt16) {
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
    }

    func open() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            // State updates arrive on `queue`, one at a time.
            final class Once: @unchecked Sendable { var done = false }
            let once = Once()
            connection.stateUpdateHandler = { state in
                guard !once.done else { return }
                switch state {
                case .ready:
                    once.done = true
                    continuation.resume()
                case let .failed(error), let .waiting(error):
                    once.done = true
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    func send(_ text: String) async throws { try await send(Data(text.utf8)) }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    /// Reads exactly `count` bytes; nil when the connection ends first.
    func read(_ count: Int) async -> Data? {
        var data = Data()
        while data.count < count {
            guard let chunk = await receive(max: count - data.count) else { return nil }
            data.append(chunk)
        }
        return data
    }

    /// Reads one control line (without its newline); nil when the connection ends first.
    func readLine() async -> String? {
        var data = Data()
        while true {
            guard let byte = await receive(max: 1) else { return nil }
            if byte == Data([0x0A]) { return String(decoding: data, as: UTF8.self) }
            data.append(byte)
        }
    }

    /// Whether the peer closes the connection within `timeout` (no data arrives first).
    func closesWithin(_ timeout: TimeInterval) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { await self.receive(max: 1) == nil }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1e9))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            if !first { self.close() } // unblocks the pending receive
            return first
        }
    }

    /// The next bytes (possibly empty); nil when the connection ends.
    func receiveChunk() async -> Data? { await receive(max: 64 * 1024) }

    private func receive(max: Int) async -> Data? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            connection.receive(minimumIncompleteLength: 1, maximumLength: max) { data, _, isComplete, error in
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if isComplete || error != nil {
                    continuation.resume(returning: nil)
                } else {
                    continuation.resume(returning: Data())
                }
            }
        }
    }

    func close() { connection.cancel() }
}

/// Plays the agent's `IosUsbBridge` without usbmuxd: keeps `pipes` connections dialed into the relay, answers each
/// nonce with the token's HMAC and, after `GO`, joins the pipe to the agent's Wi-Fi listener.
final class TestDialer: @unchecked Sendable {
    let relayPort: UInt16
    let agentHost: String
    let agentPort: UInt16
    let token: String
    private let lock = NSLock()
    private var tasks: [Task<Void, Never>] = []
    private var sockets: [LoopbackSocket] = []
    private var bytes = 0
    private var relays = 0

    init(relayPort: UInt16, agentHost: String, agentPort: UInt16, token: String) {
        self.relayPort = relayPort
        self.agentHost = agentHost
        self.agentPort = agentPort
        self.token = token
    }

    var relayedBytes: Int { lock.lock(); defer { lock.unlock() }; return bytes }
    var relayCount: Int { lock.lock(); defer { lock.unlock() }; return relays }

    func start(pipes: Int) {
        for _ in 0..<pipes {
            let task = Task.detached { [self] in
                while !Task.isCancelled {
                    await pipeOnce()
                    try? await Task.sleep(nanoseconds: 300_000_000)
                }
            }
            lock.lock(); tasks.append(task); lock.unlock()
        }
    }

    /// Unplugs: every pipe ends at once.
    func stop() {
        lock.lock()
        let tasks = self.tasks, sockets = self.sockets
        self.tasks = []
        self.sockets = []
        lock.unlock()
        tasks.forEach { $0.cancel() }
        sockets.forEach { $0.close() }
    }

    private func track(_ socket: LoopbackSocket) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !tasks.isEmpty else { return false }
        sockets.append(socket)
        return true
    }

    private func pipeOnce() async {
        let phone = LoopbackSocket(port: relayPort)
        guard track(phone) else { return }
        defer { phone.close() }
        do { try await phone.open() } catch { return }
        guard let line = await phone.readLine(), let nonce = USBHandshake.parseChallenge(line) else { return }
        do { try await phone.send(USBHandshake.auth(mac: USBHandshake.authCode(token: token, nonce: nonce)) + "\n") } catch { return }
        guard await phone.readLine() == USBHandshake.go else { return }
        let agent = LoopbackSocket(host: agentHost, port: agentPort)
        guard track(agent) else { return }
        defer { agent.close() }
        do { try await agent.open() } catch { return }
        lock.withLock { relays += 1 }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.copy(from: phone, to: agent) }
            group.addTask { await self.copy(from: agent, to: phone) }
            await group.next()
            phone.close()
            agent.close()
        }
    }

    private func copy(from source: LoopbackSocket, to target: LoopbackSocket) async {
        while let chunk = await source.receiveChunk() {
            guard !chunk.isEmpty else { continue }
            lock.withLock { bytes += chunk.count }
            do { try await target.send(chunk) } catch { return }
        }
    }
}

/// Records what a cable link reports.
final class PortRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UInt16?] = []

    var onChange: @Sendable (UInt16?) -> Void { { [self] port in lock.lock(); values.append(port); lock.unlock() } }
    var latest: UInt16? { lock.lock(); defer { lock.unlock() }; return values.last ?? nil }
    var history: [UInt16?] { lock.lock(); defer { lock.unlock() }; return values }
}

/// The relay end to end on loopback, with a test dialer in the agent's place. Uses free ports, never 8765 (a
/// Simulator on the same Mac may own it).
@MainActor
final class USBRelayTests: XCTestCase {
    let studio = HostID(String(repeating: "a", count: 64))
    let desk = HostID(String(repeating: "b", count: 64))
    var relay: USBRelay!
    var links: [any CableLink] = []

    override func tearDown() async throws {
        links.forEach { $0.stop() }
        links = []
        relay = nil
    }

    func startRelay(_ hosts: [(HostID, String, PortRecorder)]) async -> UInt16 {
        relay = USBRelay(port: 0, handshakeTimeout: 2)
        for (id, token, recorder) in hosts {
            let link = relay.linkFactory(id, token)
            link.start(onChange: recorder.onChange)
            links.append(link)
        }
        await waitUntil("relay listening") { self.relay.listeningPort != nil }
        return relay.listeningPort ?? 0
    }

    /// Dials the relay like the agent does: reads the nonce and answers with `token`'s HMAC.
    func dial(_ port: UInt16, token: String) async throws -> LoopbackSocket {
        let pipe = LoopbackSocket(port: port)
        try await pipe.open()
        let challenge = await pipe.readLine()
        let nonce = try XCTUnwrap(challenge.flatMap(USBHandshake.parseChallenge), "challenge line: \(challenge ?? "nil")")
        try await pipe.send(USBHandshake.auth(mac: USBHandshake.authCode(token: token, nonce: nonce)) + "\n")
        return pipe
    }

    func testAPipeJoinsTheHostWhoseKeyAnsweredAndCarriesItsRequests() async throws {
        let studioPorts = PortRecorder(), deskPorts = PortRecorder()
        let port = await startRelay([(studio, "FIXTURE-TOKEN-studio", studioPorts), (desk, "FIXTURE-TOKEN-desk", deskPorts)])

        let pipe = try await dial(port, token: "FIXTURE-TOKEN-desk")
        await waitUntil("desk's cable up") { deskPorts.latest != nil }
        XCTAssertNil(studioPorts.latest, "the other host's link stays down")
        let proxy = try XCTUnwrap(deskPorts.latest)
        XCTAssertNotEqual(proxy, port)

        // A request on desk's proxy takes the pipe: the agent sees GO, then the request's bytes, and answers.
        let request = LoopbackSocket(port: proxy)
        try await request.open()
        try await request.send("hello")
        let go = await pipe.readLine()
        XCTAssertEqual(go, "GO")
        let upstream = await pipe.read(5)
        XCTAssertEqual(upstream, Data("hello".utf8))
        try await pipe.send("world")
        let downstream = await request.read(5)
        XCTAssertEqual(downstream, Data("world".utf8))

        // The agent ends the pipe: the request closes, and with no pipe left desk's cable goes down.
        pipe.close()
        let closed = await request.closesWithin(2)
        XCTAssertTrue(closed)
        await waitUntil("desk's cable down") { deskPorts.latest == nil }
        XCTAssertEqual(studioPorts.history, [], "studio never saw the pipe")
    }

    func testAWrongAnswerIsClosedAndNeverJoins() async throws {
        let ports = PortRecorder()
        let port = await startRelay([(studio, "FIXTURE-TOKEN-studio", ports)])
        let pipe = try await dial(port, token: "FIXTURE-TOKEN-wrong")
        let closed = await pipe.closesWithin(2)
        XCTAssertTrue(closed)
        XCTAssertEqual(ports.history, [])
    }

    func testASilentDialerIsClosedAfterTheHandshakeTimeout() async throws {
        let ports = PortRecorder()
        let port = await startRelay([(studio, "FIXTURE-TOKEN-studio", ports)])
        let pipe = LoopbackSocket(port: port)
        try await pipe.open()
        let challenge = await pipe.readLine()
        XCTAssertNotNil(challenge.flatMap(USBHandshake.parseChallenge))
        let closed = await pipe.closesWithin(4)
        XCTAssertTrue(closed)
        XCTAssertEqual(ports.history, [])
    }

    func testAnIdlePipeThatGoesAwayTakesTheCableDownAtOnce() async throws {
        let ports = PortRecorder()
        let port = await startRelay([(studio, "FIXTURE-TOKEN-studio", ports)])
        let first = try await dial(port, token: "FIXTURE-TOKEN-studio")
        let second = try await dial(port, token: "FIXTURE-TOKEN-studio")
        await waitUntil("cable up") { ports.latest != nil }
        first.close()
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertNotNil(ports.latest, "one pipe is left")
        second.close() // unplugged: nothing is sent, the idle pipes just end
        await waitUntil("cable down") { ports.latest == nil }
    }

    func testStoppingTheLastLinkClosesItsPipesAndTheListener() async throws {
        let ports = PortRecorder()
        let port = await startRelay([(studio, "FIXTURE-TOKEN-studio", ports)])
        let pipe = try await dial(port, token: "FIXTURE-TOKEN-studio")
        await waitUntil("cable up") { ports.latest != nil }
        links.forEach { $0.stop() }
        let closed = await pipe.closesWithin(2)
        XCTAssertTrue(closed)
        await waitUntil("listener closed") { self.relay.listeningPort == nil }
        XCTAssertNotNil(ports.latest, "no report after stop()")
    }
}
#endif
