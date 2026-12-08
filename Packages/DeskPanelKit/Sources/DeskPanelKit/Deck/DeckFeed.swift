import Foundation
import Observation

/// One host's Control Deck state, shared by every deck widget of that host that is on screen. Reads
/// `GET /api/controls/state` about once a second while at least one widget watches, and `GET /api/controls/levels`
/// about ten times a second while a widget that draws meters is on screen (backing off up to five seconds after
/// errors). Reads again at once after a command. Stops when the last widget leaves.
///
/// Feeds are kept by host: `DeckFeed.for(connection)` hands out the feed of that connection, never another host's.
@MainActor
@Observable
public final class DeckFeed {
    public let client: DeckClient
    public private(set) var snapshot: DeckSnapshot?
    /// Set when the last read failed; the last snapshot stays shown (dimmed by the widgets).
    public private(set) var lastError: DeckError?
    /// Peaks from `/api/controls/levels` newer than the snapshot: `d:<device id>` and `s:<session id>`.
    public private(set) var peaks: [String: Double] = [:]
    public private(set) var stateReads = 0

    @ObservationIgnored private var watchers: [UUID: Bool] = [:]
    @ObservationIgnored private var stateTask: Task<Void, Never>?
    @ObservationIgnored private var levelsTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored public let stateInterval: TimeInterval
    @ObservationIgnored public let levelsInterval: TimeInterval

    public init(client: DeckClient, stateInterval: TimeInterval = 1, levelsInterval: TimeInterval = 0.1,
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep) {
        self.client = client
        self.stateInterval = stateInterval
        self.levelsInterval = levelsInterval
        self.sleep = sleep
        client.onChange = { [weak self] in self?.refresh() }
    }

    // MARK: - Per-host feeds

    private struct WeakFeed {
        weak var feed: DeckFeed?
    }

    private static var feeds: [HostID: WeakFeed] = [:]

    /// The feed of `host`, made on first use. Two hosts never share one; a host paired again gets a new one.
    public static func `for`(_ host: any DeckHost) -> DeckFeed {
        feeds = feeds.filter { $0.value.feed != nil }
        if let feed = feeds[host.id]?.feed, feed.client.host === host { return feed }
        let feed = DeckFeed(client: DeckClient(host: host))
        feeds[host.id] = WeakFeed(feed: feed)
        return feed
    }

    // MARK: - Watching

    public var isWatched: Bool { !watchers.isEmpty }
    public var wantsLevels: Bool { watchers.values.contains(true) }

    /// A widget came on screen. `levels`: it draws meters. Returns the token to stop watching with.
    public func watch(levels: Bool) -> UUID {
        let token = UUID()
        let hadLevels = wantsLevels
        watchers[token] = levels
        if stateTask == nil || (levels && !hadLevels) { restartState() }
        if levels, levelsTask == nil { startLevels() }
        return token
    }

    public func unwatch(_ token: UUID) {
        guard watchers.removeValue(forKey: token) != nil else { return }
        if watchers.isEmpty {
            stateTask?.cancel()
            stateTask = nil
            generation += 1
        }
        if !wantsLevels {
            levelsTask?.cancel()
            levelsTask = nil
        }
    }

    /// Reads the state again now (after a command). A read already on its way is dropped: it may predate the change.
    public func refresh() {
        guard isWatched else { return }
        restartState()
    }

    private func restartState() {
        stateTask?.cancel()
        generation += 1
        let generation = generation
        stateTask = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self, self.generation == generation, self.isWatched else { return }
                let delay: TimeInterval
                do {
                    let snapshot = try await self.client.state(levels: self.wantsLevels)
                    guard !Task.isCancelled, self.generation == generation else { return }
                    self.snapshot = snapshot
                    self.peaks = [:]
                    self.lastError = nil
                    self.stateReads += 1
                    failures = 0
                    delay = self.stateInterval
                } catch {
                    guard !Task.isCancelled, self.generation == generation else { return }
                    self.lastError = error as? DeckError ?? .unknownOutcome
                    failures += 1
                    delay = min(self.stateInterval * pow(2, Double(min(failures, 3))), 5)
                }
                do { try await self.sleep(delay) } catch { return }
            }
        }
    }

    private func startLevels() {
        levelsTask = Task { [weak self] in
            var delay = self?.levelsInterval ?? 0.1
            while !Task.isCancelled {
                guard let self, self.wantsLevels else { return }
                do {
                    let levels = try await self.client.levels()
                    guard !Task.isCancelled else { return }
                    var peaks: [String: Double] = [:]
                    for (id, peak) in levels.devices { peaks["d:" + id] = peak }
                    for (id, peak) in levels.sessions { peaks["s:" + id] = peak }
                    self.peaks = peaks
                    delay = self.levelsInterval
                } catch {
                    delay = min(delay * 2, 5)
                }
                do { try await self.sleep(delay) } catch { return }
            }
        }
    }

    // MARK: - Reading

    public func peak(device: DeckDevice) -> Double { peaks["d:" + device.id] ?? device.peak }
    public func peak(session: DeckSession) -> Double { peaks["s:" + session.id] ?? session.peak }
}
