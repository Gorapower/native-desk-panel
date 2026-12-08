// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/helpers.js` (`cached`, `every`, `fresh`).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation
import Observation

/// Something the phone fetches from a public service for one host's widgets (the forecast, a rate series, top
/// stories). Fetched only while a widget watches it, then again once it is `maxAge` old; a failed fetch keeps the
/// last answer (`failed` tells the widget it is old) and is tried again after `retry`. Shared by the widgets of one
/// host that ask for the same `key`, and kept while the app runs, so turning the phone or the page does not fetch
/// again. Two hosts never share one.
@MainActor
@Observable
public final class WebFeed<Value: Sendable> {
    public nonisolated let hostID: HostID
    public nonisolated let key: String
    public private(set) var value: Value?
    /// When `value` was fetched.
    public private(set) var fetchedAt: Date?
    /// The last attempt failed: `value`, if any, is from an earlier one.
    public private(set) var failed = false
    public private(set) var fetches = 0

    @ObservationIgnored public let maxAge: TimeInterval
    @ObservationIgnored public let retry: TimeInterval
    @ObservationIgnored private let load: @Sendable (any WebFetching) async throws -> Value
    @ObservationIgnored private let fetcher: any WebFetching
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var watchers: Set<UUID> = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    public init(hostID: HostID, key: String, maxAge: TimeInterval, retry: TimeInterval = 60,
                fetcher: any WebFetching = PublicWebFetcher.shared,
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep,
                now: @escaping @Sendable () -> Date = { Date() },
                load: @escaping @Sendable (any WebFetching) async throws -> Value) {
        self.hostID = hostID
        self.key = key
        self.maxAge = maxAge
        self.retry = retry
        self.fetcher = fetcher
        self.sleep = sleep
        self.now = now
        self.load = load
    }

    /// Nothing yet and nothing failed: "Loading…".
    public var isLoading: Bool { value == nil && !failed }
    public var isWatched: Bool { !watchers.isEmpty }

    /// A widget came on screen. Fetches now when there is nothing or it is `maxAge` old.
    public func watch() -> UUID {
        let token = UUID()
        watchers.insert(token)
        if task == nil { restart() }
        return token
    }

    public func unwatch(_ token: UUID) {
        guard watchers.remove(token) != nil, watchers.isEmpty else { return }
        task?.cancel()
        task = nil
        generation += 1
    }

    /// Fetches again now (a `refresh` event), whatever the age; unwatched, at the next watch.
    public func refresh() {
        fetchedAt = nil // also when no widget watches yet: the next watch fetches
        guard isWatched else { return }
        restart()
    }

    private func restart() {
        task?.cancel()
        generation += 1
        let generation = generation
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.generation == generation, self.isWatched else { return }
                var wait: TimeInterval
                let age = self.fetchedAt.map { self.now().timeIntervalSince($0) }
                if self.value == nil || age == nil || age! >= self.maxAge || age! < 0 {
                    do {
                        let value = try await self.load(self.fetcher)
                        guard !Task.isCancelled, self.generation == generation else { return }
                        self.value = value
                        self.fetchedAt = self.now()
                        self.failed = false
                        wait = self.maxAge
                    } catch {
                        guard !Task.isCancelled, self.generation == generation else { return }
                        self.failed = true
                        wait = self.retry
                    }
                    self.fetches += 1
                } else {
                    wait = self.maxAge - age!
                }
                do { try await self.sleep(min(max(1, wait), 86_400)) } catch { return }
            }
        }
    }
}

/// The phone-fetched feeds, by host and key. Kept while the app runs (a few per host); `forget(_:)` drops a host's.
@MainActor
public enum WebFeeds {
    private static var feeds: [String: AnyObject] = [:]

    public static func feed<Value>(host: HostID, key: String,
                                   make: () -> WebFeed<Value>) -> WebFeed<Value> {
        let id = host.rawValue + "|" + key + "|" + String(describing: Value.self)
        if let feed = feeds[id] as? WebFeed<Value> { return feed }
        let feed = make()
        feeds[id] = feed
        return feed
    }

    /// Drops every feed of `host` (it was forgotten).
    public static func forget(_ host: HostID) {
        feeds = feeds.filter { !$0.key.hasPrefix(host.rawValue + "|") }
    }

    static var count: Int { feeds.count }
}
