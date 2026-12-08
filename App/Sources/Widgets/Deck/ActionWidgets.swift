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
        DeckCard(context: context, model: model, symbol: Self.symbol(type)) { snapshot in
            let items = DeckRules.actionItems(type: type, kinds: kinds, snapshot: snapshot, options: DeckOptions(context.options))
            if items.isEmpty {
                DeckMessage(text: L("Assign controls in the computer's Control Deck settings."), symbol: Self.symbol(type))
            } else {
                DeckButtonGrid(items: items, minWidth: 104, height: 56) { item in
                    HStack(spacing: 4) {
                        Button {
                            Task {
                                await model.perform(DeckRules.actionCommand(type: type, item: item), key: item.id,
                                                    done: item.kind == "workflow" ? L("\(item.name): accepted by GitHub") : nil)
                            }
                        } label: {
                            VStack(spacing: 2) {
                                Text(item.name).font(.callout.weight(.medium)).lineLimit(2)
                                Text(item.state ?? L("Ready")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .buttonStyle(DeckButtonStyle(selected: ["Running", "Playing", "Active"].contains(item.state ?? "")))
                        .disabled(!item.available || model.isBusy(item.id))
                        .accessibilityIdentifier("deck-action-\(item.id)")
                        if let stop = DeckRules.stopCommand(type: type, item: item) {
                            Button {
                                Task { await model.perform(stop, key: item.id + "/stop") }
                            } label: {
                                Image(systemName: "stop.fill")
                            }
                            .buttonStyle(DeckButtonStyle(tint: .red))
                            .frame(width: 40)
                            .disabled(model.isBusy(item.id + "/stop"))
                            .accessibilityLabel(L("Stop \(item.name)"))
                        }
                    }
                }
            }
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
        case "discord-controls": return "bubble.left.and.bubble.right"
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

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "radio") { snapshot in
            let items = DeckRules.actionItems(type: "radio", kinds: ["radio"], snapshot: snapshot, options: DeckOptions(context.options))
            if items.isEmpty {
                DeckMessage(text: L("Assign radio streams in the computer's Control Deck settings."), symbol: "radio")
            } else {
                if context.options["view"]?.stringValue == "carousel" {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 8) {
                            ForEach(items) { item in card(item).frame(width: 84) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                            ForEach(items) { item in card(item) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
    }

    private func card(_ item: DeckItem) -> some View {
        let playing = item.state == "Playing"
        let key = "\(item.id)#\(item.rev ?? item.name)"
        return Button {
            Task { await model.perform(.action(id: item.id, op: "toggle"), key: item.id) }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(.tertiarySystemFill))
                    if let logo = logos[key] {
                        Image(uiImage: logo).resizable().scaledToFit().padding(6)
                    } else {
                        Text(DeckRules.radioInitials(item.name)).font(.title3.bold()).foregroundStyle(.secondary)
                    }
                    if playing {
                        Image(systemName: "waveform").font(.caption.bold()).foregroundStyle(.white)
                            .padding(4).background(Color.accentColor, in: Circle())
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(4)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if playing { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2) }
                }
                Text(item.name).font(.caption).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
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

    private var storageKey: String { MeetingTimerState.storageKey(widget: context.key, options: context.options) }

    var body: some View {
        let state = context.localStore.value(MeetingTimerState.self, for: storageKey) ?? MeetingTimerState()
        let limit = MeetingTimerState.limit(options: context.options)
        VStack(alignment: .leading, spacing: 6) {
            DeckTitle(title: DeckOptions(context.options).title ?? L("Meeting timer"), symbol: "timer")
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let elapsed = state.elapsed(at: timeline.date)
                Text(MeetingTimerState.format(elapsed))
                    .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(elapsed >= limit ? Color.red : Color.primary)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("deck-meeting-timer")
            }
            HStack(spacing: 6) {
                Button(state.isRunning ? L("Pause") : L("Start")) {
                    DeckHaptics.tap()
                    let current = context.localStore.value(MeetingTimerState.self, for: storageKey) ?? MeetingTimerState()
                    context.localStore.set(current.toggled(at: Date()), for: storageKey)
                }
                .buttonStyle(DeckButtonStyle(prominent: !state.isRunning))
                Button("Reset") {
                    DeckHaptics.tap()
                    context.localStore.set(MeetingTimerState(), for: storageKey)
                }
                .buttonStyle(DeckButtonStyle())
            }
            .frame(maxHeight: 44)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
