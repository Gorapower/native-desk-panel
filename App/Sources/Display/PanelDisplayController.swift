import DeskPanelKit
import Foundation
import Observation

/// How one host's panel uses the screen: keep-awake with power standby, the night screen and AOD, idle dim, pixel
/// shift, the flashlight, brightness, orientation and pinning. Everything follows that host's `/api/config` for this
/// device. Owned by the `HostPanelView` showing the host; while that panel is on screen and the app is in front it
/// drives the device's screen through `ScreenHardware`, and gives everything back when it leaves.
@MainActor
@Observable
final class PanelDisplayController {
    let connection: HostConnection
    private(set) var settings = DisplaySettings()
    private(set) var look = PanelLook(config: nil)
    private(set) var nightOn = false
    private(set) var aodOn = false
    private(set) var aodExitShown = false
    private(set) var dimmed = false
    /// What the flashlight lights now.
    private(set) var torch: TorchMode?
    /// The panel's pixel-shift offset in points.
    private(set) var panelOffset = CGSize.zero
    /// The night clock's pixel-shift step (nil when pixel shift is off).
    private(set) var shiftStep: Int?
    /// The screen is held on now.
    private(set) var keepsAwake = false
    /// Pinning was asked for and iOS said no (not a supervised device): the panel explains Guided Access.
    private(set) var pinningRefused = false
    private(set) var guidedAccessOn = false

    @ObservationIgnored private var standby = StandbyMonitor()
    @ObservationIgnored private var night: NightMode
    @ObservationIgnored private var dim = IdleDim()
    @ObservationIgnored private var torchState = NightTorch()
    @ObservationIgnored private var lastTouch = Date()
    @ObservationIgnored private var lastPageChange = Date()
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private var active = false
    @ObservationIgnored private var configVersion: String?
    @ObservationIgnored private var pinningAsked = false
    @ObservationIgnored private let hardware = ScreenHardware.shared
    /// A prompt is on screen (S8 sets it): no dim, and the night screen goes for a minute when it appears.
    @ObservationIgnored var promptShown = false

    private static let aodKey = "display.aod"

    init(connection: HostConnection) {
        self.connection = connection
        let aod = connection.localStore.value(Bool.self, for: Self.aodKey) == true
        night = NightMode(aod: aod)
        aodOn = aod
        apply(connection.session.config)
    }

    private var id: ObjectIdentifier { ObjectIdentifier(self) }

    /// Reads the host's config when it changed.
    func apply(_ config: AgentConfig?) {
        guard config?.version != configVersion || configVersion == nil else { return }
        configVersion = config?.version
        settings = DisplaySettings(config)
        look = PanelLook(config)
        standby.configure(settings)
        if settings.night.torch == .off { turnTorchOff() }
        if active { applyHardware() }
    }

    // MARK: - On screen

    /// The panel is on screen with the app in front: it drives the screen.
    func activate(at now: Date = Date()) {
        guard !active else { return }
        active = true
        startedAt = now
        hardware.claim(id)
        dim.wake(at: now) // back from another app: the panel is seen again
        applyHardware()
        tick(at: now)
    }

    /// The panel left the screen or the app went to the background: the idle timer, the brightness, the torch and
    /// the orientation go back to the system.
    func deactivate() {
        guard active else { return }
        active = false
        torchState.turnOff()
        torch = nil
        hardware.release(id)
        pinningAsked = false
    }

    private func applyHardware() {
        guard active, hardware.owns(id) else { return }
        hardware.setOrientation(settings.orientation)
        PanelChrome.shared.statusBarHidden = true
        hardware.setKeepAwake(standby.keepAwake)
        keepsAwake = standby.keepAwake
        applyBrightness()
        applyProximity()
        askPinningIfNeeded()
    }

    private func applyBrightness() {
        guard active, hardware.owns(id) else { return }
        hardware.setBrightness(PanelBrightness.target(nightOn: nightOn, torch: torch, night: settings.night))
    }

    private func applyProximity() {
        guard active, hardware.owns(id) else { return }
        let wanted = settings.proximityWake && (nightOn || dimmed)
        hardware.setProximity(wanted ? { [weak self] in self?.proximityWake() } : nil)
    }

    private func askPinningIfNeeded() {
        guidedAccessRefresh()
        if !settings.pin {
            // The computer turned pinning off: end the Single App Mode it started, and ask again when it is back on.
            pinningAsked = false
            pinningRefused = false
            hardware.releasePinning()
            return
        }
        guard !guidedAccessOn, !pinningAsked else { return }
        pinningAsked = true
        hardware.requestPinning { [weak self] ok in
            guard let self else { return }
            self.pinningRefused = !ok
            self.guidedAccessRefresh()
        }
    }

    private func guidedAccessRefresh() {
        let on = hardware.isPinned
        if guidedAccessOn != on { guidedAccessOn = on }
    }

    // MARK: - Inputs

    /// A touch on the panel (not on the night screen or the dim layer, which call `wakeTouch`).
    func touched(at now: Date = Date()) {
        guard !nightOn, !dimmed else { return wakeTouch(at: now) }
        lastTouch = now
        _ = night.touch(at: now)
    }

    /// The touch that lands on the night screen or the dim layer: it wakes the panel and does nothing else.
    func wakeTouch(at now: Date = Date()) {
        lastTouch = now
        if dimmed {
            dim.wake(at: now)
            dimmed = false
        }
        if nightOn {
            switch night.touch(at: now) {
            case .woke: setNight(false)
            case .showedAODExit: aodExitShown = true
            case .passThrough: break
            }
        }
        applyProximity()
    }

    /// Something covered the proximity sensor and moved away.
    private func proximityWake() {
        let now = Date()
        if dimmed {
            dim.wake(at: now)
            dimmed = false
        }
        if nightOn, !night.aod, night.touch(at: now) == .woke { setNight(false) }
        applyProximity()
    }

    func pageShown(at now: Date = Date()) {
        lastPageChange = now
    }

    /// A notification arrived (after its chime, which keeps quiet at night): `wake` lights the night screen, and
    /// every notification brightens a dimmed panel.
    func notified(_ notification: PanelNotification, at now: Date = Date()) {
        night.notified(wake: notification.wake, at: now)
        if nightOn != night.isOn { setNight(night.isOn) }
        dim.wake(at: now)
        if dimmed { dimmed = false }
        applyProximity()
    }

    /// A prompt, timer or alarm: the night screen goes for a minute (S8 and S4 call this).
    func alert(at now: Date = Date()) {
        night.alert(at: now)
        if nightOn != night.isOn { setNight(night.isOn) }
        dim.wake(at: now)
        if dimmed { dimmed = false }
    }

    func setAOD(_ on: Bool, at now: Date = Date()) {
        night.setAOD(on, at: now)
        aodOn = on
        aodExitShown = false
        connection.localStore.set(on ? true : nil, for: Self.aodKey)
        if nightOn != night.isOn { setNight(night.isOn) }
    }

    // MARK: - Flashlight

    var torchAvailable: Bool { settings.night.torch != .off }

    func turnTorchOn(at now: Date = Date()) {
        let flash = settings.night.torch == .flash && hardware.hasFlash
        let lit = torchState.turnOn(settings: settings.night, nightOn: nightOn, flashAvailable: flash, at: now)
        if lit == .flash, !hardware.setTorch(true) {
            // The device would not light it: the white screen instead.
            torchState.turnOff()
            torch = torchState.turnOn(settings: settings.night, nightOn: nightOn, flashAvailable: false, at: now)
        } else {
            torch = lit
        }
        applyBrightness()
    }

    func turnTorchOff() {
        if torch == .flash { hardware.setTorch(false) }
        torchState.turnOff()
        if torch != nil {
            torch = nil
            applyBrightness()
        }
    }

    // MARK: - Tick

    /// About once a second while the panel is on screen.
    func tick(at now: Date = Date()) {
        if standby.update(lastAnswer: connection.health.lastSuccessAt, startedAt: startedAt,
                          charging: hardware.isCharging, at: now), active, hardware.owns(id) {
            hardware.setKeepAwake(standby.keepAwake)
        }
        if keepsAwake != standby.keepAwake { keepsAwake = standby.keepAwake }
        let inputs = NightMode.Inputs(
            scheduled: settings.night.isNight(at: now),
            offline: connection.phase(at: now) == .offline,
            ruleNight: settings.ruleNight(activeRules: connection.state?.rules))
        if night.update(inputs, settings: settings, at: now) { setNight(night.isOn) }
        let exit = night.aodExitShown(at: now)
        if aodExitShown != exit { aodExitShown = exit }
        if torchState.update(nightOn: nightOn, at: now) { turnTorchOff() }
        if dim.update(minutes: settings.idleDimMin, nightOn: nightOn, promptShown: promptShown,
                      lastTouch: lastTouch, lastPageChange: lastPageChange, at: now) {
            dimmed = dim.isDimmed
            applyProximity()
        }
        let step = PixelShift.step(enabled: settings.pixelShift, at: now)
        if step != shiftStep {
            shiftStep = step
            let o = PixelShift.panelOffset(enabled: settings.pixelShift, at: now)
            panelOffset = CGSize(width: o.x, height: o.y)
        }
        guidedAccessRefresh()
    }

    private func setNight(_ on: Bool) {
        guard nightOn != on else { return }
        nightOn = on
        if !on {
            // The flashlight belongs to the night screen and never outlasts it.
            turnTorchOff()
            aodExitShown = false
        } else if dimmed {
            dim.wake(at: Date())
            dimmed = false
        }
        applyBrightness()
        applyProximity()
    }
}
