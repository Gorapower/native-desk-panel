import Foundation
import Observation

/// Asks one address whether it is a paired computer.
public protocol PinProber: Sendable {
    /// True when `host:port` completes a TLS handshake with the certificate whose SHA-256 is `pin`. Nothing is sent
    /// after the handshake: no request and never the token.
    func answers(host: String, port: Int, pin: String) async -> Bool
}

/// Searches this device's own network for a paired computer that moved to another address (feature PT-6), as the
/// stock Android panel does: only private subnets of this device's Wi-Fi or Ethernet links, never more than the /24
/// around this device, `AddressRules.searchProbes` addresses at a time, and only the address showing the pinned
/// certificate counts. The token is never sent while searching.
///
/// One search runs at a time for the whole app. The automatic search is off by default (probing every address of a
/// network can trip alarms on office and school networks); a search the user starts works without it. Automatic
/// searches wait for `SearchBackOff`.
@MainActor
@Observable
public final class AddressSearch {
    /// The app-wide switch for searching on its own when every address of a shown computer fails.
    public var searchesAutomatically: Bool {
        didSet { if oldValue != searchesAutomatically { onSwitchChange(searchesAutomatically) } }
    }
    /// The computer being searched for, if any.
    public private(set) var searching: HostID?

    @ObservationIgnored private let prober: any PinProber
    @ObservationIgnored private let links: @Sendable () -> [LANLink]
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let onSwitchChange: (Bool) -> Void
    @ObservationIgnored private var backOff = SearchBackOff()
    @ObservationIgnored private var running: (id: HostID, task: Task<String?, Never>)?

    public init(
        prober: any PinProber,
        links: @escaping @Sendable () -> [LANLink],
        searchesAutomatically: Bool = false,
        onSwitchChange: @escaping (Bool) -> Void = { _ in },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.prober = prober
        self.links = links
        self.searchesAutomatically = searchesAutomatically
        self.onSwitchChange = onSwitchChange
        self.now = now
    }

    /// Searches for `credentials`' computer and returns the address that showed its certificate.
    ///
    /// A search the user asked for (`automatic: false`) always runs: if one for the same computer is running it waits
    /// for that one, if one for another computer is running it waits for it to end first, so "not found" is only said
    /// after a search for this computer finished. An automatic search runs only with the switch on, when this device
    /// has a private network and the back-off allows it, and never waits for another search.
    public func search(for credentials: HostCredentials, automatic: Bool) async -> String? {
        for _ in 0..<3 { // a few turns at most: another automatic search may start in between
            if let running {
                if running.id == credentials.id { return await running.task.value }
                if automatic { return nil }
                _ = await running.task.value
                continue
            }
            return await start(credentials, automatic: automatic)
        }
        return nil
    }

    /// Whether an automatic search would start now (switch on and back-off elapsed); for tests and the UI.
    public func mayStartAutomatically() -> Bool {
        guard searchesAutomatically, running == nil else { return false }
        let current = links()
        guard !current.isEmpty else { return false }
        var copy = backOff
        return copy.mayStart(network: AddressRules.networkKey(current), at: now())
    }

    private func start(_ credentials: HostCredentials, automatic: Bool) async -> String? {
        if automatic, !searchesAutomatically { return nil }
        let current = links()
        let network = AddressRules.networkKey(current)
        if automatic, current.isEmpty || !backOff.mayStart(network: network, at: now()) { return nil }
        backOff.started(at: now())

        let own = Set(current.map(\.address))
        var seen = Set<String>()
        let candidates = current
            .flatMap { AddressRules.searchCandidates(own: $0.address, prefixLength: $0.prefixLength, paired: credentials.hosts) }
            .filter { !own.contains($0) && seen.insert($0).inserted }
        let prober = self.prober
        let port = credentials.port
        let pin = credentials.fingerprint
        let task = Task.detached(priority: .utility) {
            await Self.probe(candidates, port: port, pin: pin, prober: prober, width: AddressRules.searchProbes)
        }
        running = (credentials.id, task)
        searching = credentials.id
        let found = await task.value
        backOff.finished(network: network, found: found != nil)
        running = nil
        searching = nil
        return found
    }

    /// Asks `candidates` `width` at a time; the first that shows the pinned certificate wins and the rest are cancelled.
    nonisolated static func probe(_ candidates: [String], port: Int, pin: String, prober: any PinProber,
                                  width: Int) async -> String? {
        await withTaskGroup(of: String?.self) { group in
            var pending = candidates.makeIterator()
            for _ in 0..<max(width, 1) {
                guard let host = pending.next() else { break }
                group.addTask { await prober.answers(host: host, port: port, pin: pin) ? host : nil }
            }
            while let result = await group.next() {
                if let found = result {
                    group.cancelAll()
                    return found
                }
                if let host = pending.next() {
                    group.addTask { await prober.answers(host: host, port: port, pin: pin) ? host : nil }
                }
            }
            return nil
        }
    }
}

/// A prober that never finds anything (tests, previews, platforms without the Network framework).
public struct NoPinProber: PinProber {
    public init() {}
    public func answers(host: String, port: Int, pin: String) async -> Bool { false }
}
