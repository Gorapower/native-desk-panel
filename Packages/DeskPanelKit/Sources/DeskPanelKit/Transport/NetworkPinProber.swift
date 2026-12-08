#if canImport(Network) && canImport(Security) && canImport(CryptoKit) && canImport(Darwin)
import Darwin
import Foundation
import Network
import Security

/// Probes one address with a bare TLS handshake (Network framework) and accepts it only when the leaf certificate's
/// SHA-256 equals the pin. The connection is closed as soon as the handshake ends: no HTTP request is sent, so the
/// token never leaves the device while searching.
public struct NetworkPinProber: PinProber {
    /// The whole attempt (TCP connect and TLS handshake). Android allows 0.4 s to connect and 2 s for the handshake.
    public var timeout: TimeInterval

    public init(timeout: TimeInterval = 2.4) {
        self.timeout = timeout
    }

    public func answers(host: String, port: Int, pin: String) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)), port > 0 else { return false }
        let attempt = ProbeAttempt(host: host, port: nwPort, pin: pin.lowercased(), timeout: timeout)
        return await withTaskCancellationHandler {
            await attempt.run()
        } onCancel: {
            attempt.finish(false)
        }
    }
}

private final class ProbeAttempt: @unchecked Sendable {
    private let lock = NSLock()
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let timeout: TimeInterval
    private var continuation: CheckedContinuation<Bool, Never>?
    private var result: Bool?
    private let matched: MatchFlag

    init(host: String, port: NWEndpoint.Port, pin: String, timeout: TimeInterval) {
        self.timeout = timeout
        let queue = DispatchQueue(label: "io.github.gorapower.nativedeskpanel.probe")
        self.queue = queue
        let matched = MatchFlag()
        self.matched = matched
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, complete in
            let secTrust = sec_trust_copy_ref(trust).takeRetainedValue()
            let leaf = (SecTrustCopyCertificateChain(secTrust) as? [SecCertificate])?.first
            let matches = leaf.map { PinnedTrustDelegate.sha256Hex(of: $0) == pin } ?? false
            if matches { matched.set() }
            complete(matches)
        }, queue)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = max(1, Int(timeout.rounded(.up)))
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.prohibitedInterfaceTypes = [.cellular]
        connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: parameters)
    }

    func run() async -> Bool {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let result {
                lock.unlock()
                continuation.resume(returning: result)
                return
            }
            self.continuation = continuation
            lock.unlock()
            connection.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.finish(self.matched.value)
                case .failed, .waiting, .cancelled:
                    self.finish(false)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(false) }
        }
    }

    func finish(_ value: Bool) {
        lock.lock()
        guard result == nil else { lock.unlock(); return }
        result = value
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        connection.stateUpdateHandler = nil
        connection.cancel()
        continuation?.resume(returning: value)
    }
}

private final class MatchFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var matched = false

    func set() { lock.lock(); matched = true; lock.unlock() }
    var value: Bool { lock.lock(); defer { lock.unlock() }; return matched }
}

/// This device's own IPv4 networks on Wi-Fi or Ethernet (`en*` interfaces that are up), private addresses only.
public enum LocalNetworkLinks {
    public static func current() -> [LANLink] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        var links: [LANLink] = []
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let item = entry.pointee
            let flags = Int32(item.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                  let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  let mask = item.ifa_netmask else { continue }
            let name = String(cString: item.ifa_name)
            guard name.hasPrefix("en") else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            let bits = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var raw = ip
            guard inet_ntop(AF_INET, &raw, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            let text = String(cString: buffer)
            guard AddressRules.isPrivateIPv4(text) else { continue }
            links.append(LANLink(interface: name, address: text, prefixLength: UInt32(bigEndian: bits).nonzeroBitCount))
        }
        return links
    }
}
#endif
