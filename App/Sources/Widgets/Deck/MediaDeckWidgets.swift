import DeskPanelKit
import SwiftUI

/// Media remote, playback position, and shuffle and repeat, for the player picked in Media sources (or the widget's
/// pinned player).
struct MediaDeckWidget: View {
    let context: WidgetContext
    let mode: DeckWidgetKind.MediaMode
    @State private var model: DeckWidgetModel

    init(context: WidgetContext, mode: DeckWidgetKind.MediaMode) {
        self.context = context
        self.mode = mode
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: mode == .modes ? "shuffle" : mode == .seek ? "timeline.selection" : "playpause") { snapshot in
            let options = DeckOptions(context.options)
            let stored = context.localStore.value(String.self, for: DeckLocal.playerKey)
            let player = DeckRules.selectedPlayer(snapshot, options: options, stored: stored)
            VStack(alignment: .leading, spacing: 6) {
                if mode == .remote, options.bool("showSources") == true, options.player == nil, snapshot.media.count > 1 {
                    sources(snapshot.media, current: player)
                }
                Text(player?.title.isEmpty == false ? player!.title : (player == nil ? L("No player selected") : L("Nothing playing")))
                    .font(.callout.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                Text(player?.name ?? (snapshot.mediaError ?? L("Start a media player on the computer.")))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                switch mode {
                case .remote: transport(player)
                case .seek: seek(player)
                case .modes: modes(player)
                }
            }
        }
    }

    private func sources(_ players: [DeckMedia], current: DeckMedia?) -> some View {
        HStack(spacing: 4) {
            ForEach(players) { player in
                Button(String((player.name.isEmpty ? player.id : player.name).prefix(1)).uppercased()) {
                    DeckHaptics.tap()
                    context.localStore.set(player.id, for: DeckLocal.playerKey)
                }
                .buttonStyle(DeckButtonStyle(selected: player.id == current?.id))
                .frame(width: 34, height: 28)
                .accessibilityLabel(player.name)
                .accessibilityAddTraits(player.id == current?.id ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }

    private func transport(_ player: DeckMedia?) -> some View {
        HStack(spacing: 6) {
            transportButton("prev", symbol: "backward.fill", label: L("Previous track"), player: player)
            transportButton("playpause", symbol: player?.playing == true ? "pause.fill" : "play.fill", label: L("Play or pause"), player: player)
            transportButton("next", symbol: "forward.fill", label: L("Next track"), player: player)
        }
    }

    private func transportButton(_ op: String, symbol: String, label: String, player: DeckMedia?) -> some View {
        Button {
            guard let player else { return }
            Task { await model.perform(.media(player: player.id, op: op), key: op) }
        } label: {
            Image(systemName: symbol).font(.title3)
        }
        .buttonStyle(DeckButtonStyle(prominent: op == "playpause"))
        .frame(maxHeight: 48)
        .disabled(player == nil || model.isBusy(op))
        .accessibilityLabel(label)
        .accessibilityIdentifier("deck-media-\(op)")
    }

    @ViewBuilder private func seek(_ player: DeckMedia?) -> some View {
        let duration = Double(max(1, player?.duration ?? 1))
        DeckSlider(value: Double(player?.position ?? 0), range: 0...duration, step: 1000, label: L("Playback position"),
                   disabled: player?.canSeek != true) { value in
            guard let player else { return }
            await model.perform(.media(player: player.id, op: "seek", value: Int64(value)))
        }
        HStack {
            Text(Self.time(player?.position ?? 0))
            Spacer()
            Text(Self.time(player?.duration ?? 0))
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private func modes(_ player: DeckMedia?) -> some View {
        HStack(spacing: 6) {
            Button {
                guard let player else { return }
                Task { await model.perform(.media(player: player.id, op: "shuffle", value: player.shuffle ? 0 : 1), key: "shuffle") }
            } label: {
                Label("Shuffle", systemImage: "shuffle")
            }
            .buttonStyle(DeckButtonStyle(selected: player?.shuffle == true))
            .disabled(player?.canShuffle != true || model.isBusy("shuffle"))
            .accessibilityValue(player?.shuffle == true ? L("On") : L("Off"))
            Button {
                guard let player else { return }
                Task {
                    await model.perform(.media(player: player.id, op: "repeat", value: DeckRules.nextRepeat(player.repeatMode)), key: "repeat")
                }
            } label: {
                Label(L("Repeat: \(Self.repeatName(player?.repeatMode ?? "None"))"),
                      systemImage: player?.repeatMode == "Track" ? "repeat.1" : "repeat")
            }
            .buttonStyle(DeckButtonStyle(selected: (player?.repeatMode ?? "None") != "None"))
            .disabled(player?.canRepeat != true || model.isBusy("repeat"))
        }
        .frame(maxHeight: 52)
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

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "moon.zzz") { snapshot in
            let options = DeckOptions(context.options)
            let minutes = options.int("minutes") ?? 30
            let player = DeckRules.selectedPlayer(snapshot, options: options,
                                                  stored: context.localStore.value(String.self, for: DeckLocal.playerKey))
            let left = DeckRules.sleepMinutesLeft(snapshot, player: player?.id, now: Int64(Date().timeIntervalSince1970 * 1000))
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Button(L("Sleep in \(minutes) min")) {
                        Task { await model.perform(.sleep(player: player?.id ?? "", minutes: minutes), key: "sleep") }
                    }
                    .buttonStyle(DeckButtonStyle(selected: left != nil))
                    Button("Cancel timer") {
                        Task { await model.perform(.sleep(player: player?.id ?? "", minutes: 0), key: "sleep") }
                    }
                    .buttonStyle(DeckButtonStyle())
                    .disabled(left == nil)
                }
                .disabled(model.isBusy("sleep"))
                Text(left.map { L("Pausing \(player?.name ?? L("the player")) in \($0) min") } ?? L("No sleep timer"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}
