// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/pc.js` (`runValue`, `pumpValue`, `VALUE_GAP`).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

/// Sends numbers to value keys (`POST /api/run/{id}?value=`) of one host without flooding it: one request per key at
/// a time, at most one every `gap`, and only the newest waiting value goes out, so the key ends on the latest. The
/// agent takes at most four values a second per key: a value it refused as too fast (429) is tried once more a
/// second later unless a newer one came meanwhile (a refused request did not run, so this is not a repeat of a
/// command that may have reached the computer). A value refused again or out of range is reported.
@MainActor
public final class ShortcutValueRunner {
    public nonisolated static let standardGap: TimeInterval = 0.3

    private struct Key {
        var sentAt: TimeInterval = -.infinity
        var busy = false
        var timer: Task<Void, Never>?
        var next: (value: Double, retry: Bool)?
    }

    public let client: DeckClient
    public let gap: TimeInterval
    /// Tries a value refused as too fast (429) once more a second later. Off for Custom HTML, whose runs are never
    /// sent twice.
    public let retriesTooFast: Bool
    /// Asked right before a value goes out: false drops it (Custom HTML: the shortcut left the allow-list meanwhile).
    public var allows: ((String) -> Bool)?
    /// Called with a sentence when a value was refused or got no answer.
    public var onProblem: ((String, ShortcutRunError) -> Void)?
    private var keys: [String: Key] = [:]
    private let clock: @Sendable () -> TimeInterval
    private let sleep: @Sendable (TimeInterval) async throws -> Void

    public init(client: DeckClient, gap: TimeInterval = ShortcutValueRunner.standardGap, retriesTooFast: Bool = true,
                clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep) {
        self.client = client
        self.gap = gap
        self.retriesTooFast = retriesTooFast
        self.clock = clock
        self.sleep = sleep
    }

    /// Asks for `value` on key `id`; replaces a value still waiting for that key.
    public func send(_ value: Double, to id: String) {
        guard value.isFinite else { return }
        keys[id, default: Key()].next = (value, false)
        pump(id)
    }

    private func pump(_ id: String) {
        guard var key = keys[id], !key.busy, key.timer == nil, let next = key.next else { return }
        let wait = key.sentAt + gap - clock()
        if wait > 0 {
            key.timer = Task { [weak self] in
                try? await self?.sleep(wait)
                guard let self else { return }
                self.keys[id]?.timer = nil
                self.pump(id)
            }
            keys[id] = key
            return
        }
        key.next = nil
        let sentAt = clock()
        key.sentAt = sentAt
        key.busy = true
        keys[id] = key
        Task { [weak self] in
            guard let self else { return }
            // asked right before it goes: the shortcut may have left the list since the value was taken
            if let allows = self.allows, !allows(id) {
                self.keys[id]?.busy = false
                if self.keys[id]?.next != nil { self.pump(id) }
                return
            }
            var failure: ShortcutRunError?
            do { try await self.client.run(.value(id: id, value: next.value)) } catch let error as ShortcutRunError {
                failure = error
            } catch {
                failure = .unknownOutcome
            }
            self.keys[id]?.busy = false
            if self.keys[id]?.next != nil { self.pump(id); return }
            guard let failure else { return }
            if failure == .tooFast, !next.retry, self.retriesTooFast {
                try? await self.sleep(1)
                guard let key = self.keys[id], key.sentAt == sentAt, !key.busy, key.next == nil else { return }
                self.keys[id]?.next = (next.value, true)
                self.pump(id)
                return
            }
            self.onProblem?(failure.message, failure)
        }
    }
}
