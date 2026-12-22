import DeskPanelKit
import SwiftUI

/// Application mixer, application volume, device volume, channel balance, audio levels and microphone: rows of a
/// fader, a mute button and a level meter, for the computer's applications or devices.
struct AudioDeckWidget: View {
    let context: WidgetContext
    let mode: DeckWidgetKind.AudioMode
    @State private var model: DeckWidgetModel
    @ScaledMetric(relativeTo: .caption) private var unit: CGFloat = 1

    init(context: WidgetContext, mode: DeckWidgetKind.AudioMode) {
        self.context = context
        self.mode = mode
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    private var symbol: String {
        switch mode {
        case .apps, .app: return "slider.vertical.3"
        case .output: return "speaker.wave.2.fill"
        case .balance: return "dial.medium.fill"
        case .meter: return "waveform"
        case .microphone: return "mic.fill"
        }
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: symbol, tint: mode == .microphone ? .orange : .blue, namesItself: mode != .meter,
                 meters: DeckWidgetKind.drawsMeters(context.widget.type)) { snapshot in
            switch DeckRules.audioContent(mode, snapshot: snapshot, options: DeckOptions(context.options), os: DeckLocal.os(context)) {
            case let .message(text):
                WidgetMessage(text: text, symbol: "speaker.slash")
            case let .rows(rows):
                if mode != .meter {
                    WidgetRows(data: rows, spacing: 12, scrolls: true) { AudioRowView(row: $0, mode: mode, model: model) }
                } else if context.options["meterStyle"]?.stringValue == "vertical" {
                    columns(rows)
                } else {
                    WidgetRows(data: rows, spacing: 10, scrolls: true) { row in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(row.name).font(.footnote).lineLimit(1)
                            DeckMeter(peak: model.peak(row))
                        }
                    }
                }
            }
        }
    }

    private func columns(_ rows: [DeckRules.AudioRow]) -> some View {
        GeometryReader { geo in
            // Whole columns: as many as fit, the others by scrolling.
            let shown = max(1, min(rows.count, Int((geo.size.width + 8) / (44 * unit + 8))))
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(rows) { row in
                        VStack(spacing: 4) {
                            DeckMeter(peak: model.peak(row), vertical: true)
                            Text(row.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(width: max(0, (geo.size.width - 8 * CGFloat(shown - 1)) / CGFloat(shown)), height: geo.size.height)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

extension DeckWidgetModel {
    fileprivate func peak(_ row: DeckRules.AudioRow) -> Double {
        switch row.target {
        case let .device(d): return feed.peak(device: d)
        case let .session(s): return feed.peak(session: s)
        }
    }
}

private struct AudioRowView: View {
    let row: DeckRules.AudioRow
    let mode: DeckWidgetKind.AudioMode
    let model: DeckWidgetModel

    @Environment(\.widgetSpace) private var space
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1

    var body: some View {
        if mode == .balance, case let .device(device) = row.target {
            let hasRoom = space.size.height >= 158 * unit
            VStack(alignment: .leading, spacing: hasRoom ? 5 : 1) {
                Text(row.name).font(.footnote.weight(.medium)).lineLimit(1)
                if hasRoom { DeckMeter(peak: model.peak(row)) }
                balance(device)
            }
        } else {
            SliderRow(title: row.name, value: row.muted ? L("Muted") : "\(row.volume)", isAlert: row.muted) {} control: {
                VStack(spacing: 2) {
                    DeckMeter(peak: model.peak(row))
                    ValueSlider(value: Double(row.volume), range: 0...100, label: L("\(row.name) volume"), disabled: !row.canControl) { value in
                        await model.perform(row.setVolume(Int(value)))
                    }
                    .opacity(row.muted ? 0.5 : 1)
                }
            } trailing: {
                SymbolButton(symbol: row.muted ? (mode == .microphone ? "mic.slash.fill" : "speaker.slash.fill")
                                               : (mode == .microphone ? "mic.fill" : "speaker.wave.2.fill"),
                             label: row.muted ? L("Unmute \(row.name)") : L("Mute \(row.name)"), tint: .red, state: row.muted ? .on : .off,
                             isBusy: model.isBusy(row.id + "/mute"), size: .small) {
                    Task { await model.perform(row.toggleMute, key: row.id + "/mute") }
                }
                .disabled(!row.canControl)
                .accessibilityIdentifier("deck-mute-\(row.id)")
            }
        }
    }

    @ViewBuilder private func balance(_ device: DeckDevice) -> some View {
        let volumes = device.channelVolumes ?? []
        ForEach(Array([DeckChannel.left, .right].enumerated()), id: \.offset) { index, channel in
            let value = index < volumes.count ? volumes[index] : nil
            HStack(spacing: 8) {
                Text(channel == .left ? "L" : "R").fontWeight(.semibold).foregroundStyle(.secondary).accessibilityHidden(true)
                ValueSlider(value: Double(value ?? 0), range: 0...100, label: channel == .left ? L("Left channel") : L("Right channel"),
                            disabled: value == nil || !device.canControl) { new in
                    await model.perform(.device(id: device.id, volume: Int(new), channel: channel))
                }
                Text(value.map(String.init) ?? L("n/a")).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            }
            .font(.footnote)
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
        case .input: return "mic.fill"
        case .output: return "hifispeaker.fill"
        case .media: return "music.note.list"
        case .plans: return "bolt.fill"
        }
    }

    private var tint: Color {
        switch kind {
        case .input: return .orange
        case .output: return .blue
        case .media: return .pink
        case .plans: return .green
        }
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: symbol, tint: tint, namesItself: true) { snapshot in
            let options = DeckOptions(context.options)
            let stored = context.localStore.value(String.self, for: DeckLocal.playerKey)
            switch DeckRules.chooserContent(kind, snapshot: snapshot, options: options, os: DeckLocal.os(context), storedPlayer: stored) {
            case let .message(text):
                WidgetMessage(text: text, symbol: symbol)
            case let .entries(entries):
                let layout = options.string("layout") ?? "vertical"
                if layout == "horizontal" || layout == "grid" {
                    ControlGrid(items: entries, minWidth: layout == "grid" ? 110 : 80) { entry in
                        ControlButton(title: entry.label, symbol: entry.selected ? "checkmark.circle.fill" : symbol,
                                      state: entry.selected ? .on : .off, isBusy: model.isBusy(entry.id)) { choose(entry, options) }
                            .accessibilityLabel(entry.name)
                            .accessibilityAddTraits(entry.selected ? .isSelected : [])
                    }
                } else {
                    WidgetRows(data: entries, spacing: 0, scrolls: true) { entry in
                        ChoiceRow(title: entry.label, isSelected: entry.selected, isBusy: model.isBusy(entry.id)) { choose(entry, options) }
                            .accessibilityLabel(entry.name)
                    }
                }
            }
        }
    }

    private func choose(_ entry: DeckRules.ChooserEntry, _ options: DeckOptions) {
        if let command = DeckRules.chooserCommand(kind, entry: entry.id, options: options) {
            Task { await model.perform(command, key: entry.id) }
        } else {
            DeckHaptics.tap()
            context.localStore.set(entry.id, for: DeckLocal.playerKey)
        }
    }
}

/// Equalizer (Linux, PipeWire): ten vertical faders in half-dB steps that send when the finger lifts, on/off and
/// reset. Changing it needs the widget's "allow" option on the computer (`options.control`); turning it off always
/// works.
struct EqualizerDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel
    @ScaledMetric(relativeTo: .caption) private var unit: CGFloat = 1

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        let allowed = context.options["control"]?.boolValue == true
        DeckCard(context: context, model: model, symbol: "slider.vertical.3", tint: .blue) { snapshot in
            if let eq = snapshot.equalizer, eq.available {
                Text(eq.enabled ? L("On") : L("Off")).foregroundStyle(.secondary).lineLimit(1)
                SymbolButton(symbol: "arrow.counterclockwise", label: L("Reset"), isBusy: model.isBusy("reset"), size: .small) {
                    Task { await model.perform(.equalizerReset, key: "reset") }
                }
                .disabled(!allowed)
                SymbolButton(symbol: "power", label: eq.enabled ? L("Turn off") : L("Turn on"), state: eq.enabled ? .on : .off,
                             isBusy: model.isBusy("power"), size: .small) {
                    Task { await model.perform(eq.enabled ? .equalizerOff : .equalizerOn, key: "power") }
                }
                .disabled(!eq.enabled && !allowed)
            }
        } content: { snapshot in
            if let eq = snapshot.equalizer, eq.available {
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { geo in
                        // Gains need about 30 points each; the faders still show them where columns are narrower.
                        let showsGain = geo.size.width / CGFloat(max(eq.freqs.count, 1)) >= 30 * unit
                        HStack(spacing: 2) {
                            ForEach(Array(eq.freqs.enumerated()), id: \.offset) { index, hz in
                                let half = DeckRules.halfSteps(index < eq.gains.count ? eq.gains[index] : 0)
                                let limit = Double(DeckRules.halfSteps(eq.limit))
                                VStack(spacing: 2) {
                                    if showsGain { Text(DeckRules.gainText(halfSteps: half)) }
                                    ValueSlider(value: Double(half), range: -limit...limit, label: L("\(hz) hertz"),
                                                disabled: !allowed, vertical: true) { value in
                                        await model.perform(.equalizerBand(index: index, tenthsDB: DeckRules.tenths(halfSteps: Int(value))))
                                    }
                                    Text(DeckRules.frequencyText(hz)).foregroundStyle(.secondary).minimumScaleFactor(0.7)
                                }
                                .font(.caption)
                                .monospacedDigit()
                                .lineLimit(1)
                            }
                        }
                    }
                    if !allowed { ControlNote(text: L("Allow phone control in this widget's settings on the computer.")) }
                }
            } else {
                WidgetMessage(text: snapshot.equalizer?.error ?? L("The equalizer is available on Linux only."), symbol: "slider.vertical.3")
            }
        }
    }
}

/// External mixer (Voicemeeter): strip and bus gains (−60…12 dB) and mute switches configured on the computer.
struct ExternalMixerDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel
    @ScaledMetric(relativeTo: .footnote) private var rowHeight: CGFloat = 50

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "slider.horizontal.3", tint: .blue, namesItself: true) { snapshot in
            let items = DeckRules.mixerItems(snapshot, options: DeckOptions(context.options))
            if items.isEmpty {
                WidgetMessage(text: L("Configure Voicemeeter bindings in the computer's Control Deck settings."), symbol: "slider.horizontal.3")
            } else {
                WidgetRows(data: items, spacing: 12, scrolls: true) { row($0).frame(minHeight: rowHeight) }
            }
        }
    }

    @ViewBuilder private func row(_ item: DeckItem) -> some View {
        let level = Double(item.state ?? "") ?? 0
        let state = item.available ? (item.kind == "mixer" ? "\(Int(level)) dB" : (level > 0 ? L("On") : L("Off"))) : (item.state ?? L("Not connected"))
        if item.kind == "mixer" {
            SliderRow(title: item.name, value: state) {} control: {
                ValueSlider(value: level, range: -60...12, label: L("\(item.name) gain"), disabled: !item.available) { value in
                    await model.perform(.action(id: item.id, value: Int(value)))
                }
            } trailing: {}
        } else {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).font(.footnote.weight(.medium))
                    Text(state).font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                SymbolButton(symbol: level > 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                             label: "\(item.name), \(level > 0 ? L("Turn off") : L("Turn on"))", tint: .red, state: level > 0 ? .on : .off,
                             isBusy: model.isBusy(item.id)) {
                    Task { await model.perform(.action(id: item.id, value: level > 0 ? 0 : 1), key: item.id) }
                }
                .disabled(!item.available)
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
        DeckCard(context: context, model: model, symbol: "speaker.wave.1.fill", tint: .blue) { snapshot in
            let level = DeckOptions(context.options).int("level") ?? 25
            ControlButton(title: snapshot.ducking ? L("Ducking on") : L("Ducking off"), symbol: snapshot.ducking ? "speaker.wave.1.fill" : "speaker.wave.3.fill",
                          state: snapshot.ducking ? .on : .off, isBusy: model.isBusy("duck")) {
                Task { await model.perform(.duck(on: !snapshot.ducking, level: level), key: "duck") }
            }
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
        DeckCard(context: context, model: model, symbol: "person.wave.2.fill", tint: .blue, namesItself: true) { snapshot in
            if snapshot.profiles.isEmpty {
                WidgetMessage(text: L("Save an audio profile in the computer's Control Deck settings."), symbol: "person.wave.2")
            } else {
                ControlGrid(items: snapshot.profiles, minWidth: 88) { profile in
                    ControlButton(title: profile.name, symbol: "person.wave.2.fill", tint: .blue, isBusy: model.isBusy(profile.id)) {
                        Task { await model.perform(.profile(id: profile.id), key: profile.id, done: L("\(profile.name) applied")) }
                    }
                }
            }
        }
    }
}
