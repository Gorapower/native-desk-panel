// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/controls.js` (`hold` with a power action) and the
// confirmation window of `agent/PhoneBox.Agent/ControlDeck.Leases.cs` (`PowerConfirmations`).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation
import Observation

/// Sleep, restart, shut down or hibernate behind a hold: pressing asks the agent for a single-use nonce
/// (`power-arm`), and only if the button is still held `confirmDelay` after the nonce arrived is `power` sent with
/// it. The agent accepts the nonce only between 1.5 and 6 seconds after it issued it, for that action only, once.
/// Letting go earlier sends nothing more: the nonce expires on the computer by itself.
@MainActor
@Observable
public final class PowerConfirmController {
    public enum Phase: Equatable, Sendable {
        case idle
        /// `power-arm` sent.
        case arming
        /// Nonce received; `power` goes out at `confirmAt` unless released first.
        case holding(confirmAt: Date)
        /// `power` sent.
        case confirming
    }

    /// The agent's window, from when it issued the nonce.
    public nonisolated static let window: ClosedRange<TimeInterval> = 1.5...6
    /// How long after the nonce arrives the phone confirms (inside the window even with a slow answer).
    public nonisolated static let standardDelay: TimeInterval = 1.7

    public let action: PowerAction
    public private(set) var phase: Phase = .idle
    public private(set) var pressedAt: Date?
    /// The outcome of the last hold, for the status line.
    public private(set) var message: String?
    public private(set) var succeeded = false

    @ObservationIgnored public let client: DeckClient
    @ObservationIgnored public let confirmDelay: TimeInterval
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private var held = false
    @ObservationIgnored private var hold = 0
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(action: PowerAction, client: DeckClient, confirmDelay: TimeInterval = PowerConfirmController.standardDelay,
                now: @escaping @Sendable () -> Date = { Date() },
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep) {
        self.action = action
        self.client = client
        self.confirmDelay = confirmDelay
        self.now = now
        self.sleep = sleep
    }

    public func press() {
        guard !held, phase == .idle else { return }
        held = true
        hold += 1
        let hold = hold
        pressedAt = now()
        message = nil
        succeeded = false
        phase = .arming
        task = Task { [weak self] in
            guard let self else { return }
            let nonce: String
            do {
                guard let lease = try await self.client.send(.powerArm(action: self.action)).lease, !lease.isEmpty else {
                    self.finish(hold, L("The computer did not arm this."))
                    return
                }
                nonce = lease
            } catch {
                self.finish(hold, (error as? DeckError)?.message ?? L("The computer did not arm this."))
                return
            }
            guard self.hold == hold, self.held else { return self.finish(hold, nil) }
            self.phase = .holding(confirmAt: self.now().addingTimeInterval(self.confirmDelay))
            do { try await self.sleep(self.confirmDelay) } catch { return }
            guard self.hold == hold, self.held else { return self.finish(hold, nil) }
            self.phase = .confirming
            do {
                try await self.client.send(.power(action: self.action, nonce: nonce))
                self.succeeded = true
                self.finish(hold, L("Sent to the computer."))
            } catch {
                self.finish(hold, (error as? DeckError)?.message ?? L("Not confirmed."))
            }
        }
    }

    /// The finger lifted (or the app left the screen): before the confirmation nothing more is sent.
    public func release() {
        guard held else { return }
        held = false
        switch phase {
        case .arming, .holding:
            // A sleeping hold stops here; an arm on its way is left to answer (its nonce is simply never used).
            if case .holding = phase { task?.cancel() }
            hold += 1
            phase = .idle
            message = L("Released before confirming: nothing was done.")
        case .idle, .confirming:
            break
        }
    }

    private func finish(_ hold: Int, _ text: String?) {
        guard self.hold == hold else { return }
        held = false
        phase = .idle
        if let text { message = text }
    }
}
