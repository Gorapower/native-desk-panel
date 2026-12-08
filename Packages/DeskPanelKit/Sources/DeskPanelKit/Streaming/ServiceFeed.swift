import Foundation
import Observation

/// One host's answer to one integration read (`GET /api/obs`, `/api/discord`, `/api/controls/spotify/state`…),
/// shared by every widget of that host that shows it. Reads while at least one widget watches, every `interval`
/// (which may depend on the last answer, e.g. faster while in a Discord call), backing off up to ten seconds after
/// errors. Reads again shortly after a command. Stops when the last widget leaves.
///
/// Feeds are kept by host and path: `ServiceFeed.for(host, path:)` never hands out another host's feed.
@MainActor
@Observable
public final class ServiceFeed<Value: Decodable & Sendable> {
    public let client: ServiceClient
    public let path: String
    public private(set) var value: Value?
    /// Set when the last read failed; the last value stays shown (dimmed by the widgets).
    public private(set) var lastError: ServiceError?
    /// Phone clock (system uptime, seconds) when `value` arrived: running timers count on from it.
    public private(set) var receivedAt: TimeInterval?
    public private(set) var reads = 0

    @ObservationIgnored private var watchers: Set<UUID> = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let interval: @MainActor (Value?) -> TimeInterval
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private let clock: @Sendable () -> TimeInterval

    public init(client: ServiceClient, path: String,
                interval: @escaping @MainActor (Value?) -> TimeInterval = { _ in 2 },
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep,
                clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.client = client
        self.path = path
        self.interval = interval
        self.sleep = sleep
        self.clock = clock
    }

    /// The feed of `path` on `host`, made on first use with `interval`. Two hosts never share one.
    public static func `for`(_ host: any ServiceHost, path: String,
                             interval: @escaping @MainActor (Value?) -> TimeInterval = { _ in 2 }) -> ServiceFeed<Value> {
        ServiceFeeds.feed(host: host, path: path, type: Value.self) {
            ServiceFeed<Value>(client: ServiceClient(host: host), path: path, interval: interval)
        }
    }

    public var isWatched: Bool { !watchers.isEmpty }

    /// A widget came on screen. Returns the token to stop watching with.
    public func watch() -> UUID {
        let token = UUID()
        watchers.insert(token)
        if task == nil { restart(after: 0) }
        return token
    }

    public func unwatch(_ token: UUID) {
        guard watchers.remove(token) != nil, watchers.isEmpty else { return }
        task?.cancel()
        task = nil
        generation += 1
    }

    /// Reads again soon (after a command: the agent may need a moment). A read already on its way is dropped.
    public func refresh(after delay: TimeInterval = 0.6) {
        guard isWatched else { return }
        restart(after: delay)
    }

    /// Replaces the shown value (a phone-side edit the agent confirmed, before the next read).
    public func set(_ value: Value) {
        self.value = value
        receivedAt = clock()
    }

    private func restart(after first: TimeInterval) {
        task?.cancel()
        generation += 1
        let generation = generation
        task = Task { [weak self] in
            var failures = 0
            var delay = first
            while !Task.isCancelled {
                if delay > 0 {
                    do { try await self?.sleep(delay) } catch { return }
                }
                guard let self, self.generation == generation, self.isWatched else { return }
                do {
                    let value = try await self.client.read(self.path, as: Value.self)
                    guard !Task.isCancelled, self.generation == generation else { return }
                    self.value = value
                    self.receivedAt = self.clock()
                    self.lastError = nil
                    self.reads += 1
                    failures = 0
                    delay = self.interval(value)
                } catch {
                    guard !Task.isCancelled, self.generation == generation else { return }
                    self.lastError = error as? ServiceError ?? .unknownOutcome
                    failures += 1
                    delay = min(self.interval(self.value) * pow(2, Double(min(failures, 3))), 10)
                }
            }
        }
    }
}

/// The live feeds, by host and path.
@MainActor
enum ServiceFeeds {
    private struct Entry {
        weak var feed: AnyObject?
        weak var host: AnyObject?
    }

    private static var entries: [String: Entry] = [:]

    static func feed<Value>(host: any ServiceHost, path: String, type: Value.Type,
                            make: () -> ServiceFeed<Value>) -> ServiceFeed<Value> {
        entries = entries.filter { $0.value.feed != nil }
        let key = host.id.rawValue + "|" + path + "|" + String(describing: Value.self)
        if let entry = entries[key], entry.host === host, let feed = entry.feed as? ServiceFeed<Value> { return feed }
        let feed = make()
        entries[key] = Entry(feed: feed, host: host)
        return feed
    }
}

extension KeyedDecodingContainer {
    /// A value that may be missing, null or of another type (the agent's records grow over versions).
    func lenient<T: Decodable>(_ key: Key, _ type: T.Type = T.self) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }

    /// A number the agent may send as an integer, a fraction or a string of digits.
    func lenientInt(_ key: Key) -> Int64? {
        if let n = lenient(key, Int64.self) { return n }
        if let d = lenient(key, Double.self), d.isFinite { return Int64(d.rounded()) }
        if let s = lenient(key, String.self) { return Int64(s) }
        return nil
    }

    /// An id the agent may send as a string or a number.
    func lenientID(_ key: Key) -> String? {
        if let s = lenient(key, String.self) { return s }
        return lenientInt(key).map(String.init)
    }
}
