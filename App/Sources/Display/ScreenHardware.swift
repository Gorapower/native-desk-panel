import AVFoundation
import DeskPanelKit
import SwiftUI
import UIKit

/// The device's screen and lights: the idle timer, the brightness, the torch, the proximity sensor and the
/// orientation lock. There is one screen, so this is one object for the app; which host's settings drive it is
/// decided by the panel on screen (`PanelDisplayController.activate`), never by a global "current host".
@MainActor
final class ScreenHardware {
    static let shared = ScreenHardware()

    /// The brightness found before the panel changed it; put back when the panel lets go.
    private var savedBrightness: CGFloat?
    private var torchLit = false
    /// Single App Mode was started by this app (`requestPinning`).
    private var appPinned = false
    /// The panel on screen wants the app pinned.
    private var wantPinned = false
    /// The panel that drives the hardware now.
    private var owner: ObjectIdentifier?
    private var proximityObserver: NSObjectProtocol?
    private var proximityHandler: (() -> Void)?

    /// The orientations the app allows now (read by `AppDelegate`).
    private(set) var orientationMask: UIInterfaceOrientationMask = .all

    // MARK: - Ownership

    /// The panel `id` drives the hardware from now on.
    func claim(_ id: ObjectIdentifier) {
        owner = id
    }

    /// The panel `id` leaves the screen: everything it set goes back, unless another panel took over meanwhile.
    func release(_ id: ObjectIdentifier) {
        guard owner == id else { return }
        owner = nil
        setKeepAwake(false)
        setBrightness(nil)
        setTorch(false)
        setProximity(nil)
        setOrientation(.auto)
        releasePinning()
        PanelChrome.shared.statusBarHidden = false
    }

    func owns(_ id: ObjectIdentifier) -> Bool { owner == id }

    // MARK: - Keep awake (DS-1, DS-2)

    func setKeepAwake(_ on: Bool) {
        if UIApplication.shared.isIdleTimerDisabled != on { UIApplication.shared.isIdleTimerDisabled = on }
    }

    var keepsAwake: Bool { UIApplication.shared.isIdleTimerDisabled }

    /// Whether the device is on external power; unknown (the Simulator, monitoring off) counts as charging.
    var isCharging: Bool {
        let device = UIDevice.current
        if !device.isBatteryMonitoringEnabled { device.isBatteryMonitoringEnabled = true }
        return device.batteryState != .unplugged
    }

    // MARK: - Brightness (DS-8)

    /// Sets the screen's brightness, or puts back the level found before (nil). iOS itself resets an app's
    /// brightness when the device locks or the app leaves the screen.
    func setBrightness(_ value: Double?) {
        guard let screen = currentScreen else { return }
        if let value {
            if savedBrightness == nil { savedBrightness = screen.brightness }
            let target = CGFloat(min(1, max(0, value)))
            if abs(screen.brightness - target) > 0.005 { screen.brightness = target }
        } else if let saved = savedBrightness {
            savedBrightness = nil
            screen.brightness = saved
        }
    }

    private var currentScreen: UIScreen? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.screen
    }

    // MARK: - Torch (DS-7, INV-5)

    /// Whether this device has a camera flash that can be lit.
    var hasFlash: Bool {
        AVCaptureDevice.default(for: .video)?.hasTorch == true
    }

    /// Lights or puts out the flash; false when it could not be lit (no flash, or the device refused), so the
    /// panel uses the white screen instead. Only the torch is touched: no capture session, no camera input.
    @discardableResult
    func setTorch(_ on: Bool) -> Bool {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return false }
        guard on != torchLit else { return true }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if on {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else {
                device.torchMode = .off
            }
            torchLit = on
            return true
        } catch {
            torchLit = false
            return false
        }
    }

    // MARK: - Proximity (DS-10, INV-4)

    /// Watches the proximity sensor while `handler` is set: it is called when something that covered the sensor
    /// moves away (iOS blanks the screen while the sensor is covered). Devices without the sensor (iPad) ignore it.
    func setProximity(_ handler: (() -> Void)?) {
        let device = UIDevice.current
        guard device.userInterfaceIdiom == .phone else { return }
        proximityHandler = handler
        let on = handler != nil
        if device.isProximityMonitoringEnabled != on { device.isProximityMonitoringEnabled = on }
        if on, proximityObserver == nil {
            proximityObserver = NotificationCenter.default.addObserver(
                forName: UIDevice.proximityStateDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !UIDevice.current.proximityState else { return }
                    self.proximityHandler?()
                }
            }
        } else if !on, let observer = proximityObserver {
            NotificationCenter.default.removeObserver(observer)
            proximityObserver = nil
        }
    }

    // MARK: - Orientation (DS-17)

    func setOrientation(_ orientation: PanelOrientation) {
        let mask: UIInterfaceOrientationMask
        switch orientation {
        case .landscape: mask = .landscape
        case .portrait: mask = UIDevice.current.userInterfaceIdiom == .pad ? [.portrait, .portraitUpsideDown] : .portrait
        case .auto: mask = UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
        }
        guard mask != orientationMask else { return }
        orientationMask = mask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }

    // MARK: - Pinning (DS-18, INV-2)

    /// Asks iOS for Single App Mode. Only a supervised device whose MDM profile allows this app for it says yes;
    /// everywhere else the answer is no, and the user starts Guided Access themselves.
    func requestPinning(completion: @escaping (Bool) -> Void) {
        wantPinned = true
        UIAccessibility.requestGuidedAccessSession(enabled: true) { ok in
            Task { @MainActor in
                if ok { self.appPinned = true }
                // Pinning was turned off or the panel left while the request was out: undo it now.
                if !self.wantPinned { self.releasePinning() }
                completion(ok)
            }
        }
    }

    /// Ends the Single App Mode this app started (never a Guided Access session the user started).
    func releasePinning() {
        wantPinned = false
        guard appPinned else { return }
        UIAccessibility.requestGuidedAccessSession(enabled: false) { ok in
            Task { @MainActor in if ok { self.appPinned = false } }
        }
    }

    var isPinned: Bool { UIAccessibility.isGuidedAccessEnabled }
}

/// Gives iOS the orientations the panel on screen allows.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { ScreenHardware.shared.orientationMask }
    }
}

/// Whether the panel on screen hides the status bar (DS-17). iOS reads the status bar from the root of the window,
/// so the panel sets this and `RootView` applies it; it is device chrome, not a host choice.
@MainActor
@Observable
final class PanelChrome {
    static let shared = PanelChrome()
    var statusBarHidden = false
}
