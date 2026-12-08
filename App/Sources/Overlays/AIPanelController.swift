import AVFoundation
import DeskPanelKit
import Foundation
import Observation

/// The AI parts of one host's panel (S8): takes the host's prompt list into its queue a few times a second, alerts
/// when a new card appears (vibration, the approval sound), and shows the finish toast when a coding session ends its
/// turn (IN-AI-5). Owned by the `HostPanelView` showing the host; the card itself is `ApprovalOverlay`.
@MainActor
@Observable
final class AIPanelController {
    let connection: HostConnection
    /// The finish or waiting toast on screen.
    private(set) var toast: Toast?

    struct Toast: Equatable, Identifiable {
        let id = UUID()
        let notification: PanelNotification
        let until: Date
    }

    @ObservationIgnored private var transitions = SessionTransitions()
    @ObservationIgnored private var lastWork: JSONValue?
    @ObservationIgnored private let feedback = PanelFeedback()
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var resultShownUntil: Date?

    init(connection: HostConnection) {
        self.connection = connection
    }

    /// Whether a permission prompt is on screen (it holds automatic page switches back).
    var promptShown: Bool { connection.prompts.queue.head != nil }

    /// Runs a few times a second while the panel is on screen. Returns true when a new card came up (the night
    /// screen wakes for it); `quiet` (the night screen is on) keeps its sound off, as the stock panel does.
    @discardableResult
    func tick(at now: Date = Date(), quiet: Bool = false) -> Bool {
        let config = connection.session.config?.config
        let newCard = connection.prompts.sync(at: now)
        if newCard { alertNewCard(config: config, quiet: quiet) }
        if let result = connection.prompts.result {
            if resultShownUntil == nil { resultShownUntil = now.addingTimeInterval(result.isError ? 6 : 2.5) }
            if let until = resultShownUntil, until <= now {
                connection.prompts.clearResult()
                resultShownUntil = nil
            }
        }
        if let toast, toast.until <= now { self.toast = nil }
        watchSessions(config: config, now: now)
        return newCard
    }

    func dismissToast() { toast = nil }

    private func alertNewCard(config: JSONValue?, quiet: Bool) {
        let settings = ApprovalAlertSettings(config: config)
        if settings.vibrate { feedback.vibrate(ApprovalAlertSettings.vibration) }
        if settings.sound, !quiet { play(PanelTone.pick(settings.tone, for: .approval).wav(volume: settings.volume)) }
    }

    private func watchSessions(config: JSONValue?, now: Date) {
        let work = connection.session.work
        guard work != lastWork, let work else { return }
        lastWork = work
        let agentNow = Int64(now.timeIntervalSince1970 * 1000) + Int64(connection.prompts.queue.offset * 1000)
        let changes = transitions.observe(WorkFeed(work), agentNow: agentNow)
        guard !changes.isEmpty else { return }
        let settings = FinishAlertSettings(config: config)
        var finished = 0
        for change in changes {
            switch change {
            case let .finished(session):
                finished += 1
                if settings.vibrate { feedback.vibrate(.notify) }
                if settings.toast {
                    show(PanelNotification(title: L("\(session.name.isEmpty ? session.agent.name : session.name) finished"),
                                           text: session.agent.name, level: "ok", seconds: settings.seconds), now: now)
                }
            case let .waiting(session):
                if settings.vibrate { feedback.vibrate(.notifyError) }
                show(PanelNotification(title: session.waitingFor ?? L("Needs input"), text: session.name, level: "error"), now: now)
            case let .failed(session):
                if settings.vibrate { feedback.vibrate(.notifyError) }
                show(PanelNotification(title: L("Failed"), text: session.name, level: "error"), now: now)
            }
        }
        if finished > 0, settings.sound {
            play(PanelTone.pick(settings.tone, for: .finish).wav(volume: settings.volume))
        }
    }

    private func show(_ notification: PanelNotification, now: Date) {
        toast = Toast(notification: notification, until: now.addingTimeInterval(notification.seconds))
    }

    private func play(_ data: Data) {
        do {
            // Ambient: mixes with what is playing and follows the silent switch, like any panel sound.
            try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            let player = try AVAudioPlayer(data: data)
            player.play()
            self.player = player
        } catch {
            // Silent rather than failing.
        }
    }
}
