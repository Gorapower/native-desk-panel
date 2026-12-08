import AVFoundation
import CoreHaptics
import DeskPanelKit
import UIKit

/// The panel's sounds and vibrations: the notification chime (the computer's custom sound or a built-in tone) and
/// vibration patterns with Core Haptics. A device without a vibration motor (iPad, the Simulator) skips vibration.
@MainActor
final class PanelFeedback {
    private var engine: CHHapticEngine?
    private var player: AVAudioPlayer?
    /// The computer's custom notification sound, by host and revision.
    private var customSound: (key: String, data: Data)?
    private let supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    /// A light tap (buttons, the page pause).
    func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func vibrateIfAllowed(_ pattern: VibrationPattern, settings: FeedbackSettings) {
        if settings.vibrate { vibrate(pattern) }
    }

    func vibrate(_ pattern: VibrationPattern) {
        guard supportsHaptics else { return }
        do {
            if engine == nil {
                let made = try CHHapticEngine()
                made.isAutoShutdownEnabled = true
                made.resetHandler = { [weak made] in try? made?.start() }
                engine = made
            }
            guard let engine else { return }
            try engine.start()
            let events = pattern.pulses.map { pulse in
                CHHapticEvent(eventType: .hapticContinuous, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
                ], relativeTime: pulse.start, duration: pulse.duration)
            }
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // No vibration is better than an error on the panel.
        }
    }

    /// Plays the notification sound: the computer's own (`/api/sound/notify`) when it has one, else its tone.
    func chime(settings: FeedbackSettings, connection: HostConnection) {
        let tone = PanelTone.pick(settings.notifyTone, for: .notify).wav(volume: settings.volume)
        guard let path = settings.notifySoundPath else {
            play(tone, volume: 1)
            return
        }
        let key = "\(connection.id.rawValue)|\(path)"
        if let customSound, customSound.key == key {
            play(customSound.data, volume: Float(min(100, max(10, settings.volume))) / 100)
            return
        }
        Task { [weak self] in
            let data = try? await connection.read(path)
            guard let self else { return }
            if let data, (try? AVAudioPlayer(data: data)) != nil {
                self.customSound = (key, data)
                self.play(data, volume: Float(min(100, max(10, settings.volume))) / 100)
            } else {
                self.play(tone, volume: 1)
            }
        }
    }

    private func play(_ data: Data, volume: Float) {
        do {
            // Ambient: mixes with what is playing and follows the silent switch, like any panel sound.
            try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            let player = try AVAudioPlayer(data: data)
            player.volume = volume
            player.play()
            self.player = player
        } catch {
            // Silent rather than failing.
        }
    }
}
