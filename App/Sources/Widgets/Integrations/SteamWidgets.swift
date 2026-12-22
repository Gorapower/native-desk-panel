import DeskPanelKit
import SwiftUI

/// Steam friends (`steam`): who is online and what they play, read by the computer (which holds the Steam key).
struct SteamFriendsWidget: View {
    let context: WidgetContext
    @State private var feed: ServiceFeed<SteamAnswer>

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: ServiceFeed<SteamAnswer>.for(context.connection, path: SteamAnswer.path, interval: { _ in 15 }))
    }

    var body: some View {
        ServiceCard(title: "Steam", symbol: "gamecontroller.fill", tint: .indigo, note: { answer in
            answer.enabled && (answer.snapshot.connected || !answer.snapshot.friends.isEmpty)
                ? L("\(answer.snapshot.onlineCount) online · \(answer.snapshot.totalFriends) friends") : ""
        }, feed: feed) { answer in
            IntegrationTicking(seconds: 30) { now in
                VStack(alignment: .leading, spacing: 6) {
                    if let stale = SteamRules.stale(answer), !answer.snapshot.friends.isEmpty { ControlNote(text: stale, isWarning: true) }
                    switch SteamRules.friends(answer, offline: DeckOptions(context.options).bool("offline") == true) {
                    case .loading:
                        WidgetMessage(text: L("Loading…"), isLoading: true)
                    case let .message(text):
                        WidgetMessage(text: text, symbol: "gamecontroller")
                    case let .friends(friends):
                        WidgetRows(data: friends, spacing: 6, varies: true) { friend in
                            SteamPerson(connection: context.connection, id: friend.id, name: friend.name, hasAvatar: friend.hasAvatar,
                                        line: friend.line(now: now), state: friend.state, isPlaying: friend.game != nil)
                        }
                    }
                }
            }
        }
    }
}

/// Steam friend activity (`steam-activity`): who came online, went offline or started a game, newest first.
struct SteamActivityWidget: View {
    let context: WidgetContext
    @State private var feed: ServiceFeed<SteamAnswer>

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: ServiceFeed<SteamAnswer>.for(context.connection, path: SteamAnswer.path, interval: { _ in 15 }))
    }

    var body: some View {
        ServiceCard(title: L("Friend activity"), symbol: "person.2.fill", tint: .indigo,
                    note: { $0.enabled && !$0.snapshot.activity.isEmpty ? "\($0.snapshot.activity.count)" : "" }, feed: feed) { answer in
            IntegrationTicking(seconds: 30) { now in
                let s = answer.snapshot
                if !answer.enabled {
                    WidgetMessage(text: SteamRules.turnOn, symbol: "person.2")
                } else if !s.connected, s.activity.isEmpty {
                    WidgetMessage(text: s.error ?? L("Connecting…"), symbol: "person.2")
                } else if s.activity.isEmpty {
                    WidgetMessage(text: L("No recent friend activity."), symbol: "person.2")
                } else {
                    WidgetRows(data: IndexedRow.rows(s.activity), spacing: 6, varies: true) { row in
                        let event = row.value
                        SteamPerson(connection: context.connection, id: event.id, name: event.name, hasAvatar: event.hasAvatar,
                                    line: event.label, state: nil, isPlaying: event.kind == "playing", note: PushFormat.ago(ms: event.at, now: now) ?? "")
                    }
                }
            }
        }
    }
}

/// A friend: the ring and the line say whether they are online or playing.
private struct SteamPerson: View {
    let connection: HostConnection
    let id: String
    let name: String
    let hasAvatar: Bool
    let line: String
    let state: Int?
    var isPlaying = false
    var note = ""

    var body: some View {
        WidgetRow(title: name, detail: Text(line).foregroundStyle(isPlaying ? Color.green : Color.secondary), note: note) {
            InitialsAvatar(name: name, image: hasAvatar ? AgentImageCache.of(connection).image(SteamAnswer.avatarPath(id)) : nil,
                           size: 30, ring: state.map { $0 > 0 ? (isPlaying ? Color.green : Color.blue) : Color.gray })
        }
    }
}

/// Game library (`steam-library`): installed Steam games (and games found outside Steam) with covers, and your own
/// games (the shortcuts ticked in its "Other games", run like their keys); tap to start one on the computer when the
/// widget allows it, after a second tap unless `confirm` is off. Sent once. Your own games are shown also while the
/// library is unread or unreachable.
struct SteamLibraryWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<SteamLibraryAnswer>
    @State private var armed = IntegrationArmedTaps()
    @Environment(\.widgetSpace) private var space
    @ScaledMetric(relativeTo: .caption) private var unit: CGFloat = 1

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: ServiceFeed<SteamLibraryAnswer>.for(context.connection, path: SteamLibraryAnswer.path,
                                                                        interval: { answer in
            answer == nil || answer?.games.contains { $0.state == "updating" } == true ? 5 : 30
        }))
    }

    private var options: SteamLibraryOptions { SteamLibraryOptions(context.options) }
    /// The computer's shortcut keys: the layout is rebuilt when they change, like upstream.
    private var shortcuts: [PanelShortcut] { ShortcutKeys.all(in: context.session.config?.config) }

    var body: some View {
        let shortcuts = shortcuts
        let ownFallback: SteamLibraryAnswer? = options.ownGames(shortcuts).isEmpty ? nil : .unread
        ServiceCard(title: DeckOptions(context.options).title ?? L("Game library"), symbol: "books.vertical.fill", tint: .indigo, note: { answer in
            let count = options.count(answer, shortcuts: shortcuts)
            return count > 0 ? "\(count)" : ""
        }, feed: feed, model: model, fallback: ownFallback) { answer in
            let tiles = options.tiles(answer, shortcuts: shortcuts)
            if let message = options.message(answer, tiles: tiles, shortcuts: shortcuts) {
                WidgetMessage(text: message, symbol: "books.vertical")
            } else if space.isCompact {
                WidgetRows(data: tiles, scrolls: true) { tile in button(tile) { row(tile) } }
            } else {
                shelf(tiles)
            }
        }
        .onAppear { model.feeds = [feed] }
    }

    /// Covers in whole lines, as large as leaves the names under them in sight.
    private func shelf(_ tiles: [SteamLibraryOptions.Tile]) -> some View {
        GeometryReader { geo in
            let gap: CGFloat = 12
            let text: CGFloat = 36 * unit
            let width = min(84 * unit, max(40, (geo.size.height - text) / 1.5))
            let columns = max(1, Int((geo.size.width + gap) / (width + gap)))
            let cover = min(((geo.size.width + gap) / CGFloat(columns) - gap) * 1.5, max(40, geo.size.height - text))
            let lines = stride(from: 0, to: tiles.count, by: columns).map { Line(id: $0, tiles: Array(tiles[$0..<min($0 + columns, tiles.count)])) }
            WidgetRows(data: lines, spacing: gap, scrolls: true) { line in
                HStack(alignment: .top, spacing: gap) {
                    ForEach(line.tiles) { tile in
                        button(tile) {
                            VStack(alignment: .leading, spacing: 2) {
                                picture(tile, radius: 10).frame(maxWidth: .infinity).frame(height: cover)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                Text(tile.name).font(.caption.weight(.semibold)).padding(.top, 2)
                                statusLine(tile)
                            }
                            .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    ForEach(line.tiles.count..<columns, id: \.self) { _ in Color.clear.frame(height: 1) }
                }
                .frame(height: cover + text, alignment: .top)
            }
        }
    }

    private struct Line: Identifiable {
        let id: Int
        let tiles: [SteamLibraryOptions.Tile]
    }

    private func row(_ tile: SteamLibraryOptions.Tile) -> some View {
        HStack(spacing: 10) {
            picture(tile, radius: 6, asksHere: false).frame(width: 27 * unit, height: 40 * unit)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(tile.name).font(.subheadline.weight(.medium))
                if armed.armed == tile.id {
                    Text("Tap again to play").font(.caption.weight(.semibold)).foregroundStyle(.orange)
                } else {
                    statusLine(tile)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private func statusLine(_ tile: SteamLibraryOptions.Tile) -> some View {
        Text(tile.status ?? " ").font(.caption).minimumScaleFactor(0.8).foregroundStyle(tile.running ? Color.green : Color.secondary)
    }

    private func picture(_ tile: SteamLibraryOptions.Tile, radius: CGFloat, asksHere: Bool = true) -> some View {
        ZStack {
            InitialsAvatar.tint(tile.name)
            Text(tile.initials).font(asksHere ? .title2.weight(.bold) : .caption.weight(.bold)).foregroundStyle(.white)
            // only once the computer answered: a failed picture read is not asked again (AgentImageCache)
            if tile.cover, feed.value != nil {
                Color.clear.overlay { IntegrationPicture(connection: context.connection, path: tile.coverPath) { EmptyView() } }.clipped()
            }
            if asksHere, armed.armed == tile.id {
                Color.black.opacity(0.6)
                Text("Tap again to play").font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    .lineLimit(4).multilineTextAlignment(.center).minimumScaleFactor(0.8).padding(4)
            }
            if model.isBusy(tile.id) {
                Color.black.opacity(0.4)
                ProgressView().tint(.white)
            }
        }
        .overlay(alignment: .bottom) {
            if let progress = tile.progress, tile.state != "ready" {
                MeterBar(fraction: progress, tint: .white).padding(asksHere ? 8 : 3).background(.black.opacity(0.35))
            }
        }
        .overlay(alignment: .topTrailing) {
            if tile.favorite {
                Image(systemName: "star.fill").font(.caption).imageScale(asksHere ? .medium : .small).foregroundStyle(.yellow)
                    .shadow(radius: 2).padding(asksHere ? 7 : 2)
            }
        }
        .overlay {
            if tile.running { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.green, lineWidth: 2) }
        }
    }

    private func button(_ tile: SteamLibraryOptions.Tile, @ViewBuilder label: () -> some View) -> some View {
        Button {
            if let refusal = options.refusal(tile) {
                model.show(refusal, error: !tile.running)
                return
            }
            guard armed.tap(tile.id, askFirst: options.confirm) else { return }
            Task {
                await model.perform(tile.id, done: L("Starting \(tile.name)"), describe: { error in
                    tile.shortcut == nil ? SteamLibraryOptions.describe(error, game: tile.name) : L("Could not start \(tile.name).")
                }) { client in
                    try await client.action(tile.launchPath(widget: context.key))
                }
            }
        } label: {
            label()
        }
        .buttonStyle(PressedStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(options.allowLaunch ? L("Starts it on the computer") : "")
        .accessibilityIdentifier("game-\(tile.id)")
    }
}
