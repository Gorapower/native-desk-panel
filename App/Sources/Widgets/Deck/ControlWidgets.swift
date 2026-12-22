import DeskPanelKit
import SwiftUI

/// Reports a finger going down and lifting on a view (with the touch kept while it slides), for hold controls. The
/// end is taken from the gesture state resetting, which happens when the touch lifts and also when the system
/// cancels the gesture (where `onEnded` is not called).
private struct HoldGesture: ViewModifier {
    let disabled: Bool
    let down: () -> Void
    let up: () -> Void
    @GestureState private var touching = false
    @State private var pressed = false

    func body(content: Content) -> some View {
        content
            .gesture(DragGesture(minimumDistance: 0).updating($touching) { _, state, _ in state = true })
            .onChange(of: touching) { _, isTouching in
                if isTouching {
                    guard !pressed, !disabled else { return }
                    pressed = true
                    down()
                } else if pressed {
                    pressed = false
                    up()
                }
            }
    }
}

extension View {
    fileprivate func onHold(disabled: Bool, down: @escaping () -> Void, up: @escaping () -> Void) -> some View {
        modifier(HoldGesture(disabled: disabled, down: down, up: up))
    }
}

/// Push to talk: hold to open the microphone. The lease is renewed every second and ended when the finger lifts,
/// the app leaves the screen or the widget leaves the page.
struct PushToTalkDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel
    @State private var ptt: PushToTalkController
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.widgetSpace) private var space

    init(context: WidgetContext) {
        self.context = context
        let model = DeckWidgetModel(connection: context.connection)
        _model = State(initialValue: model)
        _ptt = State(initialValue: PushToTalkController(client: model.client))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "mic.fill", tint: .orange) { snapshot in
            let options = DeckOptions(context.options)
            let device = DeckRules.pushToTalkDevice(snapshot, options: options)
            let unavailable = DeckRules.pushToTalkUnavailable(snapshot, options: options, os: DeckLocal.os(context))
            let warning = unavailable ?? ptt.message
            if let unavailable, space.isCompact {
                WidgetMessage(text: unavailable, symbol: "mic.slash")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ControlTile(title: ptt.phase == .talking ? L("Talking") : ptt.phase == .opening ? L("Opening…") : L("Hold to talk"),
                                symbol: ptt.phase == .talking ? "mic.fill" : "mic.slash.fill", tint: ptt.phase == .talking ? .red : .orange,
                                state: ptt.phase == .talking ? .on : ptt.phase == .opening ? .armed : .action, isBusy: ptt.phase == .opening)
                        .disabled(unavailable != nil)
                        .onHold(disabled: unavailable != nil || device == nil, down: {
                            guard let device else { return }
                            DeckHaptics.heavy()
                            ptt.press(device: device)
                        }, up: {
                            ptt.release()
                        })
                        .accessibilityElement(children: .ignore)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("Push to talk")
                        .accessibilityValue(ptt.phase == .talking ? L("Microphone open") : L("Microphone closed"))
                        .accessibilityIdentifier("deck-ptt")
                    if warning != nil || !space.isCompact {
                        ControlNote(text: warning ?? L("Release to restore the microphone"), isWarning: warning != nil)
                    }
                }
            }
        }
        .onDisappear { ptt.release() }
        .onScreenChange { if !$0 { ptt.release() } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { ptt.release() } }
    }
}

/// Power controls: sleep, restart, shut down and (when shown) hibernate, each behind a hold. Pressing arms the
/// action on the computer; only if the button is still held about two seconds later is it confirmed.
struct PowerDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel
    /// One per action; the buttons shown follow the widget's options as they are now (a button taken away
    /// releases its hold as it leaves the screen).
    @State private var all: [PowerConfirmController]
    @Environment(\.widgetSpace) private var space

    init(context: WidgetContext) {
        self.context = context
        let model = DeckWidgetModel(connection: context.connection)
        _model = State(initialValue: model)
        _all = State(initialValue: PowerAction.allCases.map { PowerConfirmController(action: $0, client: model.client) })
    }

    private var controllers: [PowerConfirmController] {
        let shown = DeckRules.powerActions(options: DeckOptions(context.options))
        return all.filter { shown.contains($0.action) }
    }

    var body: some View {
        let last = controllers.filter { $0.message != nil }.max { ($0.pressedAt ?? .distantPast) < ($1.pressedAt ?? .distantPast) }
        let hint = L("Hold for 2 seconds")
        let hasNote = space.size.height >= 130
        DeckCard(context: context, model: model, symbol: "power", tint: .red, namesItself: true,
                 note: hasNote || model.feed.snapshot?.allowPower != true ? "" : hint) { snapshot in
            let locked = L("Enable power controls in the computer's settings.")
            if !snapshot.allowPower, space.isCompact {
                WidgetMessage(text: locked, symbol: "lock.fill").accessibilityIdentifier("deck-power-status")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ControlGrid(items: controllers.map { PowerKey(id: $0.action, controller: $0) }, minWidth: space.isCompact ? 36 : 72) { key in
                        PowerHoldButton(controller: key.controller, allowed: snapshot.allowPower)
                            // Without room for the note the outcome passes over the buttons; a tap is told how to do it.
                            .onChange(of: key.controller.message) { _, message in
                                guard !hasNote, let message else { return }
                                let released = message == L("Released before confirming: nothing was done.")
                                model.show(released ? hint : message, error: !key.controller.succeeded)
                            }
                    }
                    if hasNote {
                        ControlNote(text: !snapshot.allowPower ? locked : last?.message ?? hint, isWarning: !snapshot.allowPower)
                            .accessibilityIdentifier("deck-power-status")
                    }
                }
            }
        }
    }

    private struct PowerKey: Identifiable {
        let id: PowerAction
        let controller: PowerConfirmController
    }
}

private struct PowerHoldButton: View {
    let controller: PowerConfirmController
    let allowed: Bool
    @Environment(\.scenePhase) private var scenePhase

    private var title: String {
        switch controller.action {
        case .sleep: return L("Sleep")
        case .restart: return L("Restart")
        case .shutdown: return L("Shut down")
        case .hibernate: return L("Hibernate")
        }
    }

    private var holdLabel: String {
        switch controller.action {
        case .sleep: return L("Hold to sleep")
        case .restart: return L("Hold to restart")
        case .shutdown: return L("Hold to shut down")
        case .hibernate: return L("Hold to hibernate")
        }
    }

    private var symbol: String {
        switch controller.action {
        case .sleep: return "moon.zzz.fill"
        case .restart: return "arrow.clockwise"
        case .shutdown: return "power"
        case .hibernate: return "snowflake"
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: controller.phase == .idle)) { timeline in
            ControlTile(title: title, symbol: symbol, tint: .red, state: controller.phase == .idle ? .action : .armed,
                        progress: progress(at: timeline.date))
        }
        .disabled(!allowed)
        .onHold(disabled: !allowed, down: {
            DeckHaptics.heavy()
            controller.press()
        }, up: {
            controller.release()
        })
        .onChange(of: controller.succeeded) { _, done in if done { DeckHaptics.success() } }
        .onDisappear { controller.release() }
        .onScreenChange { if !$0 { controller.release() } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { controller.release() } }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(holdLabel)
        .accessibilityIdentifier("deck-power-\(controller.action.rawValue)")
    }

    private func progress(at date: Date) -> Double {
        switch controller.phase {
        case .idle: return 0
        case .arming:
            guard let start = controller.pressedAt else { return 0.05 }
            return min(0.3, date.timeIntervalSince(start) / 2)
        case let .holding(confirmAt):
            let total = controller.confirmDelay
            return 0.3 + 0.7 * max(0, min(1, 1 - confirmAt.timeIntervalSince(date) / total))
        case .confirming: return 1
        }
    }
}

/// Emergency mute (`panic-mute`) and "Mics off, camera off": one big button, then "Unmute microphones" while there
/// are microphones the panel's mute closed.
struct MuteAllDeckWidget: View {
    let context: WidgetContext
    let camera: Bool
    @State private var model: DeckWidgetModel
    @Environment(\.widgetSpace) private var space

    init(context: WidgetContext, camera: Bool) {
        self.context = context
        self.camera = camera
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: camera ? "video.slash.fill" : "speaker.slash.fill", tint: .red, namesItself: true) { snapshot in
            // The full names do not fit a narrow card; VoiceOver says them everywhere.
            let short = space.size.width < 240
            let muteName = camera ? L("Mute microphones + stop OBS camera") : L("Mute audio + microphones")
            VStack(spacing: 8) {
                ControlButton(title: short ? L("Mute") : muteName,
                              symbol: camera ? "mic.slash.fill" : "speaker.slash.fill", tint: .red, isBusy: model.isBusy("mute")) {
                    Task { await mute() }
                }
                .accessibilityLabel(muteName)
                .accessibilityIdentifier("deck-mute-all")
                if snapshot.micsToUnmute > 0 {
                    ControlButton(title: short ? L("Unmute") : L("Unmute microphones"), symbol: "mic.fill", isBusy: model.isBusy("unmute")) {
                        Task { await unmute() }
                    }
                    .accessibilityLabel("Unmute microphones")
                }
            }
        }
    }

    private func mute() async {
        if !camera {
            await model.perform(.panic, key: "mute", done: L("Audio and microphones muted"))
            return
        }
        // The answer says what happened to the microphones and to the camera, also when one part failed.
        let result = await model.perform(.micsCameraOff, key: "mute")
        if let result, result.camera != nil || result.mics != nil {
            model.show(DeckRules.micsCameraText(result), error: !result.ok, for: 6)
        }
    }

    private func unmute() async {
        let result = await model.perform(.micsOn, key: "unmute")
        if let result, result.mics != nil { model.show(DeckRules.micsOnText(result), error: !result.ok) }
    }
}

/// Virtual desktops (previous / next) and Lock and displays (lock, display off): two buttons each.
struct TwoButtonDeckWidget: View {
    enum Kind { case desktops, systemKeys }

    let context: WidgetContext
    let kind: Kind
    @State private var model: DeckWidgetModel

    init(context: WidgetContext, kind: Kind) {
        self.context = context
        self.kind = kind
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: kind == .desktops ? "rectangle.split.3x1.fill" : "lock.display",
                 tint: kind == .desktops ? .indigo : .blue, namesItself: true) { _ in
            ControlGrid(keys, maxHeight: 200)
        }
    }

    private var keys: [ControlItem] {
        kind == .desktops
            ? [key(L("Previous desktop"), "chevron.left", .desktop(step: -1)), key(L("Next desktop"), "chevron.right", .desktop(step: 1))]
            : [key(L("Lock"), "lock.fill", .lock), key(L("Display off"), "display", .monitorOff)]
    }

    private func key(_ title: String, _ symbol: String, _ command: DeckCommand) -> ControlItem {
        ControlItem(id: title, title: title, symbol: symbol, tint: kind == .desktops ? .indigo : .blue, isBusy: model.isBusy(title)) {
            Task { await model.perform(command, key: title) }
        }
    }
}

/// Display brightness: one slider per monitor (or the pinned one); a monitor without DDC/CI shows as unavailable.
struct BrightnessDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "sun.max.fill", tint: .yellow) { snapshot in
            let pinned = DeckOptions(context.options).device
            let monitors = snapshot.monitors.filter { pinned == nil || $0.id == pinned }
            if monitors.isEmpty {
                WidgetMessage(text: snapshot.hardwareLoading ? L("Looking for displays…") : L("No adjustable displays found."), symbol: "display")
            } else {
                WidgetRows(data: monitors, spacing: 12, scrolls: true) { monitor in
                    SliderRow(title: monitor.name, value: monitor.brightness.map { "\($0)%" } ?? L("DDC/CI unavailable"),
                              hasSlider: monitor.brightness != nil) {
                        Image(systemName: "sun.min.fill").accessibilityHidden(true)
                    } control: {
                        ValueSlider(value: Double(monitor.brightness ?? 0), range: 0...100, label: L("\(monitor.name) brightness"),
                                    disabled: monitor.brightness == nil) { value in
                            await model.perform(.brightness(monitor: monitor.id, value: Int(value)))
                        }
                    } trailing: {
                        if monitor.brightness != nil { Image(systemName: "sun.max.fill").accessibilityHidden(true) }
                    }
                }
            }
        }
    }
}
