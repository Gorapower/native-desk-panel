import DeskPanelKit
import SwiftUI

/// The OBS Studio widget (`obs`): live and recording state with running timers, the mic, and scene buttons, from
/// `GET /api/obs`. Taps go only to this widget's host and only when the agent reports control.
struct ObsStudioWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<ObsStatus>
    /// The scene on its way to the computer.
    @State private var switching: String?
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: ServiceFeed<ObsStatus>.for(context.connection, path: ObsRules.statusPath))
    }

    var body: some View {
        ServiceCard(title: ServiceTitle.of(context), symbol: "video.fill", tint: .purple, feed: feed, model: model) { status in
            if !status.control, ObsRules.unavailable(status) == nil { ControlLock(reason: ObsRules.controlOff) }
        } content: { status in
            if let reason = ObsRules.unavailable(status) {
                WidgetMessage(text: reason, symbol: "video.slash")
            } else {
                content(status)
            }
        }
        .onAppear { model.feeds = [feed] }
    }

    private func content(_ status: ObsStatus) -> some View {
        let s = status.snapshot
        let showScenes = (DeckOptions(context.options).bool("scenes") ?? true) && !s.scenes.isEmpty
        return GeometryReader { geo in
            // The scenes get tiles where a row of them fits under the rest, else a menu on the scene's name.
            let outputs = min(68 * unit, max(28, min(geo.size.height * 0.45 - 4, geo.size.height - 38)))
            let scenesHaveRoom = geo.size.height >= outputs + 8 + 38 + 8 + 40 * unit
            VStack(alignment: .leading, spacing: 8) {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let now = ProcessInfo.processInfo.systemUptime
                    let _ = timeline.date
                    HStack(spacing: 8) {
                        output(on: s.streaming, label: L("Live"), symbol: "dot.radiowaves.left.and.right", tint: .red,
                               time: ObsRules.elapsed(ms: s.streamMs, running: s.streaming, receivedAt: feed.receivedAt, now: now),
                               command: .toggleStream, control: status.control, id: "obs-stream")
                        output(on: s.recording, label: s.recordPaused ? L("Paused") : L("Recording"), symbol: s.recordPaused ? "pause.fill" : "record.circle",
                               tint: s.recordPaused ? .orange : .red,
                               time: ObsRules.elapsed(ms: s.recordMs, running: s.recording, paused: s.recordPaused,
                                                      receivedAt: feed.receivedAt, now: now),
                               command: .toggleRecord, control: status.control, id: "obs-record")
                    }
                }
                .frame(height: outputs)
                HStack(spacing: 8) {
                    sceneName(s, menu: showScenes && !scenesHaveRoom && status.control)
                    Spacer(minLength: 0)
                    if s.recording {
                        SymbolButton(symbol: s.recordPaused ? "record.circle" : "pause.fill", label: s.recordPaused ? L("Resume recording") : L("Pause recording"),
                                     isBusy: model.isBusy("pause"), size: .small) {
                            Task { await model.action(ObsCommand.toggleRecordPause.path, key: "pause") }
                        }
                        .disabled(!status.control)
                    }
                    if let muted = s.micMuted {
                        SymbolButton(symbol: muted ? "mic.slash.fill" : "mic.fill",
                                     label: muted ? L("Unmute \(s.micName ?? L("microphone"))") : L("Mute \(s.micName ?? L("microphone"))"),
                                     tint: .red, state: muted ? .on : .off, isBusy: model.isBusy("mic"), size: .small) {
                            Task { await model.action(ObsCommand.toggleMic.path, key: "mic") }
                        }
                        .disabled(!status.control)
                        .accessibilityIdentifier("obs-mic")
                    }
                }
                .frame(height: 30)
                if showScenes, scenesHaveRoom {
                    ControlGrid(items: s.scenes.map(ObsName.init), minWidth: 92, maxHeight: 76) { scene in
                        ObsSceneButton(name: scene.id, isShown: scene.id == s.scene, isBusy: switching == scene.id) { show(scene.id, s) }
                            .disabled(!status.control || model.isBusy("scene"))
                            .accessibilityIdentifier("obs-scene-\(scene.id)")
                    }
                }
            }
        }
    }

    private func show(_ scene: String, _ s: ObsSnapshot) {
        guard scene != s.scene, !model.isBusy("scene") else { return }
        switching = scene
        Task {
            await model.action(ObsCommand.scene(scene).path, key: "scene")
            switching = nil
        }
    }

    @ViewBuilder private func sceneName(_ s: ObsSnapshot, menu: Bool) -> some View {
        let title = s.scene ?? L("No scene")
        if menu {
            Menu {
                ForEach(s.scenes, id: \.self) { scene in
                    Button { show(scene, s) } label: {
                        if scene == s.scene { Label(scene, systemImage: "checkmark") } else { Text(scene) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if switching != nil {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
            .disabled(model.isBusy("scene"))
            .accessibilityIdentifier("obs-scene-menu")
        } else {
            Label(title, systemImage: "rectangle.on.rectangle").font(.subheadline.weight(.semibold)).lineLimit(1)
        }
    }

    private func output(on: Bool, label: String, symbol: String, tint: Color, time: Int64, command: ObsCommand, control: Bool,
                        id: String) -> some View {
        ControlButton(title: label, detail: on ? ObsRules.clock(time) : L("Off"), symbol: symbol, tint: tint, state: on ? .on : .off,
                      isBusy: model.isBusy(id)) {
            Task { await model.action(command.path, key: id) }
        }
        .disabled(!control)
        .accessibilityLabel(on ? L("\(label) \(ObsRules.clock(time)). Stop") : L("\(label) off. Start"))
        .accessibilityIdentifier(id)
    }
}

/// A scene as a tile; the one on air is filled and checked.
private struct ObsSceneButton: View {
    let name: String
    let isShown: Bool
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        ControlButton(title: name, symbol: isShown ? "checkmark.circle.fill" : "rectangle.on.rectangle", state: isShown ? .on : .off,
                      isBusy: isBusy, action: action)
            .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

/// Says in a header that the computer does not allow this widget's controls; `reason` is read out, and written under the
/// controls where there is room.
struct ControlLock: View {
    let reason: String

    var body: some View {
        Image(systemName: "lock.fill").foregroundStyle(.orange).accessibilityLabel(reason)
    }
}

struct ObsName: Identifiable {
    let id: String
}

/// The OBS Control Deck widgets (`GET /api/controls/obs`). Control follows what the agent reports in
/// `GET /api/obs` (`control`); the agent refuses otherwise and says why.
struct ObsDeckWidget: View {
    enum Kind {
        case mixer, scenes, sources, recording, replay, transition, camera

        var symbol: String {
            switch self {
            case .mixer: return "slider.vertical.3"
            case .scenes: return "rectangle.on.rectangle"
            case .sources: return "square.3.layers.3d"
            case .recording: return "record.circle"
            case .replay: return "gobackward"
            case .transition: return "wand.and.rays"
            case .camera: return "web.camera"
            }
        }

        var tint: Color { self == .recording ? .red : .purple }
    }

    let context: WidgetContext
    let kind: Kind
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<ObsDeck>
    @State private var statusFeed: ServiceFeed<ObsStatus>
    /// The scene or transition on its way to the computer.
    @State private var choosing: String?
    @Environment(\.widgetSpace) private var space

    init(context: WidgetContext, kind: Kind) {
        self.context = context
        self.kind = kind
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: ServiceFeed<ObsDeck>.for(context.connection, path: ObsRules.deckPath, interval: { _ in 1 }))
        _statusFeed = State(initialValue: ServiceFeed<ObsStatus>.for(context.connection, path: ObsRules.statusPath))
    }

    /// The controls are enabled only once `GET /api/obs` reported `control`.
    private var locked: Bool { statusFeed.value?.control != true }

    var body: some View {
        let refused = statusFeed.value?.control == false
        ServiceCard(title: ServiceTitle.of(context), symbol: kind.symbol, tint: kind.tint, namesItself: !refused, feed: feed, model: model,
                    also: [statusFeed]) { deck in
            if refused, ObsRules.unavailable(deck) == nil { ControlLock(reason: ObsRules.controlOff) }
        } content: { deck in
            if let reason = ObsRules.unavailable(deck) {
                WidgetMessage(text: reason, symbol: "video.slash")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    content(deck)
                    if refused, !space.isCompact { ControlNote(text: ObsRules.controlOff, isWarning: true) }
                }
            }
        }
        .onAppear { model.feeds = [feed, statusFeed] }
    }

    @ViewBuilder private func content(_ deck: ObsDeck) -> some View {
        switch kind {
        case .mixer: mixer(deck)
        case .scenes: scenes(deck)
        case .sources: sources(deck)
        case .recording: recording(deck)
        case .replay: replay(deck)
        case .transition: transition(deck)
        case .camera: camera(deck)
        }
    }

    private func send(_ command: ObsCommand, key: String) {
        Task { await model.deck(command.path, key: key) }
    }

    /// One of several to choose: the tile tapped shows the wait, the others cannot be tapped meanwhile.
    private func choose(_ name: String, _ command: ObsCommand, key: String) {
        guard !model.isBusy(key) else { return }
        choosing = name
        Task {
            await model.deck(command.path, key: key)
            choosing = nil
        }
    }

    // MARK: Mixer

    @ViewBuilder private func mixer(_ deck: ObsDeck) -> some View {
        if deck.inputs.isEmpty {
            WidgetMessage(text: L("No OBS inputs found."), symbol: "slider.vertical.3")
        } else if DeckOptions(context.options).string("layout") == "vertical" {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(deck.inputs) { input in
                        VStack(spacing: 6) {
                            slider(input, vertical: true)
                            muteButton(input)
                            Text(input.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(width: 64)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        } else {
            WidgetRows(data: deck.inputs, spacing: 12, scrolls: true) { input in
                SliderRow(title: input.name, value: input.muted == true ? L("Muted") : input.volume.map { "\($0)%" } ?? L("No audio"),
                          isAlert: input.muted == true, hasSlider: input.volume != nil) {} control: {
                    slider(input, vertical: false).opacity(input.muted == true ? 0.5 : 1)
                } trailing: {
                    muteButton(input)
                }
            }
        }
    }

    private func slider(_ input: ObsInput, vertical: Bool) -> some View {
        ValueSlider(value: Double(input.volume ?? 0), range: 0...100, label: L("\(input.name) volume"),
                    disabled: input.volume == nil || locked, vertical: vertical) { value in
            await model.deck(ObsCommand.deckVolume(input: input.id, percent: Int(value)).path, key: "v:" + input.id)
        }
    }

    private func muteButton(_ input: ObsInput) -> some View {
        SymbolButton(symbol: input.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill",
                     label: input.muted == true ? L("Unmute \(input.name)") : L("Mute \(input.name)"), tint: .red,
                     state: input.muted == true ? .on : .off, isBusy: model.isBusy("m:" + input.id), size: .small) {
            guard let muted = input.muted else { return }
            send(.deckMute(input: input.id, muted: !muted), key: "m:" + input.id)
        }
        .disabled(input.muted == nil || locked)
    }

    // MARK: Scenes and sources

    @ViewBuilder private func scenes(_ deck: ObsDeck) -> some View {
        if deck.scenes.isEmpty {
            WidgetMessage(text: L("No scenes in OBS."), symbol: "rectangle.on.rectangle")
        } else {
            ControlGrid(items: deck.scenes.map(ObsName.init), minWidth: 88) { scene in
                ObsSceneButton(name: scene.id, isShown: scene.id == deck.scene, isBusy: choosing == scene.id) {
                    choose(scene.id, .deckScene(scene.id), key: "scene")
                }
                .disabled(locked || model.isBusy("scene"))
            }
        }
    }

    @ViewBuilder private func sources(_ deck: ObsDeck) -> some View {
        if deck.sources.isEmpty {
            WidgetMessage(text: L("No sources in the current scene."), symbol: "square.3.layers.3d")
        } else {
            ControlGrid(items: deck.sources, minWidth: 88) { source in
                ControlButton(title: source.name, detail: source.enabled ? L("Shown") : L("Hidden"), symbol: source.enabled ? "eye.fill" : "eye.slash.fill",
                              state: source.enabled ? .on : .off, isBusy: model.isBusy("s:\(source.id)")) {
                    send(.deckSource(id: source.id, visible: !source.enabled), key: "s:\(source.id)")
                }
                .disabled(locked)
            }
        }
    }

    // MARK: Outputs

    private func recording(_ deck: ObsDeck) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let now = ProcessInfo.processInfo.systemUptime
            let rec = ObsRules.elapsed(ms: deck.recordMs, running: deck.recording, paused: deck.recordPaused,
                                       receivedAt: feed.receivedAt, now: now)
            let live = ObsRules.elapsed(ms: deck.streamMs, running: deck.streaming, receivedAt: feed.receivedAt, now: now)
            let recTime = deck.recordPaused ? L("Paused \(ObsRules.clock(rec))") : ObsRules.clock(rec)
            ControlGrid([
                ControlItem(id: "obs-deck-record", title: deck.recording ? L("Stop recording") : L("Start recording"), detail: deck.recording ? recTime : "",
                            symbol: deck.recording ? "stop.fill" : "record.circle", tint: .red, state: deck.recording ? .on : .off,
                            isBusy: model.isBusy("record"), isEnabled: !locked) { send(.deckRecord, key: "record") },
                ControlItem(id: "obs-deck-pause", title: deck.recordPaused ? L("Resume") : L("Pause"), symbol: deck.recordPaused ? "play.fill" : "pause.fill",
                            tint: .orange, state: deck.recordPaused ? .on : .off, isBusy: model.isBusy("pause"),
                            isEnabled: deck.recording && !locked) { send(.deckPause, key: "pause") },
                ControlItem(id: "obs-deck-stream", title: deck.streaming ? L("Stop stream") : L("Start stream"),
                            detail: deck.streaming ? ObsRules.clock(live) : "", symbol: "dot.radiowaves.left.and.right", tint: .red,
                            state: deck.streaming ? .on : .off, isBusy: model.isBusy("stream"), isEnabled: !locked) { send(.deckStream, key: "stream") },
            ])
        }
    }

    private func replay(_ deck: ObsDeck) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ControlGrid([
                ControlItem(id: "obs-deck-replay", title: deck.replayActive == true ? L("Stop buffer") : L("Start buffer"),
                            symbol: deck.replayActive == true ? "stop.fill" : "gobackward", state: deck.replayActive == true ? .on : .off,
                            isBusy: model.isBusy("replay"), isEnabled: deck.replayAvailable && !locked) { send(.deckReplay, key: "replay") },
                ControlItem(id: "obs-deck-save", title: L("Save replay"), symbol: "square.and.arrow.down",
                            isBusy: model.isBusy("save"), isEnabled: deck.replayActive == true && !locked) { send(.deckSaveReplay, key: "save") },
            ])
            if !deck.replayAvailable { ControlNote(text: L("The replay buffer is off in OBS.")) }
        }
    }

    private func camera(_ deck: ObsDeck) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ControlButton(title: deck.cameraActive == true ? L("Stop virtual camera") : L("Start virtual camera"), symbol: "web.camera.fill",
                          state: deck.cameraActive == true ? .on : .off, isBusy: model.isBusy("camera")) {
                send(.deckCamera, key: "camera")
            }
            .disabled(!deck.cameraAvailable || locked)
            if !deck.cameraAvailable { ControlNote(text: L("OBS's virtual camera is unavailable.")) }
        }
    }

    // MARK: Transition

    private func transition(_ deck: ObsDeck) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ControlGrid(items: deck.transitions.map(ObsName.init), minWidth: 80, maxHeight: 76) { item in
                let isUsed = item.id == deck.transition
                ControlButton(title: item.id, symbol: isUsed ? "checkmark.circle.fill" : "wand.and.rays", state: isUsed ? .on : .off,
                              isBusy: choosing == item.id) {
                    choose(item.id, .deckTransition(item.id), key: "transition")
                }
                .disabled(locked || model.isBusy("transition"))
                .accessibilityAddTraits(isUsed ? .isSelected : [])
            }
            if space.isCompact {
                duration(deck).frame(height: 30)
            } else {
                SliderRow(title: L("Duration"), value: deck.duration.map { "\($0) ms" } ?? L("Fixed")) {} control: { duration(deck) } trailing: {}
            }
        }
    }

    private func duration(_ deck: ObsDeck) -> some View {
        ValueSlider(value: Double(deck.duration ?? 300), range: 50...10_000, step: 50, label: L("Transition duration"),
                    disabled: deck.duration == nil || locked) { value in
            await model.deck(ObsCommand.deckDuration(ms: ObsRules.durationStep(value)).path, key: "duration")
        }
    }
}
