import DeskPanelKit
import SwiftUI

/// Media remote, playback position, and shuffle and repeat, for the player picked in Media sources (or the widget's
/// pinned player).
struct MediaDeckWidget: View {
    let context: WidgetContext
    let mode: DeckWidgetKind.MediaMode
    @State private var model: DeckWidgetModel
    @Environment(\.widgetSpace) private var space
    @Environment(\.panelLook) private var look

    init(context: WidgetContext, mode: DeckWidgetKind.MediaMode) {
        self.context = context
        self.mode = mode
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: mode == .modes ? "shuffle" : mode == .seek ? "timeline.selection" : "playpause.fill",
                 tint: .pink, namesItself: true) { snapshot in
            let options = DeckOptions(context.options)
            let stored = context.localStore.value(String.self, for: DeckLocal.playerKey)
            let player = DeckRules.selectedPlayer(snapshot, options: options, stored: stored)
            let title = player?.title ?? ""
            let choosesSource = mode == .remote && options.bool("showSources") == true && options.player == nil && snapshot.media.count > 1
            let content = { (isTight: Bool) in
                VStack(alignment: .leading, spacing: space.isCompact || isTight ? 4 : space.size.height < 200 ? 5 : 8) {
                    if choosesSource, !space.isCompact { sources(snapshot.media, current: player) }
                    let heading = isTight ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
                    heading {
                        Text(!title.isEmpty ? title : player == nil ? L("No player selected") : L("Nothing playing"))
                            .font(space.isCompact ? .footnote.weight(.semibold) : space.size.height < 200 ? .subheadline.weight(.semibold) : .headline)
                            .lineLimit(space.isCompact || isTight ? 1 : 2)
                        if choosesSource, space.isCompact {
                            if isTight { Spacer(minLength: 0) }
                            sourceMenu(snapshot.media, current: player)
                        } else if player == nil || !choosesSource && !isTight {
                            Text(player?.name ?? (snapshot.mediaError ?? L("Start a media player on the computer.")))
                                .font(space.isCompact ? .caption : .footnote).foregroundStyle(.secondary)
                                .lineLimit(player == nil ? 2 : 1)
                        }
                    }
                    Spacer(minLength: 0)
                    switch mode {
                    case .remote: transport(player)
                    case .seek: seek(player, isTight: isTight)
                    case .modes: modes(player)
                    }
                }
            }
            // Tight: the source beside the title, no player name, the times beside the slider.
            ViewThatFits(in: .vertical) {
                content(false)
                content(true)
            }
        }
    }

    /// The sources of a card too small for their names.
    private func sourceMenu(_ players: [DeckMedia], current: DeckMedia?) -> some View {
        Menu {
            Picker("Media sources", selection: Binding(get: { current?.id ?? "" }, set: { id in
                DeckHaptics.tap()
                context.localStore.set(id, for: DeckLocal.playerKey)
            })) {
                ForEach(players) { Text($0.name.isEmpty ? $0.id : $0.name).tag($0.id) }
            }
        } label: {
            HStack(spacing: 3) {
                Text(current?.name ?? L("Media sources")).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(.plain)
    }

    private func sources(_ players: [DeckMedia], current: DeckMedia?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(players) { player in
                    let isCurrent = player.id == current?.id
                    Button {
                        DeckHaptics.tap()
                        context.localStore.set(player.id, for: DeckLocal.playerKey)
                    } label: {
                        Text(player.name.isEmpty ? player.id : player.name)
                            .font(.caption.weight(isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? AnyShapeStyle(look.onAccent) : AnyShapeStyle(.primary))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(isCurrent ? look.accentColor : Color(.tertiarySystemFill), in: Capsule())
                            .contentShape(Rectangle().inset(by: -8))
                    }
                    .buttonStyle(PressedStyle())
                    .accessibilityLabel(player.name)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .scrollClipDisabled()
        .fixedSize(horizontal: false, vertical: true)
    }

    private func transport(_ player: DeckMedia?) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            transportButton("prev", symbol: "backward.fill", label: L("Previous track"), player: player)
            Spacer(minLength: 0)
            transportButton("playpause", symbol: player?.playing == true ? "pause.fill" : "play.fill", label: L("Play or pause"), player: player)
            Spacer(minLength: 0)
            transportButton("next", symbol: "forward.fill", label: L("Next track"), player: player)
            Spacer(minLength: 0)
        }
    }

    private func transportButton(_ op: String, symbol: String, label: String, player: DeckMedia?) -> some View {
        let main = op == "playpause"
        return SymbolButton(symbol: symbol, label: label, isBusy: model.isBusy(op), size: space.isCompact ? .small : main && space.size.height >= 200 ? .large : .regular,
                            hasFill: main) {
            guard let player else { return }
            Task { await model.perform(.media(player: player.id, op: op), key: op) }
        }
        .disabled(player == nil)
        .accessibilityIdentifier("deck-media-\(op)")
    }

    @ViewBuilder private func seek(_ player: DeckMedia?, isTight: Bool) -> some View {
        let position = Text(Self.time(player?.position ?? 0)), duration = Text(Self.time(player?.duration ?? 0))
        Group {
            if isTight, space.size.width >= 170 {
                HStack(spacing: 8) {
                    position
                    seekSlider(player)
                    duration
                }
            } else {
                VStack(spacing: 2) {
                    seekSlider(player)
                    HStack {
                        position
                        Spacer()
                        duration
                    }
                }
            }
        }
        .font(.caption)
        .monospacedDigit()
        .lineLimit(1)
        .foregroundStyle(.secondary)
    }

    private func seekSlider(_ player: DeckMedia?) -> some View {
        ValueSlider(value: Double(player?.position ?? 0), range: 0...Double(max(1, player?.duration ?? 1)), step: 1000, label: L("Playback position"),
                    disabled: player?.canSeek != true) { value in
            guard let player else { return }
            await model.perform(.media(player: player.id, op: "seek", value: Int64(value)))
        }
    }

    private func modes(_ player: DeckMedia?) -> some View {
        let repeatMode = player?.repeatMode ?? "None"
        return ControlGrid([
            ControlItem(id: "deck-media-shuffle", title: L("Shuffle"), detail: player?.shuffle == true ? L("On") : L("Off"), symbol: "shuffle",
                        state: player?.shuffle == true ? .on : .off, isBusy: model.isBusy("shuffle"),
                        isEnabled: player?.canShuffle == true) {
                guard let player else { return }
                Task { await model.perform(.media(player: player.id, op: "shuffle", value: player.shuffle ? 0 : 1), key: "shuffle") }
            },
            ControlItem(id: "deck-media-repeat", title: L("Repeat: \(Self.repeatName(repeatMode))"), symbol: repeatMode == "Track" ? "repeat.1" : "repeat",
                        state: repeatMode != "None" ? .on : .off, isBusy: model.isBusy("repeat"), isEnabled: player?.canRepeat == true) {
                guard let player else { return }
                Task { await model.perform(.media(player: player.id, op: "repeat", value: DeckRules.nextRepeat(player.repeatMode)), key: "repeat") }
            },
        ])
        .frame(maxHeight: space.isCompact ? 44 : 96)
    }

    static func time(_ ms: Int64) -> String {
        let total = Int(max(0, ms) / 1000)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// The agent's repeat mode ("None", "Track", "List") in the app's language.
    static func repeatName(_ mode: String) -> String {
        switch mode {
        case "None": return L("None")
        case "Track": return L("Track")
        case "List": return L("List")
        default: return mode
        }
    }
}

/// Music sleep timer: pauses the selected player after `options.minutes` (default 30), fading it out first.
struct SleepTimerDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel
    @Environment(\.widgetSpace) private var space

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "moon.zzz.fill", tint: .indigo, namesItself: true) { snapshot in
            let options = DeckOptions(context.options)
            let minutes = options.int("minutes") ?? 30
            let player = DeckRules.selectedPlayer(snapshot, options: options,
                                                  stored: context.localStore.value(String.self, for: DeckLocal.playerKey))
            let left = DeckRules.sleepMinutesLeft(snapshot, player: player?.id, now: Int64(Date().timeIntervalSince1970 * 1000))
            VStack(alignment: .leading, spacing: 6) {
                ControlGrid([
                    ControlItem(id: "deck-sleep-start", title: L("Sleep in \(minutes) min"), symbol: "moon.zzz.fill", tint: left == nil ? .indigo : nil,
                                state: left != nil ? .on : .action, isBusy: model.isBusy("sleep")) {
                        Task { await model.perform(.sleep(player: player?.id ?? "", minutes: minutes), key: "sleep") }
                    },
                    ControlItem(id: "deck-sleep-cancel", title: L("Cancel timer"), symbol: "xmark", isEnabled: left != nil && !model.isBusy("sleep")) {
                        Task { await model.perform(.sleep(player: player?.id ?? "", minutes: 0), key: "sleep") }
                    },
                ])
                if left != nil || !space.isCompact {
                    ControlNote(text: left.map { L("Pausing \(player?.name ?? L("the player")) in \($0) min") } ?? L("No sleep timer"))
                }
            }
        }
    }
}
