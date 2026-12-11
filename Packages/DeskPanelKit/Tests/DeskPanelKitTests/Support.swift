import Foundation
import XCTest
@testable import DeskPanelKit

extension ClientIdentity {
    static let test = ClientIdentity(appVersion: "0.0.0-test", deviceID: "00000000-0000-0000-0000-000000000000", model: "test")
}

enum Fixture {
    static func data(_ path: String) throws -> Data {
        let parts = path.split(separator: "/").map(String.init)
        let name = (parts.last! as NSString).deletingPathExtension
        let ext = (parts.last! as NSString).pathExtension
        let dir = (["Fixtures"] + parts.dropLast()).joined(separator: "/")
        guard let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: dir) else {
            throw NSError(domain: "Fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "missing fixture \(path)"])
        }
        return try Data(contentsOf: url)
    }

    static func json(_ path: String) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: data(path)) as! [String: Any]
    }

    static let stockFingerprint = "27da41730243c57fe9fec875a6743228be25af9272a2e5a94876da5b7daaa910"
}

/// A scripted transport: answers requests from a handler and records them. Streams (`openStream`) come from
/// `streamHandler`; without one, opening a stream fails like an unreachable host.
final class FakeTransport: AgentTransport, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (Int, Data)
    typealias StreamHandler = @Sendable (URLRequest) throws -> (Int, AsyncThrowingStream<Data, Error>)

    let pin: String
    private let lock = NSLock()
    private var handler: Handler
    private var streamHandler: StreamHandler?
    private(set) var requests: [URLRequest] = []
    private var streamRequestLog: [URLRequest] = []
    private(set) var invalidated = false

    init(pin: String = "", handler: @escaping Handler, streamHandler: StreamHandler? = nil) {
        self.pin = pin
        self.handler = handler
        self.streamHandler = streamHandler
    }

    func setStreamHandler(_ handler: StreamHandler?) {
        lock.lock(); streamHandler = handler; lock.unlock()
    }

    var streamRequests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return streamRequestLog }

    /// GETs sent to `path` (query included in the match when given).
    func sent(_ pathAndQuery: String) -> [URLRequest] {
        sentRequests.filter { request in
            guard let url = request.url else { return false }
            let full = url.path + (url.query.map { "?" + $0 } ?? "")
            return pathAndQuery.contains("?") ? full == pathAndQuery : url.path == pathAndQuery
        }
    }

    private func recordStream(_ request: URLRequest) -> StreamHandler? {
        lock.lock(); defer { lock.unlock() }
        streamRequestLog.append(request)
        return streamHandler
    }

    func openStream(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        let handler = recordStream(request)
        guard let handler else { throw TransportError.cannotConnect }
        let (status, body) = try handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
        return (response, body)
    }

    func setHandler(_ handler: @escaping Handler) {
        lock.lock(); self.handler = handler; lock.unlock()
    }

    var sentRequests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return requests }

    private func record(_ request: URLRequest) -> Handler {
        lock.lock(); defer { lock.unlock() }
        requests.append(request)
        return handler
    }

    func send(_ request: URLRequest) async throws -> (HTTPURLResponse, Data) {
        let handler = record(request)
        let (status, body) = try handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        return (response, body)
    }

    func invalidate() { lock.lock(); invalidated = true; lock.unlock() }
}

/// Hands out one FakeTransport per pin, so tests can check that each host got its own.
final class FakeTransportFactory: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var made: [FakeTransport] = []
    let handlerForPin: @Sendable (String) -> FakeTransport.Handler

    init(handlerForPin: @escaping @Sendable (String) -> FakeTransport.Handler) {
        self.handlerForPin = handlerForPin
    }

    var factory: TransportFactory {
        { [self] pin, _ in
            let transport = FakeTransport(pin: pin, handler: handlerForPin(pin))
            lock.lock(); made.append(transport); lock.unlock()
            return transport
        }
    }

    var transports: [FakeTransport] { lock.lock(); defer { lock.unlock() }; return made }
}

/// A clock the tests move by hand.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) { current = start }

    var now: Date { lock.lock(); defer { lock.unlock() }; return current }
    func advance(_ seconds: TimeInterval) { lock.lock(); current = current.addingTimeInterval(seconds); lock.unlock() }
    var closure: @Sendable () -> Date { { [self] in now } }
}

func stateJSON(seq: Int64, cpu: Double = 10, runId: String = "run") -> Data {
    let object: [String: Any] = [
        "ts": 1_796_709_907_361, "host": "fixture", "os": "linux",
        "pc": ["cpu": cpu, "ramUsedGb": 4.0, "ramTotalGb": 16.0, "netDownBps": 1000, "netUpBps": 500,
               "disks": [["name": "/", "usedGb": 10, "totalGb": 100]], "uptimeSec": 100, "seq": seq, "runId": runId],
    ]
    return try! JSONSerialization.data(withJSONObject: object)
}

func credentials(name: String = "Desk", fingerprint: String = Fixture.stockFingerprint,
                 hosts: [String] = ["192.168.1.20"], token: String = "secret-token", pairedAt: Date = Date(timeIntervalSince1970: 0)) -> HostCredentials {
    HostCredentials(name: name, hosts: hosts, port: 18766, token: token, fingerprint: fingerprint, pairedAt: pairedAt)
}

/// One scripted SSE connection: the test writes frames into it and ends or breaks it.
final class ScriptedStream: @unchecked Sendable {
    let body: AsyncThrowingStream<Data, Error>
    private let continuation: AsyncThrowingStream<Data, Error>.Continuation

    init() {
        var c: AsyncThrowingStream<Data, Error>.Continuation!
        body = AsyncThrowingStream { c = $0 }
        continuation = c
    }

    func send(_ text: String) { continuation.yield(Data(text.utf8)) }
    func send(_ data: Data) { continuation.yield(data) }
    func state(_ json: Data) { send("event: state\ndata: " + String(decoding: json, as: UTF8.self) + "\n\n") }
    func event(_ json: String) { send("event: event\ndata: " + json + "\n\n") }
    func end() { continuation.finish() }
    func breakConnection() { continuation.finish(throwing: TransportError.cannotConnect) }
}

/// A state with the fields the live-data rules read.
func liveStateJSON(ts: Int64, evSeq: Int64, seq: Int64? = nil, cfgVersion: String = "cfg-1", pushVersion: Int64 = 1,
                   events: [String] = [], runId: String = "run") -> Data {
    let eventsJSON = "[" + events.joined(separator: ",") + "]"
    let pc = seq.map { #","pc":{"cpu":12,"ramUsedGb":4,"ramTotalGb":16,"seq":\#($0),"runId":"\#(runId)"}"# } ?? ""
    return Data(#"{"ts":\#(ts),"host":"fixture","os":"linux","cfgVersion":"\#(cfgVersion)","pushVersion":\#(pushVersion),"evSeq":\#(evSeq),"events":\#(eventsJSON)\#(pc)}"#.utf8)
}

func eventJSON(_ seq: Int64, kind: String = "notify", title: String? = nil) -> String {
    let title = title ?? "event \(seq)"
    return #"{"seq":\#(seq),"kind":"\#(kind)","data":{"title":"\#(title)"},"at":1796712167211}"#
}

/// Waits (up to `timeout`) until `condition` holds; fails the test otherwise.
@MainActor
func waitUntil(_ what: String, timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line,
               _ condition: @MainActor () -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline {
            XCTFail("timed out waiting for: \(what)", file: file, line: line)
            return
        }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
}

/// Whether the stock agent under test is older than `version`. The stock-agent tests run against v0.10.19 unless
/// `NDP_STOCK_AGENT_VERSION` names another release of the supported range (for example `0.10.13`); routes and fields
/// added after that release are then checked as absent instead of present.
func stockAgentPredates(_ version: String) -> Bool {
    let env = ProcessInfo.processInfo.environment
    guard let raw = env["NDP_STOCK_AGENT_VERSION"] ?? env["TEST_RUNNER_NDP_STOCK_AGENT_VERSION"], !raw.isEmpty else {
        return false
    }
    let parts = { (text: String) in text.split(separator: ".").map { Int($0) ?? 0 } }
    return parts(raw).lexicographicallyPrecedes(parts(version))
}
