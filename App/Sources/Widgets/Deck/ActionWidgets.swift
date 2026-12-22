import DeskPanelKit
import SwiftUI
import UIKit

/// The 25 action groups (application dock, keyboard shortcuts, macro pad, window layouts, project launcher, snippets,
/// presentation, display/focus/meeting profiles, meeting and Discord keys, build and test, development servers,
/// services, GitHub workflows, script pad, soundboard, audio routing, MIDI and OSC pads): the computer's Control Deck
/// bindings of the group's kinds, one button each with its state. Development servers and the soundboard add Stop.
struct ActionGroupDeckWidget: View {
    let context: WidgetContext
    let kinds: [String]
    @State private var model: DeckWidgetModel

    init(context: WidgetContext, kinds: [String]) {
        self.context = context
        self.kinds = kinds
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    private var type: String { context.widget.type }

    var body: some View {
        DeckCard(context: context, model: model, symbol: Self.symbol(type), tint: Self.tint(type), namesItself: true) { snapshot in
            let items = DeckRules.actionItems(type: type, kinds: kinds, snapshot: snapshot, options: DeckOptions(context.options))
            if items.isEmpty {
                WidgetMessage(text: L("Assign controls in the computer's Control Deck settings."), symbol: Self.symbol(type))
            } else {
                let canStop = DeckRules.stopCommand(type: type, item: items[0]) != nil
                ControlGrid(items: items, minWidth: canStop ? 132 : 100) { item in
                    HStack(spacing: 6) {
                        let isOn = ["Running", "Playing", "Active"].contains(item.state ?? "")
                        ControlButton(title: item.name, detail: Self.stateText(item), symbol: isOn ? Self.onSymbol(type) : Self.itemSymbol(type),
                                      tint: isOn ? nil : Self.tint(type), state: isOn ? .on : .action, isBusy: model.isBusy(item.id)) {
                            Task {
                                await model.perform(DeckRules.actionCommand(type: type, item: item), key: item.id,
                                                    done: item.kind == "workflow" ? L("\(item.name): accepted by GitHub") : nil)
                            }
                        }
                        .disabled(!item.available)
                        .accessibilityIdentifier("deck-action-\(item.id)")
                        if let stop = DeckRules.stopCommand(type: type, item: item) {
                            SymbolButton(symbol: "stop.fill", label: L("Stop \(item.name)"), isBusy: model.isBusy(item.id + "/stop"),
                                         size: .small) {
                                Task { await model.perform(stop, key: item.id + "/stop") }
                            }
                        }
                    }
                }
            }
        }
    }

    /// The state in words; "Ready" is what every key is until it is used, so it is left out.
    static func stateText(_ item: DeckItem) -> String {
        switch item.state {
        case nil, "", "Ready": return item.available ? "" : L("Unavailable")
        case "Running": return L("Running")
        case "Playing": return L("Playing")
        case "Stopped": return L("Stopped")
        case let state?: return state
        }
    }

    /// What a key of this group does.
    static func itemSymbol(_ type: String) -> String {
        switch type {
        case "app-dock": return "arrow.up.forward.app.fill"
        case "project-launcher": return "folder.fill"
        case "hotkeys": return "command"
        case "macro-pad", "task-runner", "workflow-runner", "script-pad": return "play.fill"
        case "window-layouts": return "rectangle.split.2x1.fill"
        case "display-profiles": return "display.2"
        case "snippets": return "text.insert"
        case "presentation": return "rectangle.on.rectangle.angled.fill"
        case "focus-profile": return "moon.fill"
        case "meeting-controls", "meeting-profile": return "video.fill"
        case "discord-controls": return "headphones"
        case "services": return "gearshape.2.fill"
        case "soundboard": return "speaker.wave.2.fill"
        case "audio-routing": return "hifispeaker.fill"
        case "midi-pad", "osc-pad": return "music.note"
        default: return symbol(type)
        }
    }

    static func onSymbol(_ type: String) -> String {
        switch type {
        case "soundboard": return "waveform"
        case "dev-servers", "services": return "bolt.fill"
        default: return "checkmark.circle.fill"
        }
    }

    static func tint(_ type: String) -> Color {
        switch type {
        case "focus-profile", "discord-controls": return .indigo
        case "meeting-controls", "meeting-profile", "dev-servers", "services": return .green
        case "soundboard", "midi-pad", "osc-pad": return .pink
        case "presentation", "snippets": return .orange
        case "macro-pad", "script-pad", "task-runner", "workflow-runner": return .purple
        default: return .blue
        }
    }

    static func symbol(_ type: String) -> String {
        switch type {
        case "app-dock", "project-launcher": return "square.grid.2x2"
        case "hotkeys": return "keyboard"
        case "macro-pad", "script-pad": return "list.bullet.rectangle"
        case "window-layouts", "display-profiles": return "rectangle.split.2x1"
        case "snippets": return "text.quote"
        case "presentation": return "play.rectangle"
        case "focus-profile": return "moon.circle"
        case "meeting-controls", "meeting-profile": return "video"
        case "discord-controls": return "headphones"
        case "task-runner": return "hammer"
        case "dev-servers", "services": return "server.rack"
        case "workflow-runner": return "arrow.triangle.branch"
        case "soundboard": return "speaker.wave.3"
        case "audio-routing": return "arrow.triangle.swap"
        case "midi-pad", "osc-pad": return "pianokeys"
        default: return "square.grid.2x2"
        }
    }
}

/// Internet radio: station cards with their logos (initials until one loads); a tap starts a station or stops the
/// one playing. The stream plays on the computer.
struct RadioDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel
    @State private var logos: [String: UIImage] = [:]
    @ScaledMetric(relativeTo: .caption) private var unit: CGFloat = 1
    @Environment(\.widgetSpace) private var space
    @Environment(\.panelLook) private var look

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "radio", tint: .pink) { snapshot in
            let items = DeckRules.actionItems(type: "radio", kinds: ["radio"], snapshot: snapshot, options: DeckOptions(context.options))
            if items.isEmpty {
                WidgetMessage(text: L("Assign radio streams in the computer's Control Deck settings."), symbol: "radio")
            } else if context.options["view"]?.stringValue == "carousel" {
                GeometryReader { geo in
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 10) {
                            ForEach(items) { card($0).frame(width: min(110 * unit, max(36, geo.size.height - 24 * unit))) }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                }
            } else {
                GeometryReader { geo in
                    let columns = max(1, Int((geo.size.width + 10) / (72 * unit + 10)))
                    // A station is a square logo over one line of text; a low card shows one whole row.
                    let side = min((geo.size.width - 10 * CGFloat(columns - 1)) / CGFloat(columns), max(36, geo.size.height - 24 * unit))
                    let rows = stride(from: 0, to: items.count, by: columns).map { first in
                        StationRow(id: first, items: Array(items[first..<min(first + columns, items.count)]))
                    }
                    WidgetRows(data: rows, spacing: 10, scrolls: true) { row in
                        HStack(spacing: 10) {
                            ForEach(row.items) { card($0).frame(width: side).frame(maxWidth: .infinity) }
                            ForEach(row.items.count..<columns, id: \.self) { _ in Color.clear.frame(height: 1) }
                        }
                    }
                }
            }
        }
    }

    private struct StationRow: Identifiable {
        let id: Int
        let items: [DeckItem]
    }

    private func card(_ item: DeckItem) -> some View {
        let playing = item.state == "Playing"
        let key = "\(item.id)#\(item.rev ?? item.name)"
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button {
            Task { await model.perform(.action(id: item.id, op: "toggle"), key: item.id) }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    Color(.tertiarySystemFill)
                    if playing, space.isCompact {
                        Image(systemName: "waveform").font(.body.weight(.semibold)).foregroundStyle(look.accentColor)
                    } else if let logo = logos[key] {
                        Image(uiImage: logo).resizable().scaledToFit().padding(6)
                    } else {
                        Text(DeckRules.radioInitials(item.name)).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(shape)
                .overlay(alignment: .bottomTrailing) {
                    if model.isBusy(item.id) {
                        ProgressView().controlSize(.small).padding(5)
                    } else if playing, !space.isCompact {
                        Image(systemName: "waveform").font(.caption.weight(.bold)).foregroundStyle(look.onAccent)
                            .padding(5).background(look.accentColor, in: Circle()).padding(4)
                    }
                }
                .overlay {
                    if playing { shape.strokeBorder(look.accentColor, lineWidth: 2) }
                }
                Text(item.name).font(.caption.weight(playing ? .semibold : .regular)).lineLimit(1)
            }
        }
        .buttonStyle(PressedStyle())
        .disabled(model.isBusy(item.id))
        .accessibilityLabel(item.name)
        .accessibilityValue(playing ? L("Playing") : L("Stopped"))
        .task(id: key) {
            guard logos[key] == nil else { return }
            if let data = await model.client.radioLogo(id: item.id, rev: item.rev), let image = UIImage(data: data) {
                logos[key] = image
            }
        }
    }
}

/// Meeting timer: a stopwatch kept on the phone (per host), over time after `options.minutes`.
struct MeetingTimerDeckWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    private var storageKey: String { MeetingTimerState.storageKey(widget: context.key, options: context.options) }

    var body: some View {
        let state = context.localStore.value(MeetingTimerState.self, for: storageKey) ?? MeetingTimerState()
        let limit = MeetingTimerState.limit(options: context.options)
        ControlCard(title: DeckOptions(context.options).title ?? L("Meeting timer"), symbol: "timer", tint: .orange) {
            VStack(alignment: .leading, spacing: space.isCompact ? 4 : 8) {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let elapsed = state.elapsed(at: timeline.date)
                    let isOver = elapsed >= limit
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(MeetingTimerState.format(elapsed))
                            .font(.system(space.isCompact ? .title3 : .largeTitle, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .accessibilityIdentifier("deck-meeting-timer")
                        // Over time shows by the symbol as well as by the color.
                        if isOver { Image(systemName: "exclamationmark.circle.fill").font(.headline).accessibilityLabel("Time is up") }
                    }
                    .foregroundStyle(isOver ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                HStack(spacing: 8) {
                    ControlButton(title: state.isRunning ? L("Pause") : L("Start"), symbol: state.isRunning ? "pause.fill" : "play.fill",
                                  tint: .orange) {
                        DeckHaptics.tap()
                        let current = context.localStore.value(MeetingTimerState.self, for: storageKey) ?? MeetingTimerState()
                        context.localStore.set(current.toggled(at: Date()), for: storageKey)
                    }
                    ControlButton(title: L("Reset"), symbol: "arrow.counterclockwise") {
                        DeckHaptics.tap()
                        context.localStore.set(MeetingTimerState(), for: storageKey)
                    }
                }
                .frame(height: space.isCompact ? 34 : 44)
            }
        }
    }
}
