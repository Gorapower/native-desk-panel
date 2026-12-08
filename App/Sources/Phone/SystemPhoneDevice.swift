import CoreHaptics
import DeskPanelKit
import UIKit

/// The phone as `HostPhone` reads and drives it: the battery from `UIDevice`, its networks from `getifaddrs`, and the
/// Wake-on-LAN send with a BSD socket bound to the network's interface. One per app; every host's `HostPhone` uses it
/// for that host only.
@MainActor
final class SystemPhoneDevice: PhoneDevice {
    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    func battery() -> BatteryReading? {
        #if targetEnvironment(simulator)
        // The Simulator has no battery (level -1). For screenshots and the fake agent's report check only:
        // `defaults write io.github.gorapower.nativedeskpanel NDPSimulatedBattery "57,charging"` on the simulator.
        if let text = UserDefaults.standard.string(forKey: "NDPSimulatedBattery") {
            let parts = text.split(separator: ",")
            if let level = parts.first.flatMap({ Int($0) }) {
                return BatteryReading(level: level, plugged: parts.dropFirst().first == "charging")
            }
        }
        #endif
        let device = UIDevice.current
        let plugged = device.batteryState == .charging || device.batteryState == .full
        return BatteryReading(fraction: device.batteryLevel, plugged: plugged)
    }

    func lanLinks() -> [LANLink] {
        LocalNetworkLinks.current()
    }

    func sendWake(_ packet: [UInt8], to destination: WakeDestination) -> WakeSendError? {
        WakeSocket.send(packet, to: destination)
    }
}

/// Taps with `UIImpactFeedbackGenerator`, patterns with Core Haptics. iPad and the Simulator report no haptics, so
/// `PhoneHaptics` plays nothing there.
@MainActor
final class SystemHapticHardware: HapticHardware {
    let supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var engine: CHHapticEngine?
    private lazy var tick = UIImpactFeedbackGenerator(style: .light)

    func playTick() {
        tick.impactOccurred()
    }

    func play(_ pattern: VibrationPattern) {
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
            try engine.makePlayer(with: CHHapticPattern(events: events, parameters: [])).start(atTime: CHHapticTimeImmediate)
        } catch {
            // No vibration is better than an error on the panel.
        }
    }
}

/// The phone's haptics for the S16 views (a device service, not host state).
@MainActor
enum Haptics {
    static let phone = PhoneHaptics(hardware: SystemHapticHardware())
}
