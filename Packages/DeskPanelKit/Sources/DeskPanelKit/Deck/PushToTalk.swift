// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/controls.js` (`hold`: push-to-talk leases).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation
import Observation

/// Push-to-talk on one host: holding opens the microphone through a lease the phone renews every second; letting go,
/// the app leaving the screen or the widget scrolling away ends it. The agent restores the microphone when the lease
/// ends or when renewals stop for three seconds, and caps a hold at sixty seconds (`ControlDeck.Leases.cs`).
///
/// Every request is a separate POST sent once: `begin` when the finger goes down, `renew` each second while held,
/// `end` once when it ends. A renewal the agent refuses (the hold expired) ends the hold on the phone.
@MainActor
@Observable
public final class PushToTalkController {
    public enum Phase: Equatable, Sendable {
        case idle
        /// `begin` sent, no lease yet.
        case opening
        /// The microphone is open; the lease is being renewed.
        case talking
    }

    public private(set) var phase: Phase = .idle
    /// Why the last hold did not open or ended early, for the status line; cleared by the next press.
    public private(set) var message: String?

    @ObservationIgnored public let client: DeckClient
    @ObservationIgnored public let renewInterval: TimeInterval
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private var held = false
    @ObservationIgnored private var lease: String?
    @ObservationIgnored private var renewTask: Task<Void, Never>?
    /// Counts holds, so an answer for an earlier hold never acts on a later one.
    @ObservationIgnored private var hold = 0

    public init(client: DeckClient, renewInterval: TimeInterval = 1,
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep) {
        self.client = client
        self.renewInterval = renewInterval
        self.sleep = sleep
    }

    /// The finger went down on the talk button for microphone `device`.
    public func press(device: String) {
        guard !held, phase == .idle else { return }
        held = true
        hold += 1
        let hold = hold
        message = nil
        phase = .opening
        Task { [weak self] in
            guard let self else { return }
            let lease: String?
            do {
                lease = try await self.client.send(.pttBegin(device: device)).lease
            } catch {
                guard self.hold == hold else { return }
                self.fail((error as? DeckError)?.message ?? L("The microphone did not open."))
                return
            }
            guard let lease, !lease.isEmpty else {
                if self.hold == hold { self.fail(L("The computer did not open the microphone.")) }
                return
            }
            guard self.hold == hold, self.held else {
                // Released (or backgrounded) before the lease came back: end it at once.
                await self.sendEnd(lease)
                if self.hold == hold { self.phase = .idle }
                return
            }
            self.lease = lease
            self.phase = .talking
            self.startRenewing(lease: lease, hold: hold)
        }
    }

    /// The finger lifted, the touch was cancelled, the app left the screen or the widget scrolled away.
    public func release() {
        guard held || lease != nil else { return }
        held = false
        renewTask?.cancel()
        renewTask = nil
        guard let lease else { return } // still opening: the begin answer ends it
        self.lease = nil
        phase = .idle
        // Holds the host-bound client, not the controller: the widget may be gone by the time this runs.
        let client = client
        Task { _ = try? await client.send(.pttEnd(lease: lease)) }
    }

    private func startRenewing(lease: String, hold: Int) {
        // The wait between renewals does not keep the controller alive (a removed widget is released at once).
        let sleep = sleep, interval = renewInterval
        renewTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await sleep(interval) } catch { return }
                guard let self, !Task.isCancelled, self.hold == hold, self.held, self.lease == lease else { return }
                do {
                    try await self.client.send(.pttRenew(lease: lease))
                } catch {
                    guard self.hold == hold, self.lease == lease else { return }
                    // Expired (60 s cap, or no contact for 3 s): the microphone is already restored or will be.
                    self.message = (error as? DeckError).map { err -> String in
                        if case .refused = err { return L("Hold ended on the computer. Press again to talk.") }
                        return err.message
                    } ?? L("Hold ended.")
                    self.release()
                    return
                }
            }
        }
    }

    private func sendEnd(_ lease: String) async {
        // The lease also expires on the computer by itself, so a lost answer needs nothing more.
        _ = try? await client.send(.pttEnd(lease: lease))
    }

    private func fail(_ text: String) {
        held = false
        lease = nil
        phase = .idle
        message = text
    }
}
