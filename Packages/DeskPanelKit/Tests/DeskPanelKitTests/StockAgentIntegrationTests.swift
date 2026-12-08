import XCTest
@testable import DeskPanelKit

/// Pairs with a real, stock PhoneBox agent, reads `/api/state` through the production `PinnedSession`, then runs the
/// live connection: `/api/stream` over the pinned session, config, push, approvals and quotas.
/// Skipped unless `NDP_STOCK_PAIR_LINK` holds a fresh pairing link (the agent's `POST /api/pair/start` "link";
/// codes expire after five minutes and work once). With `NDP_STOCK_EVENT_TITLE`, it also waits for a notification
/// with that title to arrive (send it from the agent's machine with `POST /api/notify` while the test runs).
/// See AGENTS.md › Proof › Stock agent.
final class StockAgentIntegrationTests: XCTestCase {
    func testPairsAndReadsStateFromStockAgent() async throws {
        #if canImport(Security)
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["NDP_STOCK_PAIR_LINK"] ?? env["TEST_RUNNER_NDP_STOCK_PAIR_LINK"], !raw.isEmpty else {
            throw XCTSkip("NDP_STOCK_PAIR_LINK is not set")
        }
        let link = try XCTUnwrap(PairLink(urlString: raw), "not a pairing link")
        let identity = ClientIdentity(appVersion: "0.1.0-integration", deviceID: "ndpintegrationtest", model: "integration")

        let creds = try await PairingClient(makeTransport: PinnedSession.pairingFactory, identity: identity).claim(link)
        XCTAssertEqual(creds.fingerprint, link.fingerprint)
        XCTAssertFalse(creds.token.isEmpty)

        // A pin that does not match must refuse the connection before anything is sent.
        let wrong = PairLink(computerName: link.computerName, fingerprint: String(repeating: "0", count: 64), port: link.port, hosts: link.hosts, code: link.code)
        do {
            _ = try await PairingClient(makeTransport: PinnedSession.factory, identity: identity).claim(wrong)
            XCTFail("a wrong pin must not connect")
        } catch {
            XCTAssertEqual(error as? PairingError, .wrongCertificate(computer: link.computerName))
        }

        let connection = await HostConnection(credentials: creds, makeTransport: PinnedSession.factory, identity: identity)
        _ = await connection.pollOnce()
        try await Task.sleep(nanoseconds: 1_500_000_000)
        _ = await connection.pollOnce()
        let state = await connection.state
        let phase = await connection.phase(at: Date())
        let error = await connection.lastError
        XCTAssertEqual(phase, .online, error ?? "")
        let pc = try XCTUnwrap(state?.pc)
        XCTAssertNotNil(pc.cpu)
        XCTAssertNotNil(pc.ramTotalGb)
        XCTAssertNotNil(pc.seq)
        let points = await connection.history.points.count
        XCTAssertEqual(points, 2, "two distinct samples a second apart")

        // A wrong token is refused by the agent.
        var bad = creds
        bad.token = "not-the-token"
        let refused = await HostConnection(credentials: bad, makeTransport: PinnedSession.factory, identity: identity)
        _ = await refused.pollOnce()
        let refusedPhase = await refused.phase(at: Date())
        XCTAssertEqual(refusedPhase, .unauthorized)
        await refused.invalidate()
        print("STOCK-AGENT host=\(state?.host ?? "?") os=\(state?.os ?? "?") cpu=\(pc.cpu ?? -1) seq=\(pc.seq ?? -1)")

        // The raw stream through the pinned session: a state frame arrives within two seconds.
        let streamRequest = try XCTUnwrap(AgentRequest.stream(host: creds.hosts[0], port: creds.port, token: creds.token, identity: identity))
        let transport = PinnedSession(pin: creds.fingerprint, timeout: AgentRequest.stateTimeout)
        do {
            let (response, body) = try await transport.openStream(streamRequest)
            XCTAssertEqual(response.statusCode, 200)
            var parser = SSEParser()
            var names: [String] = []
            for try await chunk in body {
                names += parser.feed(chunk).map(\.event)
                if names.contains("state") { break }
            }
            XCTAssertTrue(names.contains("state"), "frames: \(names)")
        } catch {
            XCTFail("stream: \(error)")
        }
        transport.invalidate()

        try await checkLiveConnection(connection, eventTitle: env["NDP_STOCK_EVENT_TITLE"] ?? env["TEST_RUNNER_NDP_STOCK_EVENT_TITLE"])
        await connection.invalidate()
        try await checkCableRelay(creds, identity: identity)
        #else
        throw XCTSkip("needs Security")
        #endif
    }

    /// The USB relay against the stock agent: a test dialer stands in for usbmuxd and joins pipes to the agent's
    /// Wi-Fi listener, as `IosUsbBridge` does. Pinned TLS and the Bearer token run through the pipes; the connection
    /// prefers them over Wi-Fi and falls back to Wi-Fi when the dialer stops.
    @MainActor
    private func checkCableRelay(_ creds: HostCredentials, identity: ClientIdentity) async throws {
        #if canImport(Network)
        let relay = USBRelay(port: 0)
        let connection = HostConnection(credentials: creds, makeTransport: PinnedSession.factory,
                                        makeCableLink: relay.linkFactory, identity: identity)
        connection.start()
        defer { connection.invalidate() }
        var deadline = Date().addingTimeInterval(10)
        while relay.listeningPort == nil, Date() < deadline { try await Task.sleep(nanoseconds: 50_000_000) }
        let relayPort = try XCTUnwrap(relay.listeningPort)
        let dialer = TestDialer(relayPort: relayPort, agentHost: creds.hosts[0], agentPort: UInt16(creds.port), token: creds.token)
        dialer.start(pipes: 6)
        defer { dialer.stop() }

        deadline = Date().addingTimeInterval(15)
        while !(connection.activeRoute == .cable && connection.isStreaming(at: Date())), Date() < deadline {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertTrue(connection.isCableConnected)
        XCTAssertEqual(connection.activeRoute, .cable, connection.lastError ?? "")
        XCTAssertTrue(connection.isStreaming(at: Date()), "the stream runs over the cable")
        let samples = connection.history.points.count
        try await Task.sleep(nanoseconds: 2_000_000_000)
        XCTAssertEqual(connection.activeRoute, .cable, "nothing moved back to Wi-Fi while the cable is up")
        XCTAssertGreaterThan(connection.history.points.count, samples, "fresh samples over the cable")
        XCTAssertGreaterThan(dialer.relayedBytes, 0)
        print("STOCK-AGENT-USB route=cable stream=\(connection.streamStatus.rawValue) relays=\(dialer.relayCount) "
              + "bytes=\(dialer.relayedBytes) samples=\(connection.history.points.count)")

        dialer.stop() // unplugged
        deadline = Date().addingTimeInterval(15)
        while !(connection.activeRoute == .network(creds.hosts[0]) && connection.isStreaming(at: Date())), Date() < deadline {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertFalse(connection.isCableConnected)
        XCTAssertEqual(connection.activeRoute, .network(creds.hosts[0]))
        XCTAssertTrue(connection.isStreaming(at: Date()), "the stream is back on Wi-Fi")
        XCTAssertEqual(connection.phase(at: Date()), .online)
        print("STOCK-AGENT-USB-FALLBACK route=wifi stream=\(connection.streamStatus.rawValue) phase=\(connection.phase(at: Date()).rawValue)")
        #endif
    }

    @MainActor
    private func checkLiveConnection(_ connection: HostConnection, eventTitle: String?) async throws {
        connection.start()
        defer { connection.stop() }
        let deadline = Date().addingTimeInterval(eventTitle == nil ? 10 : 40)
        func done() -> Bool {
            let streaming = connection.isStreaming(at: Date())
            let loaded = connection.session.config != nil && connection.session.push != nil
                && connection.session.approvals != nil && connection.session.quotas != nil
            let event = eventTitle.map { title in connection.session.recentEvents.contains { $0.data?["title"]?.stringValue == title } } ?? true
            return streaming && loaded && event
        }
        while !done(), Date() < deadline { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertEqual(connection.streamStatus, .open, connection.lastError ?? "")
        XCTAssertTrue(connection.isStreaming(at: Date()), "state frames arrive on the stream")
        XCTAssertEqual(connection.session.config?.version, connection.session.state?.cfgVersion, "config matches cfgVersion")
        XCTAssertEqual(connection.session.push?.version, connection.session.state?.pushVersion)
        XCTAssertNotNil(connection.session.approvals)
        XCTAssertNotNil(connection.session.quotas)
        if let eventTitle {
            XCTAssertTrue(connection.session.recentEvents.contains { $0.data?["title"]?.stringValue == eventTitle },
                          "the notification arrived")
        }
        print("STOCK-AGENT-STREAM status=\(connection.streamStatus.rawValue) cfgVersion=\(connection.session.config?.version ?? "-") "
              + "pushVersion=\(connection.session.push?.version ?? -1) events=\(connection.session.recentEvents.map(\.kind)) "
              + "samples=\(connection.history.points.count)")
    }
}
