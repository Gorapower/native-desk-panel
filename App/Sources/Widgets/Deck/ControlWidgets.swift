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

    init(context: WidgetContext) {
        self.context = context
        let model = DeckWidgetModel(connection: context.connection)
        _model = State(initialValue: model)
        _ptt = State(initialValue: PushToTalkController(client: model.client))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "mic.badge.plus") { snapshot in
            let options = DeckOptions(context.options)
            let device = DeckRules.pushToTalkDevice(snapshot, options: options)
            let unavailable = DeckRules.pushToTalkUnavailable(snapshot, options: options, os: DeckLocal.os(context))
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(ptt.phase == .talking ? Color.red : ptt.phase == .opening ? Color.orange : Color(.tertiarySystemFill))
                    VStack(spacing: 4) {
                        Image(systemName: ptt.phase == .talking ? "mic.fill" : "mic.slash")
                            .font(.title2)
                        Text(ptt.phase == .talking ? L("Talking") : ptt.phase == .opening ? L("Opening…") : L("Hold to talk"))
                            .font(.callout.weight(.semibold))
                    }
                    .foregroundStyle(ptt.phase == .idle ? Color.primary : Color.white)
                }
                .opacity(unavailable == nil ? 1 : 0.4)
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
                Text(unavailable ?? ptt.message ?? L("Release to restore the microphone"))
                    .font(.caption2)
                    .foregroundStyle(unavailable != nil || ptt.message != nil ? Color.orange : Color.secondary)
                    .lineLimit(2)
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
        DeckCard(context: context, model: model, symbol: "power") { snapshot in
            VStack(spacing: 6) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 6)], spacing: 6) {
                    ForEach(controllers, id: \.action) { controller in
                        PowerHoldButton(controller: controller, allowed: snapshot.allowPower)
                    }
                }
                let message = controllers.compactMap(\.message).last
                Text(!snapshot.allowPower ? L("Enable power controls in the computer's settings.") : message ?? L("Hold for 2 seconds"))
                    .font(.caption2)
                    .foregroundStyle(snapshot.allowPower ? Color.secondary : Color.orange)
                    .lineLimit(2)
                    .accessibilityIdentifier("deck-power-status")
                Spacer(minLength: 0)
            }
        }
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
        case .sleep: return "moon.zzz"
        case .restart: return "arrow.clockwise"
        case .shutdown: return "power"
        case .hibernate: return "snowflake"
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: controller.phase == .idle)) { timeline in
            let progress = progress(at: timeline.date)
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill))
                GeometryReader { proxy in
                    Rectangle().fill(Color.red.opacity(0.85))
                        .frame(width: proxy.size.width * progress)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(spacing: 2) {
                    Image(systemName: symbol).font(.title3)
                    Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(progress > 0.5 ? Color.white : Color.primary)
            }
        }
        .frame(minHeight: 54)
        .opacity(allowed ? 1 : 0.4)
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

    init(context: WidgetContext, camera: Bool) {
        self.context = context
        self.camera = camera
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: camera ? "video.slash" : "speaker.slash") { snapshot in
            VStack(spacing: 6) {
                Button {
                    Task { await mute() }
                } label: {
                    Label(camera ? L("Mute microphones + stop OBS camera") : L("Mute audio + microphones"),
                          systemImage: camera ? "mic.slash.fill" : "speaker.slash.fill")
                }
                .buttonStyle(DeckButtonStyle(tint: .red, prominent: true))
                .disabled(model.isBusy("mute"))
                .accessibilityIdentifier("deck-mute-all")
                if snapshot.micsToUnmute > 0 {
                    Button {
                        Task { await unmute() }
                    } label: {
                        Label("Unmute microphones", systemImage: "mic.fill")
                    }
                    .buttonStyle(DeckButtonStyle())
                    .frame(maxHeight: 44)
                    .disabled(model.isBusy("unmute"))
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
        DeckCard(context: context, model: model, symbol: kind == .desktops ? "rectangle.split.3x1" : "lock.display") { _ in
            let buttons: [(String, String, DeckCommand)] = kind == .desktops
                ? [(L("Previous desktop"), "arrow.left.square", .desktop(step: -1)), (L("Next desktop"), "arrow.right.square", .desktop(step: 1))]
                : [(L("Lock"), "lock.fill", .lock), (L("Display off"), "display", .monitorOff)]
            HStack(spacing: 6) {
                ForEach(Array(buttons.enumerated()), id: \.offset) { item in
                    let (title, symbol, command) = item.element
                    Button {
                        Task { await model.perform(command, key: title) }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: symbol).font(.title3)
                            Text(title).font(.caption)
                        }
                    }
                    .buttonStyle(DeckButtonStyle())
                    .disabled(model.isBusy(title))
                }
            }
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
        DeckCard(context: context, model: model, symbol: "sun.max") { snapshot in
            let pinned = DeckOptions(context.options).device
            let monitors = snapshot.monitors.filter { pinned == nil || $0.id == pinned }
            if monitors.isEmpty {
                DeckMessage(text: snapshot.hardwareLoading ? L("Looking for displays…") : L("No adjustable displays found."), symbol: "display")
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(monitors) { monitor in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(monitor.name).font(.caption.weight(.medium)).lineLimit(1)
                                    Spacer()
                                    Text(monitor.brightness.map { "\($0)%" } ?? L("DDC/CI unavailable"))
                                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                HStack(spacing: 6) {
                                    Image(systemName: "sun.min").font(.caption)
                                    DeckSlider(value: Double(monitor.brightness ?? 0), range: 0...100, label: L("\(monitor.name) brightness"),
                                               disabled: monitor.brightness == nil) { value in
                                        await model.perform(.brightness(monitor: monitor.id, value: Int(value)))
                                    }
                                    Image(systemName: "sun.max").font(.caption)
                                }
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}
