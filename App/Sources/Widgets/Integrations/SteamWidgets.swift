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
        IntegrationCard(title: "Steam", symbol: "gamecontroller", feed: feed) { answer in
            if answer.enabled, answer.snapshot.connected || !answer.snapshot.friends.isEmpty {
                Text(L("\(answer.snapshot.onlineCount) online · \(answer.snapshot.totalFriends) friends"))
                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
        } content: { answer in
            IntegrationTicking(seconds: 30) { now in
                VStack(alignment: .leading, spacing: 4) {
                    if let stale = SteamRules.stale(answer), !answer.snapshot.friends.isEmpty {
                        Text(stale).font(.caption2).foregroundStyle(.orange).lineLimit(2)
                    }
                    switch SteamRules.friends(answer, offline: DeckOptions(context.options).bool("offline") == true) {
                    case .loading:
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    case let .message(text):
                        DeckMessage(text: text, symbol: "gamecontroller")
                    case let .friends(friends):
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(friends) { friend in
                                    SteamPerson(connection: context.connection, id: friend.id, name: friend.name,
                                                hasAvatar: friend.hasAvatar, line: friend.line(now: now),
                                                state: friend.state, highlight: friend.game != nil)
                                }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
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
        IntegrationCard(title: L("Friend activity"), symbol: "person.2", feed: feed) { answer in
            if answer.enabled, !answer.snapshot.activity.isEmpty {
                Text(verbatim: "\(answer.snapshot.activity.count)").font(.caption2).foregroundStyle(.secondary)
            }
        } content: { answer in
            IntegrationTicking(seconds: 30) { now in
                let s = answer.snapshot
                if !answer.enabled {
                    DeckMessage(text: SteamRules.turnOn, symbol: "person.2")
                } else if !s.connected, s.activity.isEmpty {
                    DeckMessage(text: s.error ?? L("Connecting…"), symbol: "person.2")
                } else if s.activity.isEmpty {
                    DeckMessage(text: L("No recent friend activity."), symbol: "person.2")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(s.activity.enumerated()), id: \.offset) { _, event in
                                SteamPerson(connection: context.connection, id: event.id, name: event.name,
                                            hasAvatar: event.hasAvatar, line: event.label, state: nil,
                                            highlight: event.kind == "playing",
                                            trailing: PushFormat.ago(ms: event.at, now: now))
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
    }
}

private struct SteamPerson: View {
    let connection: HostConnection
    let id: String
    let name: String
    let hasAvatar: Bool
    let line: String
    let state: Int?
    var highlight = false
    var trailing: String?

    var body: some View {
        HStack(spacing: 8) {
            InitialsAvatar(name: name,
                           image: hasAvatar ? AgentImageCache.of(connection).image(SteamAnswer.avatarPath(id)) : nil,
                           size: 30, ring: state.map { $0 > 0 ? (highlight ? Color.green : Color.blue) : Color.gray })
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.callout.weight(.medium)).lineLimit(1)
                Text(line).font(.caption).foregroundStyle(highlight ? Color.green : Color.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let trailing { Text(trailing).font(.caption2).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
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
        IntegrationCard(title: DeckOptions(context.options).title ?? L("Game library"), symbol: "square.grid.2x2",
                        feed: feed, model: model, fallback: ownFallback) { answer in
            let count = options.count(answer, shortcuts: shortcuts)
            if count > 0 { Text(verbatim: "\(count)").font(.caption2).foregroundStyle(.secondary) }
        } content: { answer in
            let tiles = options.tiles(answer, shortcuts: shortcuts)
            if let message = options.message(answer, tiles: tiles, shortcuts: shortcuts) {
                DeckMessage(text: message, symbol: "square.grid.2x2")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 8)], spacing: 8) {
                        ForEach(tiles) { tile in tileView(tile) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .onAppear { model.feeds = [feed] }
    }

    private func tileView(_ tile: SteamLibraryOptions.Tile) -> some View {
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
            VStack(alignment: .leading, spacing: 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(InitialsAvatar.tint(tile.name).gradient)
                    Text(tile.initials).font(.title3.weight(.bold)).foregroundStyle(.white)
                    // only while the computer answers: a failed picture read is not asked again (AgentImageCache)
                    if tile.cover, feed.value != nil, feed.lastError == nil {
                        IntegrationPicture(connection: context.connection, path: tile.coverPath) { EmptyView() }
                    }
                    if armed.armed == tile.id {
                        RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.55))
                        Text("Tap again to play").font(.caption2.weight(.bold)).foregroundStyle(.white)
                            .multilineTextAlignment(.center).padding(4)
                    }
                    if model.isBusy(tile.id) { ProgressView().tint(.white) }
                }
                .aspectRatio(2 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(tile.running ? Color.green : tile.favorite ? Color.yellow.opacity(0.7) : .clear, lineWidth: 2)
                }
                Text(tile.name).font(.caption2.weight(.semibold)).lineLimit(1)
                if let status = tile.status {
                    Text(status).font(.caption2).foregroundStyle(tile.running ? Color.green : Color.secondary).lineLimit(1)
                }
                if let progress = tile.progress, tile.state != "ready" { ProgressView(value: progress) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(options.allowLaunch ? L("Starts it on the computer") : "")
        .accessibilityIdentifier("game-\(tile.id)")
    }
}
