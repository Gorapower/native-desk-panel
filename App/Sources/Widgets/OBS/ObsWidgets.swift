import DeskPanelKit
import SwiftUI

/// The OBS Studio widget (`obs`): live and recording state with running timers, the mic, and scene buttons, from
/// `GET /api/obs`. Taps go only to this widget's host and only when the agent reports control.
struct ObsStudioWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<ObsStatus>

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: ServiceFeed<ObsStatus>.for(context.connection, path: ObsRules.statusPath))
    }

    var body: some View {
        ServiceCard(title: ServiceTitle.of(context), symbol: "video.circle", feed: feed, model: model) { status in
            if let reason = ObsRules.unavailable(status) {
                DeckMessage(text: reason, symbol: "video.slash")
            } else {
                content(status)
            }
        }
        .onAppear { model.feeds = [feed] }
    }

    @ViewBuilder private func content(_ status: ObsStatus) -> some View {
        let s = status.snapshot
        let showScenes = DeckOptions(context.options).bool("scenes") ?? true
        VStack(alignment: .leading, spacing: 8) {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let now = ProcessInfo.processInfo.systemUptime
                let _ = timeline.date
                HStack(spacing: 6) {
                    pill(on: s.streaming, label: L("LIVE"), tint: .red,
                         time: ObsRules.elapsed(ms: s.streamMs, running: s.streaming, receivedAt: feed.receivedAt, now: now),
                         command: .toggleStream, control: status.control, id: "obs-stream")
                    pill(on: s.recording, label: s.recordPaused ? L("PAUSED") : L("REC"), tint: s.recordPaused ? .orange : .red,
                         time: ObsRules.elapsed(ms: s.recordMs, running: s.recording, paused: s.recordPaused,
                                                receivedAt: feed.receivedAt, now: now),
                         command: .toggleRecord, control: status.control, id: "obs-record")
                }
                .frame(maxHeight: 56)
            }
            HStack(spacing: 6) {
                Label(s.scene ?? L("No scene"), systemImage: "rectangle.on.rectangle")
                    .font(.callout.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if s.recording {
                    Button {
                        Task { await model.action(ObsCommand.toggleRecordPause.path, key: "pause") }
                    } label: {
                        Image(systemName: s.recordPaused ? "record.circle" : "pause.fill")
                    }
                    .buttonStyle(ServiceButtonStyle())
                    .frame(width: 44, height: 34)
                    .disabled(!status.control || model.isBusy("pause"))
                    .accessibilityLabel(s.recordPaused ? L("Resume recording") : L("Pause recording"))
                }
                if let muted = s.micMuted {
                    Button {
                        Task { await model.action(ObsCommand.toggleMic.path, key: "mic") }
                    } label: {
                        Image(systemName: muted ? "mic.slash.fill" : "mic.fill")
                    }
                    .buttonStyle(ServiceButtonStyle(tint: .red, selected: muted))
                    .frame(width: 44, height: 34)
                    .disabled(!status.control || model.isBusy("mic"))
                    .accessibilityLabel(muted ? L("Unmute \(s.micName ?? L("microphone"))") : L("Mute \(s.micName ?? L("microphone"))"))
                    .accessibilityIdentifier("obs-mic")
                }
            }
            if showScenes, !s.scenes.isEmpty {
                DeckButtonGrid(items: s.scenes.map(ObsName.init), minWidth: 96, height: 44) { scene in
                    Button(scene.id) {
                        guard scene.id != s.scene else { return }
                        Task { await model.action(ObsCommand.scene(scene.id).path, key: "scene") }
                    }
                    .buttonStyle(ServiceButtonStyle(selected: scene.id == s.scene))
                    .disabled(!status.control || model.isBusy("scene"))
                    .accessibilityAddTraits(scene.id == s.scene ? .isSelected : [])
                    .accessibilityIdentifier("obs-scene-\(scene.id)")
                }
            } else {
                Spacer(minLength: 0)
            }
            if !status.control {
                Text(ObsRules.controlOff).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }

    private func pill(on: Bool, label: String, tint: Color, time: Int64, command: ObsCommand, control: Bool,
                      id: String) -> some View {
        Button {
            Task { await model.action(command.path, key: id) }
        } label: {
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    Circle().fill(on ? tint : Color.secondary.opacity(0.4)).frame(width: 8, height: 8)
                    Text(label).font(.caption.weight(.bold))
                }
                Text(on ? ObsRules.clock(time) : L("off")).font(.callout.monospacedDigit())
            }
        }
        .buttonStyle(ServiceButtonStyle(tint: tint, selected: on))
        .disabled(!control || model.isBusy(id))
        .accessibilityLabel(on ? L("\(label) \(ObsRules.clock(time)). Stop") : L("\(label) off. Start"))
        .accessibilityIdentifier(id)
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
    }

    let context: WidgetContext
    let kind: Kind
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<ObsDeck>
    @State private var statusFeed: ServiceFeed<ObsStatus>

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
        ServiceCard(title: ServiceTitle.of(context), symbol: kind.symbol, feed: feed, model: model, also: [statusFeed]) { deck in
            if let reason = ObsRules.unavailable(deck) {
                DeckMessage(text: reason, symbol: "video.slash")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    content(deck)
                    if statusFeed.value?.control == false {
                        Text(ObsRules.controlOff).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    }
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

    // MARK: Mixer

    @ViewBuilder private func mixer(_ deck: ObsDeck) -> some View {
        if deck.inputs.isEmpty {
            DeckMessage(text: L("No OBS inputs found."), symbol: "slider.vertical.3")
        } else if DeckOptions(context.options).string("layout") == "vertical" {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(deck.inputs) { input in
                        VStack(spacing: 4) {
                            DeckSlider(value: Double(input.volume ?? 0), range: 0...100, label: L("\(input.name) volume"),
                                       disabled: input.volume == nil || locked, vertical: true) { value in
                                await model.deck(ObsCommand.deckVolume(input: input.id, percent: Int(value)).path, key: "v:" + input.id)
                            }
                            .frame(width: 36)
                            muteButton(input)
                            Text(input.name).font(.caption2).lineLimit(2).multilineTextAlignment(.center).frame(width: 64)
                        }
                    }
                }
            }
        } else {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(deck.inputs) { input in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(input.name).font(.caption.weight(.medium)).lineLimit(1)
                                Spacer()
                                Text(input.volume.map { "\($0)%" } ?? L("No audio")).font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            if input.volume != nil || input.muted != nil {
                            HStack(spacing: 6) {
                                DeckSlider(value: Double(input.volume ?? 0), range: 0...100, label: L("\(input.name) volume"),
                                           disabled: input.volume == nil || locked) { value in
                                    await model.deck(ObsCommand.deckVolume(input: input.id, percent: Int(value)).path, key: "v:" + input.id)
                                }
                                muteButton(input)
                            }
                            }
                        }
                    }
                }
            }
        }
    }

    private func muteButton(_ input: ObsInput) -> some View {
        Button {
            guard let muted = input.muted else { return }
            send(.deckMute(input: input.id, muted: !muted), key: "m:" + input.id)
        } label: {
            Image(systemName: input.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill")
        }
        .buttonStyle(ServiceButtonStyle(tint: .red, selected: input.muted == true))
        .frame(width: 40, height: 30)
        .disabled(input.muted == nil || locked || model.isBusy("m:" + input.id))
        .accessibilityLabel(input.muted == true ? L("Unmute \(input.name)") : L("Mute \(input.name)"))
    }

    // MARK: Scenes and sources

    @ViewBuilder private func scenes(_ deck: ObsDeck) -> some View {
        if deck.scenes.isEmpty {
            DeckMessage(text: L("No scenes in OBS."), symbol: "rectangle.on.rectangle")
        } else {
            DeckButtonGrid(items: deck.scenes.map(ObsName.init), minWidth: 96, height: 44) { scene in
                Button(scene.id) { send(.deckScene(scene.id), key: "scene") }
                    .buttonStyle(ServiceButtonStyle(selected: scene.id == deck.scene))
                    .disabled(locked || model.isBusy("scene"))
                    .accessibilityAddTraits(scene.id == deck.scene ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private func sources(_ deck: ObsDeck) -> some View {
        if deck.sources.isEmpty {
            DeckMessage(text: L("No sources in the current scene."), symbol: "square.3.layers.3d")
        } else {
            DeckButtonGrid(items: deck.sources, minWidth: 110, height: 44) { source in
                Button {
                    send(.deckSource(id: source.id, visible: !source.enabled), key: "s:\(source.id)")
                } label: {
                    Label(source.name, systemImage: source.enabled ? "eye.fill" : "eye.slash")
                }
                .buttonStyle(ServiceButtonStyle(selected: source.enabled))
                .disabled(locked || model.isBusy("s:\(source.id)"))
                .accessibilityValue(source.enabled ? L("Shown") : L("Hidden"))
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
            HStack(spacing: 6) {
                Button {
                    send(.deckRecord, key: "record")
                } label: {
                    VStack(spacing: 2) {
                        Label(deck.recording ? L("Stop recording") : L("Start recording"), systemImage: "record.circle")
                        if deck.recording { Text(deck.recordPaused ? L("Paused \(ObsRules.clock(rec))") : ObsRules.clock(rec)).font(.caption.monospacedDigit()) }
                    }
                }
                .buttonStyle(ServiceButtonStyle(tint: .red, selected: deck.recording))
                .disabled(locked || model.isBusy("record"))
                Button {
                    send(.deckPause, key: "pause")
                } label: {
                    Label(deck.recordPaused ? L("Resume") : L("Pause"), systemImage: deck.recordPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(ServiceButtonStyle(tint: .orange, selected: deck.recordPaused))
                .disabled(!deck.recording || locked || model.isBusy("pause"))
                Button {
                    send(.deckStream, key: "stream")
                } label: {
                    VStack(spacing: 2) {
                        Label(deck.streaming ? L("Stop stream") : L("Start stream"), systemImage: "dot.radiowaves.left.and.right")
                        if deck.streaming { Text(ObsRules.clock(live)).font(.caption.monospacedDigit()) }
                    }
                }
                .buttonStyle(ServiceButtonStyle(tint: .red, selected: deck.streaming))
                .disabled(locked || model.isBusy("stream"))
            }
        }
    }

    private func replay(_ deck: ObsDeck) -> some View {
        HStack(spacing: 6) {
            Button {
                send(.deckReplay, key: "replay")
            } label: {
                Label(deck.replayActive == true ? L("Stop buffer") : L("Start buffer"), systemImage: "gobackward")
                    .labelStyle(StackedLabel())
            }
            .buttonStyle(ServiceButtonStyle(selected: deck.replayActive == true))
            .disabled(!deck.replayAvailable || locked || model.isBusy("replay"))
            Button {
                send(.deckSaveReplay, key: "save")
            } label: {
                Label("Save replay", systemImage: "square.and.arrow.down")
                    .labelStyle(StackedLabel())
            }
            .buttonStyle(ServiceButtonStyle(prominent: deck.replayActive == true))
            .disabled(deck.replayActive != true || locked || model.isBusy("save"))
        }
        .overlay(alignment: .bottom) {
            if !deck.replayAvailable {
                Text("The replay buffer is off in OBS.").font(.caption2).foregroundStyle(.secondary).offset(y: 16)
            }
        }
    }

    private func camera(_ deck: ObsDeck) -> some View {
        VStack(spacing: 4) {
            Button {
                send(.deckCamera, key: "camera")
            } label: {
                Label(deck.cameraActive == true ? L("Stop virtual camera") : L("Start virtual camera"), systemImage: "web.camera")
            }
            .buttonStyle(ServiceButtonStyle(selected: deck.cameraActive == true))
            .disabled(!deck.cameraAvailable || locked || model.isBusy("camera"))
            if !deck.cameraAvailable {
                Text("OBS's virtual camera is unavailable.").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Transition

    private func transition(_ deck: ObsDeck) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            DeckButtonGrid(items: deck.transitions.map(ObsName.init), minWidth: 84, height: 40) { item in
                Button(item.id) { send(.deckTransition(item.id), key: "transition") }
                    .buttonStyle(ServiceButtonStyle(selected: item.id == deck.transition))
                    .disabled(locked || model.isBusy("transition"))
                    .accessibilityAddTraits(item.id == deck.transition ? .isSelected : [])
            }
            HStack {
                Text("Duration").font(.caption)
                DeckSlider(value: Double(deck.duration ?? 300), range: 50...10_000, step: 50, label: L("Transition duration"),
                           disabled: deck.duration == nil || locked) { value in
                    await model.deck(ObsCommand.deckDuration(ms: ObsRules.durationStep(value)).path, key: "duration")
                }
                Text(deck.duration.map { "\($0) ms" } ?? L("Fixed")).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(minWidth: 56, alignment: .trailing)
            }
        }
    }
}

/// An icon above its title, for buttons in small cells.
struct StackedLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 3) {
            configuration.icon
            configuration.title.font(.caption.weight(.medium))
        }
    }
}
