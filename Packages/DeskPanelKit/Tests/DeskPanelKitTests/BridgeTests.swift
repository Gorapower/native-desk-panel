import XCTest
@testable import DeskPanelKit

@MainActor
final class RecordingClipboard: ClipboardWriter {
    private(set) var strings: [String] = []
    func setString(_ text: String) { strings.append(text) }
}

final class MemoryBridgePreferences: BridgePreferences, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [HostID: Bool]
    init(_ values: [HostID: Bool] = [:]) { self.values = values }
    func receiveEnabled(for host: HostID) -> Bool? { lock.lock(); defer { lock.unlock() }; return values[host] }
    func setReceiveEnabled(_ enabled: Bool, for host: HostID) { lock.lock(); values[host] = enabled; lock.unlock() }
}

/// An agent for the bridge: answers GETs (state, config), the bridge stream from a queue of answers, and the
/// clipboard POST from a settable status. Records everything.
final class BridgeAgent: @unchecked Sendable {
    enum StreamAnswer {
        case status(Int)
        case body(Data)
        case scripted(ScriptedStream)
        case unreachable
    }

    private let lock = NSLock()
    private var _config: Data
    private var _streamAnswers: [StreamAnswer] = []
    private var _postAnswer: Result<Int, TransportError> = .success(200)
    private var _keyRefused = false
    private var _unreachable = false

    /// Nothing answers (the computer left the network).
    var unreachable: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _unreachable }
        set { lock.lock(); _unreachable = newValue; lock.unlock() }
    }

    /// The computer no longer accepts this device's key: every request gets 403 (stock agent 0.10.19 on Wi-Fi).
    var keyRefused: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _keyRefused }
        set { lock.lock(); _keyRefused = newValue; lock.unlock() }
    }

    init(config: Data) { _config = config }

    var config: Data {
        get { lock.lock(); defer { lock.unlock() }; return _config }
        set { lock.lock(); _config = newValue; lock.unlock() }
    }

    func queue(_ answers: StreamAnswer...) { lock.lock(); _streamAnswers += answers; lock.unlock() }
    func answerPosts(_ answer: Result<Int, TransportError>) { lock.lock(); _postAnswer = answer; lock.unlock() }

    func handle(_ request: URLRequest) throws -> (Int, Data) {
        if unreachable { throw TransportError.cannotConnect }
        if keyRefused, request.httpMethod == "GET" { return (403, Data()) }
        switch (request.httpMethod, request.url?.path) {
        case ("GET", "/api/state"): return (200, stateJSON(seq: 1))
        case ("GET", "/api/config"): return (200, config)
        case ("POST", "/api/bridge/clipboard"):
            lock.lock(); let answer = _postAnswer; lock.unlock()
            switch answer {
            case let .success(status): return (status, Data(status == 200 ? #"{"ok":true}"#.utf8 : #"{"error":"off"}"#.utf8))
            case let .failure(error): throw error
            }
        default: return (404, Data())
        }
    }

    func openStream(_ request: URLRequest) throws -> (Int, AsyncThrowingStream<Data, Error>) {
        guard request.url?.path == "/api/bridge/stream" else { throw TransportError.cannotConnect }
        if keyRefused { return (403, AsyncThrowingStream { $0.finish() }) }
        lock.lock()
        let answer = _streamAnswers.isEmpty ? StreamAnswer.unreachable : _streamAnswers.removeFirst()
        lock.unlock()
        switch answer {
        case let .status(status): return (status, AsyncThrowingStream { $0.finish() })
        case let .body(data):
            return (200, AsyncThrowingStream { $0.yield(data); $0.finish() })
        case let .scripted(stream): return (200, stream.body)
        case .unreachable: throw TransportError.cannotConnect
        }
    }
}

@MainActor
final class BridgeTests: XCTestCase {
    /// Polling only (the panel stream is not under test); the bridge reconnects within tens of milliseconds.
    let fast = RetryPolicy(pollInterval: 0.05, initialBackoff: 0.05, maxBackoff: 0.1, streamEnabled: false,
                           refreshIntervals: [.config: 60, .approvals: 60, .quotas: 60, .work: 60],
                           bridge: BridgeTiming(idleTimeout: 2, reopenDelay: 0.05, initialBackoff: 0.05, maxBackoff: 0.1,
                                                refusedRetry: 0.2))

    var connections: [HostConnection] = []

    override func tearDown() async throws {
        connections.forEach { $0.invalidate() }
        connections = []
    }

    func makeConnection(_ agent: BridgeAgent, receive: Bool = true, clipboard: RecordingClipboard,
                        creds: HostCredentials = credentials(), transports: Box<[FakeTransport]>? = nil) -> HostConnection {
        let factory: TransportFactory = { pin, _ in
            let transport = FakeTransport(pin: pin, handler: { try agent.handle($0) }, streamHandler: { try agent.openStream($0) })
            transports?.value.append(transport)
            return transport
        }
        let connection = HostConnection(credentials: creds, makeTransport: factory, identity: .test, policy: fast,
                                        clipboard: clipboard, bridgePreferences: MemoryBridgePreferences([creds.id: receive]))
        connections.append(connection)
        return connection
    }

    // MARK: - Decoding

    func testSettingsFromStockLinuxConfigAndMacConfig() throws {
        let linux = try AgentStateDecoder.decode(AgentConfig.self, from: Fixture.data("stock-0.10.19/state/config.json"))
        XCTAssertEqual(BridgeSettings(config: linux.config), BridgeSettings(clipboard: false, supported: false))
        let mac = try AgentStateDecoder.decode(AgentConfig.self, from: Fixture.data("synthetic/bridge/config-mac-on.json"))
        XCTAssertEqual(BridgeSettings(config: mac.config), BridgeSettings(clipboard: true, supported: true))
        XCTAssertNil(BridgeSettings(config: .object(["pages": .array([])])), "an agent without bridge settings")
    }

    func testParserKeepsEventIDsAndFixtureFramesDecode() throws {
        var parser = SSEParser()
        let frames = parser.feed(try Fixture.data("synthetic/bridge/stream.sse"))
        XCTAssertEqual(frames.map(\.id), ["7", "8", "9"])
        XCTAssertEqual(frames.compactMap(BridgeClipboardEvent.parse).map(\.text),
                       ["hello from the Mac", "line one\nline two é😀"])
        XCTAssertTrue(BridgeClipboardEvent.isValidEventID("8"))
        XCTAssertFalse(BridgeClipboardEvent.isValidEventID("-1"))
        XCTAssertFalse(BridgeClipboardEvent.isValidEventID(""))
        XCTAssertFalse(BridgeClipboardEvent.isValidEventID("1234567890123456789"))
    }

    func testRequestsCarryKeyLastEventIDAndNoOrigin() throws {
        let stream = try XCTUnwrap(AgentRequest.bridgeStream(host: "10.0.0.2", port: 18766, token: "FIXTURE-TOKEN-bridge",
                                                            identity: .test, lastEventID: "8"))
        XCTAssertEqual(stream.url?.absoluteString, "https://10.0.0.2:18766/api/bridge/stream")
        XCTAssertEqual(stream.value(forHTTPHeaderField: "Last-Event-ID"), "8")
        XCTAssertEqual(stream.value(forHTTPHeaderField: "Authorization"), "Bearer FIXTURE-TOKEN-bridge")
        XCTAssertNil(stream.value(forHTTPHeaderField: "Origin"))
        XCTAssertEqual(stream.timeoutInterval, 40, "the agent pings only every 15 s")
        let noID = AgentRequest.bridgeStream(host: "10.0.0.2", port: 18766, token: "t", identity: .test, lastEventID: "x")
        XCTAssertNil(noID?.value(forHTTPHeaderField: "Last-Event-ID"))

        let post = try XCTUnwrap(AgentRequest.bridgeClipboard(host: "10.0.0.2", port: 18766, token: "t", identity: .test,
                                                             text: "a \"quoted\"\nline"))
        XCTAssertEqual(post.httpMethod, "POST")
        XCTAssertNil(post.value(forHTTPHeaderField: "Origin"))
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(post.httpBody)) as? [String: String]
        XCTAssertEqual(body, ["text": "a \"quoted\"\nline"])
        XCTAssertEqual(post.value(forHTTPHeaderField: "X-PhoneBox-Device"), ClientIdentity.test.deviceID)
    }

    // MARK: - Mac → phone

    func testStreamFixtureLandsOnClipboardAndReconnectSendsLastEventID() async throws {
        let agent = BridgeAgent(config: try Fixture.data("synthetic/bridge/config-mac-on.json"))
        let live = ScriptedStream()
        agent.queue(.body(try Fixture.data("synthetic/bridge/stream.sse")), .scripted(live))
        let clipboard = RecordingClipboard()
        let transports = Box<[FakeTransport]>([])
        let connection = makeConnection(agent, clipboard: clipboard, transports: transports)
        connection.start()

        await waitUntil("the replayed copies are on the clipboard") { clipboard.strings.count == 2 }
        XCTAssertEqual(clipboard.strings, ["hello from the Mac", "line one\nline two é😀"])
        // the fixture body ended: the bridge reconnects with the last id it saw (9, the unknown event's)
        await waitUntil("reconnected") { connection.bridge.receiveStatus == .connected && transports.value[0].streamRequests.count == 2 }
        let requests = transports.value[0].streamRequests
        XCTAssertNil(requests[0].value(forHTTPHeaderField: "Last-Event-ID"))
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "Last-Event-ID"), "9")

        live.send("id: 10\nevent: clipboard\ndata: {\"seq\":10,\"text\":\"live copy\"}\n\n")
        await waitUntil("live copy") { clipboard.strings.last == "live copy" }
        XCTAssertEqual(connection.bridge.receivedCount, 3)
        XCTAssertEqual(connection.bridge.lastReceived?.characters, 9)
        XCTAssertTrue(transports.value[0].sentRequests.allSatisfy { $0.httpMethod == "GET" }, "receiving sends no POST")
    }

    func testBackgroundPausesAndReturnReplaysFromLastID() async throws {
        let agent = BridgeAgent(config: try Fixture.data("synthetic/bridge/config-mac-on.json"))
        let live = ScriptedStream()
        agent.queue(.scripted(live))
        let clipboard = RecordingClipboard()
        let transports = Box<[FakeTransport]>([])
        let connection = makeConnection(agent, clipboard: clipboard, transports: transports)
        connection.start()
        await waitUntil("connected") { connection.bridge.receiveStatus == .connected }
        live.send("id: 4\nevent: clipboard\ndata: {\"seq\":4,\"text\":\"one\"}\n\n")
        await waitUntil("one") { clipboard.strings == ["one"] }

        connection.stop() // the app left the foreground
        XCTAssertEqual(connection.bridge.receiveStatus, .paused)
        live.send("id: 5\nevent: clipboard\ndata: {\"seq\":5,\"text\":\"while away\"}\n\n")
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(clipboard.strings, ["one"], "nothing is written while the app is not in front")

        agent.queue(.body(Data("id: 5\nevent: clipboard\ndata: {\"seq\":5,\"text\":\"while away\"}\n\n".utf8)))
        connection.start()
        await waitUntil("replayed on return") { clipboard.strings == ["one", "while away"] }
        XCTAssertEqual(transports.value[0].streamRequests.last?.value(forHTTPHeaderField: "Last-Event-ID"), "4")
    }

    func testPhoneSwitchOffAsksNothing() async throws {
        let agent = BridgeAgent(config: try Fixture.data("synthetic/bridge/config-mac-on.json"))
        agent.queue(.body(try Fixture.data("synthetic/bridge/stream.sse")))
        let clipboard = RecordingClipboard()
        let transports = Box<[FakeTransport]>([])
        let connection = makeConnection(agent, receive: false, clipboard: clipboard, transports: transports)
        connection.start()
        await waitUntil("config loaded") { connection.session.config != nil }
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(connection.bridge.receiveStatus, .phoneOff)
        XCTAssertTrue(transports.value[0].streamRequests.isEmpty)

        connection.bridge.setReceiveEnabled(true)
        await waitUntil("copies arrive once switched on") { clipboard.strings.count == 2 }
    }

    func testConfigSaysOffOrUnsupportedWithoutAsking() async throws {
        let off = BridgeAgent(config: try Fixture.data("synthetic/bridge/config-mac-off.json"))
        let offTransports = Box<[FakeTransport]>([])
        let offConnection = makeConnection(off, clipboard: RecordingClipboard(), transports: offTransports)
        let linux = BridgeAgent(config: try Fixture.data("stock-0.10.19/state/config.json"))
        let linuxTransports = Box<[FakeTransport]>([])
        let linuxConnection = makeConnection(linux, clipboard: RecordingClipboard(),
                                             creds: credentials(name: "Linux", fingerprint: String(repeating: "b", count: 64)),
                                             transports: linuxTransports)
        offConnection.start()
        linuxConnection.start()
        await waitUntil("off") { offConnection.bridge.receiveStatus == .macOff }
        await waitUntil("not supported") { linuxConnection.bridge.receiveStatus == .notSupported }
        XCTAssertTrue(offTransports.value[0].streamRequests.isEmpty)
        XCTAssertTrue(linuxTransports.value[0].streamRequests.isEmpty)
        linuxConnection.bridge.setReceiveEnabled(false)
        XCTAssertEqual(linuxConnection.bridge.receiveStatus, .notSupported, "no bridge, whatever this phone's switch is")

        // the owner turns sharing on: the config reloads (cfgVersion changed) and the stream opens
        off.config = try Fixture.data("synthetic/bridge/config-mac-on.json")
        off.queue(.scripted(ScriptedStream()))
        offConnection.reloadConfigSoon()
        await waitUntil("connected after the switch") { offConnection.bridge.receiveStatus == .connected }
    }

    func testRefusalsShowTheirStates() async throws {
        // An agent that does not report bridge settings: the stream's answer decides.
        let noBridge = Data(#"{"version":"v","config":{"pages":[]}}"#.utf8)
        for (status, expected) in [(403, BridgeReceiveStatus.macOff), (501, .notSupported), (404, .notSupported), (401, .pairAgain)] {
            let agent = BridgeAgent(config: noBridge)
            agent.queue(.status(status))
            let connection = makeConnection(agent, clipboard: RecordingClipboard(),
                                            creds: credentials(name: "\(status)", fingerprint: String(repeating: "\(status % 10)", count: 64)))
            connection.start()
            await waitUntil("\(status) → \(expected)") { connection.bridge.receiveStatus == expected }
        }
    }

    func testMacOffStreamRecoversAfterRefusedRetry() async throws {
        let agent = BridgeAgent(config: Data(#"{"version":"v","config":{}}"#.utf8))
        agent.queue(.status(403), .scripted(ScriptedStream()))
        let connection = makeConnection(agent, clipboard: RecordingClipboard())
        connection.start()
        await waitUntil("off") { connection.bridge.receiveStatus == .macOff }
        await waitUntil("asked again and connected") { connection.bridge.receiveStatus == .connected }
    }

    func testTwoHostsKeepTheirOwnEventIDs() async throws {
        let a = BridgeAgent(config: try Fixture.data("synthetic/bridge/config-mac-on.json"))
        let b = BridgeAgent(config: try Fixture.data("synthetic/bridge/config-mac-on.json"))
        a.queue(.body(Data("id: 30\nevent: clipboard\ndata: {\"seq\":30,\"text\":\"from A\"}\n\n".utf8)), .scripted(ScriptedStream()))
        b.queue(.body(Data("id: 2\nevent: clipboard\ndata: {\"seq\":2,\"text\":\"from B\"}\n\n".utf8)), .scripted(ScriptedStream()))
        let clipboard = RecordingClipboard()
        let ta = Box<[FakeTransport]>([]), tb = Box<[FakeTransport]>([])
        let hostA = makeConnection(a, clipboard: clipboard, creds: credentials(name: "A"), transports: ta)
        let hostB = makeConnection(b, clipboard: clipboard, creds: credentials(name: "B", fingerprint: String(repeating: "e", count: 64)), transports: tb)
        hostA.start(); hostB.start()
        await waitUntil("both reconnected") { ta.value[0].streamRequests.count == 2 && tb.value[0].streamRequests.count == 2 }
        XCTAssertEqual(Set(clipboard.strings), ["from A", "from B"])
        XCTAssertEqual(ta.value[0].streamRequests[1].value(forHTTPHeaderField: "Last-Event-ID"), "30")
        XCTAssertEqual(tb.value[0].streamRequests[1].value(forHTTPHeaderField: "Last-Event-ID"), "2")
    }

    func testStockLinuxAgentRefusesWith501() async throws {
        // Recorded from stock 0.10.19 (linux-x64): both bridge routes answer 501 with this body.
        let body = try Fixture.data("stock-0.10.19/bridge/stream-501-linux.json")
        XCTAssertEqual(try JSONSerialization.jsonObject(with: body) as? [String: String], ["error": "not supported on this system"])
        let agent = BridgeAgent(config: Data(#"{"version":"v","config":{}}"#.utf8))
        agent.queue(.status(501))
        agent.answerPosts(.success(501))
        let connection = makeConnection(agent, clipboard: RecordingClipboard())
        connection.start()
        await waitUntil("not supported") { connection.bridge.receiveStatus == .notSupported }
        let sent = await connection.bridge.send("hello")
        XCTAssertEqual(sent, .notSupported)
    }

    func testRevokedKeyIsPairAgainNotMacOff() async throws {
        let agent = BridgeAgent(config: try Fixture.data("synthetic/bridge/config-mac-on.json"))
        let live = ScriptedStream()
        agent.queue(.scripted(live))
        let connection = makeConnection(agent, clipboard: RecordingClipboard())
        connection.start()
        await waitUntil("connected") { connection.bridge.receiveStatus == .connected }
        agent.keyRefused = true // re-paired elsewhere: the stock agent answers 403 to every request
        live.end()
        await waitUntil("host refused") { connection.health.unauthorized }
        await waitUntil("pair again") { connection.bridge.receiveStatus == .pairAgain }

        // While the key still looks refused, a confirmed "off" answer to a send is the switch, not the key.
        agent.answerPosts(.success(403))
        let sent = await connection.bridge.send("hello")
        XCTAssertEqual(sent, .macOff)

        // Refused, then the computer leaves the network: no longer "Pair Again"; back on it, the stream reopens.
        agent.keyRefused = false
        agent.unreachable = true
        await waitUntil("not pair again while offline") { connection.bridge.receiveStatus != .pairAgain }
        agent.queue(.scripted(ScriptedStream()))
        agent.unreachable = false
        await waitUntil("connected again") { connection.bridge.receiveStatus == .connected }
    }

    func testKeyRefusedBeforeLaunchShowsPairAgainWithoutAsking() async throws {
        let agent = BridgeAgent(config: try Fixture.data("synthetic/bridge/config-mac-on.json"))
        agent.keyRefused = true
        let transports = Box<[FakeTransport]>([])
        let connection = makeConnection(agent, clipboard: RecordingClipboard(), transports: transports)
        connection.start()
        await waitUntil("pair again") { connection.bridge.receiveStatus == .pairAgain }
        XCTAssertTrue(transports.value[0].streamRequests.isEmpty)

        agent.keyRefused = false // paired again on the computer with the same key
        agent.queue(.scripted(ScriptedStream()))
        await waitUntil("connected once the host answers") { connection.bridge.receiveStatus == .connected }
    }

    func testSendTells403OffFromRefusedKey() {
        XCTAssertEqual(BridgeSendResult(status: 403, body: Data(#"{"error":"off"}"#.utf8)), .macOff)
        XCTAssertEqual(BridgeSendResult(status: 403, body: Data()), .pairAgain, "stock 0.10.19: a wrong key gets an empty 403")
        XCTAssertEqual(BridgeSendResult(status: 403, body: Data(#"{"error":"not allowed here"}"#.utf8)), .pairAgain)
        XCTAssertEqual(BridgeSendResult(status: 501, body: Data()), .notSupported)
    }

    func testForgettingAHostClearsItsReceiveSwitch() throws {
        let creds = credentials()
        let prefs = MemoryBridgePreferences([creds.id: true])
        let registry = HostRegistry(store: InMemoryCredentialStore([creds]), makeTransport: { pin, _ in
            FakeTransport(pin: pin, handler: { _ in (404, Data()) })
        }, identity: .test, policy: fast, bridgePreferences: prefs)
        registry.load()
        try registry.remove(creds.id)
        XCTAssertEqual(prefs.receiveEnabled(for: creds.id), false, "pairing it again must not resume clipboard writes")
    }

    // MARK: - Phone → Mac

    func testSendMapsAnswersAndNeverRetries() async throws {
        let agent = BridgeAgent(config: try Fixture.data("synthetic/bridge/config-mac-on.json"))
        let transports = Box<[FakeTransport]>([])
        let connection = makeConnection(agent, receive: false, clipboard: RecordingClipboard(),
                                        creds: credentials(hosts: ["192.168.1.20", "100.64.0.20"]), transports: transports)
        let bridge = connection.bridge
        func posts() -> [URLRequest] { transports.value[0].sentRequests.filter { $0.httpMethod == "POST" } }

        let sent = await bridge.send("hello Mac")
        XCTAssertEqual(sent, .sent)
        if case .finished(.sent, _) = bridge.sendState {} else { XCTFail("send state \(bridge.sendState)") }
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(posts().last?.httpBody)) as? [String: String]
        XCTAssertEqual(body, ["text": "hello Mac"])

        for (status, expected) in [(403, BridgeSendResult.macOff), (501, .notSupported), (401, .pairAgain), (413, .tooLarge), (500, .failed(status: 500))] {
            agent.answerPosts(.success(status))
            let result = await bridge.send("x")
            XCTAssertEqual(result, expected, "HTTP \(status)")
        }

        let before = posts().count
        agent.answerPosts(.failure(.timedOut))
        let timedOut = await bridge.send("maybe arrived")
        XCTAssertEqual(timedOut, .unknown)
        XCTAssertEqual(posts().count, before + 1, "a POST that may have arrived is not sent again, not even to the second address")

        agent.answerPosts(.failure(.cannotConnect))
        if case .unreachable = await bridge.send("nobody home") {} else { XCTFail("expected unreachable") }
        XCTAssertEqual(posts().count, before + 2, "one attempt only")

        let empty = await bridge.send("  \n")
        XCTAssertEqual(empty, .nothingToSend)
        let huge = await bridge.send(String(repeating: "é", count: BridgeText.maxBytes / 2 + 1))
        XCTAssertEqual(huge, .tooLarge)
        XCTAssertEqual(posts().count, before + 2, "refused texts are not sent")
    }
}

final class Box<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}

final class SharedStorageTests: XCTestCase {
    func testDeviceIDMovesIntoSharedSuiteAndStaysTheSame() throws {
        let legacyName = "ndp.tests.legacy.\(UUID().uuidString)", sharedName = "ndp.tests.shared.\(UUID().uuidString)"
        let legacy = try XCTUnwrap(UserDefaults(suiteName: legacyName)), shared = try XCTUnwrap(UserDefaults(suiteName: sharedName))
        defer { legacy.removePersistentDomain(forName: legacyName); shared.removePersistentDomain(forName: sharedName) }
        legacy.set("0123456789abcdef0123456789abcdef", forKey: "deviceID")
        XCTAssertEqual(SharedStorage.deviceID(shared: shared, legacy: legacy), "0123456789abcdef0123456789abcdef")
        XCTAssertEqual(shared.string(forKey: "deviceID"), "0123456789abcdef0123456789abcdef")
        // the extension has only the shared suite and sees the same id
        XCTAssertEqual(SharedStorage.deviceID(shared: shared, legacy: nil), "0123456789abcdef0123456789abcdef")
    }

    func testBridgePreferencesArePerHost() throws {
        let name = "ndp.tests.bridge.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = UserDefaultsBridgePreferences(defaults: defaults)
        let a = HostID(String(repeating: "a", count: 64)), b = HostID(String(repeating: "b", count: 64))
        XCTAssertNil(prefs.receiveEnabled(for: a))
        prefs.setReceiveEnabled(true, for: a)
        XCTAssertEqual(prefs.receiveEnabled(for: a), true)
        XCTAssertNil(prefs.receiveEnabled(for: b))
    }
}
