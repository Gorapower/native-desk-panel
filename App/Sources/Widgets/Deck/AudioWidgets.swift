import DeskPanelKit
import SwiftUI

/// Application mixer, application volume, device volume, channel balance, audio levels and microphone: rows of a
/// fader, a mute button and a level meter, for the computer's applications or devices.
struct AudioDeckWidget: View {
    let context: WidgetContext
    let mode: DeckWidgetKind.AudioMode
    @State private var model: DeckWidgetModel

    init(context: WidgetContext, mode: DeckWidgetKind.AudioMode) {
        self.context = context
        self.mode = mode
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    private var symbol: String {
        switch mode {
        case .apps, .app: return "slider.vertical.3"
        case .output: return "speaker.wave.2"
        case .balance: return "dial.min"
        case .meter: return "waveform"
        case .microphone: return "mic"
        }
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: symbol, meters: DeckWidgetKind.drawsMeters(context.widget.type)) { snapshot in
            switch DeckRules.audioContent(mode, snapshot: snapshot, options: DeckOptions(context.options), os: DeckLocal.os(context)) {
            case let .message(text):
                DeckMessage(text: text, symbol: "speaker.slash")
            case let .rows(rows):
                if mode == .meter {
                    meters(rows)
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(rows) { row in AudioRowView(row: row, mode: mode, model: model) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
    }

    @ViewBuilder private func meters(_ rows: [DeckRules.AudioRow]) -> some View {
        let vertical = context.options["meterStyle"]?.stringValue == "vertical"
        if vertical {
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(rows) { row in
                    VStack(spacing: 4) {
                        DeckMeter(peak: peak(row), vertical: true)
                        Text(row.name).font(.caption2).lineLimit(1).frame(maxWidth: 70)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.name).font(.caption).lineLimit(1)
                        DeckMeter(peak: peak(row))
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func peak(_ row: DeckRules.AudioRow) -> Double {
        switch row.target {
        case let .device(d): return model.feed.peak(device: d)
        case let .session(s): return model.feed.peak(session: s)
        }
    }
}

private struct AudioRowView: View {
    let row: DeckRules.AudioRow
    let mode: DeckWidgetKind.AudioMode
    let model: DeckWidgetModel

    private var peak: Double {
        switch row.target {
        case let .device(d): return model.feed.peak(device: d)
        case let .session(s): return model.feed.peak(session: s)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(row.name).font(.caption.weight(.medium)).lineLimit(1)
                Spacer(minLength: 4)
                if mode != .balance {
                    Text(verbatim: "\(row.volume)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            DeckMeter(peak: peak)
            if mode == .balance, case let .device(device) = row.target {
                balance(device)
            } else {
                HStack(spacing: 8) {
                    DeckSlider(value: Double(row.volume), range: 0...100, label: L("\(row.name) volume"),
                               disabled: !row.canControl) { value in
                        await model.perform(row.setVolume(Int(value)))
                    }
                    Button {
                        Task { await model.perform(row.toggleMute, key: row.id + "/mute") }
                    } label: {
                        Image(systemName: row.muted ? (mode == .microphone ? "mic.slash.fill" : "speaker.slash.fill")
                                                    : (mode == .microphone ? "mic.fill" : "speaker.wave.2.fill"))
                            .frame(width: 22)
                    }
                    .buttonStyle(.bordered)
                    .tint(row.muted ? .red : .accentColor)
                    .disabled(!row.canControl || model.isBusy(row.id + "/mute"))
                    .accessibilityLabel(row.muted ? L("Unmute \(row.name)") : L("Mute \(row.name)"))
                    .accessibilityIdentifier("deck-mute-\(row.id)")
                }
            }
        }
        .opacity(row.muted ? 0.75 : 1)
    }

    @ViewBuilder private func balance(_ device: DeckDevice) -> some View {
        let volumes = device.channelVolumes ?? []
        ForEach(Array([DeckChannel.left, .right].enumerated()), id: \.offset) { index, channel in
            let value = index < volumes.count ? volumes[index] : nil
            HStack(spacing: 6) {
                Text(channel == .left ? "L" : "R").font(.caption.bold()).frame(width: 14)
                DeckSlider(value: Double(value ?? 0), range: 0...100, label: channel == .left ? L("Left channel") : L("Right channel"),
                           disabled: value == nil || !device.canControl) { new in
                    await model.perform(.device(id: device.id, volume: Int(new), channel: channel))
                }
                Text(value.map(String.init) ?? L("n/a")).font(.caption.monospacedDigit()).frame(width: 28)
            }
        }
    }
}

/// Microphone selection, output selection, media sources and power plans: one button per entry, the current one
/// marked. Devices and plans switch on the computer; a media source is the phone's own pick for this host.
struct ChooserDeckWidget: View {
    let context: WidgetContext
    let kind: DeckWidgetKind.ChooserKind
    @State private var model: DeckWidgetModel

    init(context: WidgetContext, kind: DeckWidgetKind.ChooserKind) {
        self.context = context
        self.kind = kind
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    private var symbol: String {
        switch kind {
        case .input: return "mic"
        case .output: return "hifispeaker"
        case .media: return "music.note.list"
        case .plans: return "bolt.batteryblock"
        }
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: symbol) { snapshot in
            let options = DeckOptions(context.options)
            let stored = context.localStore.value(String.self, for: DeckLocal.playerKey)
            switch DeckRules.chooserContent(kind, snapshot: snapshot, options: options, os: DeckLocal.os(context), storedPlayer: stored) {
            case let .message(text):
                DeckMessage(text: text)
            case let .entries(entries):
                let layout = options.string("layout") ?? "vertical"
                let minWidth: CGFloat = layout == "horizontal" ? 80 : layout == "grid" ? 110 : 600
                DeckButtonGrid(items: entries, minWidth: minWidth, height: 40) { entry in
                    Button {
                        if let command = DeckRules.chooserCommand(kind, entry: entry.id, options: options) {
                            Task { await model.perform(command, key: entry.id) }
                        } else {
                            DeckHaptics.tap()
                            context.localStore.set(entry.id, for: DeckLocal.playerKey)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if entry.selected { Image(systemName: "checkmark.circle.fill") }
                            Text(entry.label).lineLimit(1)
                        }
                    }
                    .buttonStyle(DeckButtonStyle(selected: entry.selected))
                    .disabled(model.isBusy(entry.id))
                    .accessibilityLabel(entry.name)
                    .accessibilityAddTraits(entry.selected ? .isSelected : [])
                }
            }
        }
    }
}

/// Equalizer (Linux, PipeWire): ten vertical faders in half-dB steps that send when the finger lifts, on/off and
/// reset. Changing it needs the widget's "allow" option on the computer (`options.control`); turning it off always
/// works.
struct EqualizerDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "slider.vertical.3") { snapshot in
            let allowed = context.options["control"]?.boolValue == true
            if let eq = snapshot.equalizer, eq.available {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Text(eq.enabled ? L("On") : L("Off")).font(.caption.bold()).foregroundStyle(eq.enabled ? .green : .secondary)
                        Spacer()
                        Button(eq.enabled ? L("Turn off") : L("Turn on")) {
                            Task { await model.perform(eq.enabled ? .equalizerOff : .equalizerOn, key: "power") }
                        }
                        .buttonStyle(.bordered)
                        .disabled((!eq.enabled && !allowed) || model.isBusy("power"))
                        Button("Reset") { Task { await model.perform(.equalizerReset, key: "reset") } }
                            .buttonStyle(.bordered)
                            .disabled(!allowed || model.isBusy("reset"))
                    }
                    .font(.caption)
                    HStack(spacing: 2) {
                        ForEach(Array(eq.freqs.enumerated()), id: \.offset) { index, hz in
                            let half = DeckRules.halfSteps(index < eq.gains.count ? eq.gains[index] : 0)
                            let limit = Double(DeckRules.halfSteps(eq.limit))
                            VStack(spacing: 2) {
                                Text(DeckRules.gainText(halfSteps: half)).font(.system(size: 9).monospacedDigit())
                                DeckSlider(value: Double(half), range: -limit...limit, label: L("\(hz) hertz"),
                                           disabled: !allowed, vertical: true) { value in
                                    await model.perform(.equalizerBand(index: index, tenthsDB: DeckRules.tenths(halfSteps: Int(value))))
                                }
                                Text(DeckRules.frequencyText(hz)).font(.system(size: 9)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if !allowed {
                        Text("Allow phone control in this widget's settings on the computer.")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            } else {
                DeckMessage(text: snapshot.equalizer?.error ?? L("The equalizer is available on Linux only."), symbol: "slider.vertical.3")
            }
        }
    }
}

/// External mixer (Voicemeeter): strip and bus gains (−60…12 dB) and mute switches configured on the computer.
struct ExternalMixerDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "slider.horizontal.3") { snapshot in
            let items = DeckRules.mixerItems(snapshot, options: DeckOptions(context.options))
            if items.isEmpty {
                DeckMessage(text: L("Configure Voicemeeter bindings in the computer's Control Deck settings."))
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(items) { item in row(item) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    @ViewBuilder private func row(_ item: DeckItem) -> some View {
        let level = Double(item.state ?? "") ?? 0
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.name).font(.caption.weight(.medium)).lineLimit(1)
                Spacer()
                Text(item.available ? (item.kind == "mixer" ? "\(Int(level)) dB" : (level > 0 ? L("On") : L("Off"))) : (item.state ?? L("Not connected")))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if item.kind == "mixer" {
                DeckSlider(value: level, range: -60...12, label: L("\(item.name) gain"), disabled: !item.available) { value in
                    await model.perform(.action(id: item.id, value: Int(value)))
                }
            } else {
                Button(level > 0 ? L("Turn off") : L("Turn on")) {
                    Task { await model.perform(.action(id: item.id, value: level > 0 ? 0 : 1), key: item.id) }
                }
                .buttonStyle(DeckButtonStyle(selected: level > 0))
                .frame(height: 34)
                .disabled(!item.available || model.isBusy(item.id))
            }
        }
    }
}

/// Audio ducking: lowers other sound while the microphone picks up a voice (Windows), at `options.level` percent.
struct DuckingDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "speaker.wave.1") { snapshot in
            let level = DeckOptions(context.options).int("level") ?? 25
            Button {
                Task { await model.perform(.duck(on: !snapshot.ducking, level: level), key: "duck") }
            } label: {
                Label(snapshot.ducking ? L("Ducking on") : L("Ducking off"),
                      systemImage: snapshot.ducking ? "speaker.wave.1.fill" : "speaker.wave.3")
            }
            .buttonStyle(DeckButtonStyle(selected: snapshot.ducking))
            .disabled(model.isBusy("duck"))
            .accessibilityValue(snapshot.ducking ? L("On") : L("Off"))
        }
    }
}

/// Audio profiles saved on the computer: one button each.
struct ProfilesDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "person.wave.2") { snapshot in
            if snapshot.profiles.isEmpty {
                DeckMessage(text: L("Save an audio profile in the computer's Control Deck settings."))
            } else {
                DeckButtonGrid(items: snapshot.profiles, minWidth: 100, height: 44) { profile in
                    Button(profile.name) {
                        Task { await model.perform(.profile(id: profile.id), key: profile.id, done: L("\(profile.name) applied")) }
                    }
                    .buttonStyle(DeckButtonStyle())
                    .disabled(model.isBusy(profile.id))
                }
            }
        }
    }
}
