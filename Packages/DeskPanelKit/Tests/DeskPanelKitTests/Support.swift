import Foundation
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

/// A scripted transport: answers requests from a handler and records them.
final class FakeTransport: AgentTransport, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (Int, Data)

    let pin: String
    private let lock = NSLock()
    private var handler: Handler
    private(set) var requests: [URLRequest] = []
    private(set) var invalidated = false

    init(pin: String = "", handler: @escaping Handler) {
        self.pin = pin
        self.handler = handler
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
