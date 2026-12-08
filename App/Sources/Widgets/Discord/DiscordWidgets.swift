import DeskPanelKit
import SwiftUI

/// The Discord widget (`discord`): your voice channel with mute, deafen, input mode and leave, who is in it,
/// voice channels to join with favourites, notifications, and the soundboard, chat and screen share. The `list`
/// layout opens those in a sheet; `focus` ("Side by side") shows them beside the call when there is room.
struct DiscordWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<DiscordStatus>
    @State private var open: Set<String> = []
    @State private var override: DiscordFavoritesOverride?
    @State private var panel: DiscordPanel?
    @State private var tab: DiscordPanel = .channels
    @State private var watchTask: Task<Void, Never>?
    @State private var onScreen = false

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: DiscordFeeds.status(context.connection))
    }

    private var options: DeckOptions { DeckOptions(context.options) }
    private var focusLayout: Bool { options.string("layout") == "focus" }
    private var showChannels: Bool { options.bool("channels") ?? true }
    private var showNotifications: Bool { options.bool("notifications") ?? true }
    private var images: AgentImageCache { AgentImageCache.of(context.connection) }

    var body: some View {
        ServiceCard(title: ServiceTitle.of(context), symbol: "headphones", feed: feed, model: model) { status in
            if let reason = DiscordRules.unavailable(status) {
                DeckMessage(text: reason, symbol: "headphones")
            } else {
                GeometryReader { proxy in
                    if focusLayout, proxy.size.width > 420 {
                        HStack(alignment: .top, spacing: 10) {
                            call(status, panels: false)
                                .frame(width: min(300, proxy.size.width * 0.42))
                            Divider()
                            tabs(status)
                        }
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                call(status)
                                if showChannels {
                                    DiscordChannelList(context: context, status: status, model: model, open: $open,
                                                       override: $override, columns: proxy.size.width > 420 ? 2 : 1)
                                }
                                if showNotifications { DiscordNotificationList(notifications: status.snapshot.notifications) }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                }
            }
        }
        .onAppear { model.feeds = [feed] }
        .onScreenChange { visible in
            onScreen = visible
            renewWatch()
        }
        .onChange(of: open) { _, _ in renewWatch() }
        .onDisappear { watchTask?.cancel() }
        .sheet(item: $panel) { panel in
            NavigationStack {
                Group {
                    if let status = feed.value { sheetContent(panel, status: status) } else { ProgressView() }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .navigationTitle(panel.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { self.panel = nil } } }
                .safeAreaInset(edge: .bottom) { ServiceStatusLine(model: model).padding(.horizontal) }
            }
            .presentationDetents([.medium, .large])
        }
    }

    /// Tells the agent which servers are open on this phone (for their channel counts), renewed every ten seconds
    /// while on screen. A read-only, bounded request the agent forgets after 30 s.
    private func renewWatch() {
        watchTask?.cancel()
        let ids = DiscordRules.watchList(Array(open).sorted())
        guard onScreen, !ids.isEmpty, showChannels else { return }
        let client = model.client
        watchTask = Task {
            while !Task.isCancelled {
                _ = try? await client.action(DiscordCommand.watch(guilds: ids).path)
                try? await Task.sleep(nanoseconds: UInt64(DiscordRules.watchRenewal * 1_000_000_000))
            }
        }
    }

    /// `panels`: the chat, soundboard and screen share buttons (the side-by-side layout has tabs instead).
    @ViewBuilder private func call(_ status: DiscordStatus, panels: Bool = true) -> some View {
        let s = status.snapshot
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: s.inCall ? "speaker.wave.2.fill" : "speaker.slash").foregroundStyle(s.inCall ? .green : .secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(DiscordRules.channelTitle(s) ?? "Not in a voice channel").font(.callout.weight(.semibold)).lineLimit(1)
                    if let kind = s.channelKind, s.inCall { Text(kind.capitalized).font(.caption2).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 6) {
                DiscordVoiceButtons(status: status, model: model)
                if panels { extraButtons(status) }
            }
            .frame(maxHeight: 44)
            if DiscordRules.pushToTalkWithoutKey(s) {
                Label("Push to talk is on but Discord has no key for it.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2).foregroundStyle(.orange)
            }
            if !status.control {
                Text("Control is off: turn on Control for a Discord widget on the computer.")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            if !s.members.isEmpty { DiscordMembers(members: s.members, images: images) }
        }
    }

    @ViewBuilder private func extraButtons(_ status: DiscordStatus) -> some View {
        if status.chat {
            panelButton(.chat, symbol: status.chatUnread ? "bubble.left.and.exclamationmark.bubble.right.fill" : "bubble.left.and.bubble.right",
                        label: status.chatUnread ? "Chat, unread messages" : "Chat")
        }
        if status.snapshot.inCall {
            panelButton(.sounds, symbol: "speaker.wave.3", label: "Soundboard")
        }
        if status.share {
            panelButton(.share, symbol: "rectangle.on.rectangle", label: "Screen share")
        }
    }

    private func panelButton(_ panel: DiscordPanel, symbol: String, label: String) -> some View {
        Button {
            if focusLayout { tab = panel }
            self.panel = focusLayout && isWide ? nil : panel
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(ServiceButtonStyle(selected: focusLayout && tab == panel))
        .frame(minWidth: 30, maxWidth: 56, minHeight: 34, maxHeight: 44)
        .accessibilityLabel(label)
        .accessibilityIdentifier("discord-panel-\(panel.rawValue)")
    }

    @State private var isWide = false

    @ViewBuilder private func tabs(_ status: DiscordStatus) -> some View {
        let available = [DiscordPanel.channels] + (status.snapshot.inCall ? [.sounds] : []) + (status.chat ? [.chat] : [])
            + (status.share ? [.share] : [])
        let shown = available.contains(tab) ? tab : .channels
        VStack(alignment: .leading, spacing: 6) {
            Picker("Show", selection: $tab) {
                ForEach(available) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            sheetContent(shown, status: status)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .onAppear { isWide = true }
        .onDisappear { isWide = false }
    }

    @ViewBuilder private func sheetContent(_ panel: DiscordPanel, status: DiscordStatus) -> some View {
        switch panel {
        case .channels:
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    DiscordChannelList(context: context, status: status, model: model, open: $open, override: $override, columns: 2)
                    if showNotifications { DiscordNotificationList(notifications: status.snapshot.notifications, limit: 4) }
                }
            }
        case .sounds:
            DiscordSoundboard(connection: context.connection, model: model, snapshot: status.snapshot)
        case .chat:
            DiscordChatView(connection: context.connection, model: model, status: status)
        case .share:
            DiscordShareView(connection: context.connection, model: model, canStart: status.share)
        }
    }
}

/// The current-channel bar (`discord-bar`): while you are in a call, the channel, who is in it, Live, and mute,
/// deafen and leave. With Auto-hide it is empty outside a call.
struct DiscordBarWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<DiscordStatus>
    @State private var share: ServiceFeed<DiscordShare>
    @State private var chatOpen = false
    /// Auto-hide: hidden outside a call (from three seconds after leaving).
    @State private var hidden = true

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: DiscordFeeds.status(context.connection))
        _share = State(initialValue: DiscordFeeds.share(context.connection, apps: false))
    }

    private var autoHide: Bool { DeckOptions(context.options).bool("autoHide") ?? true }

    var body: some View {
        let status = feed.value
        let inCall = status?.snapshot.inCall == true
        ZStack {
            if !autoHide || inCall || !hidden {
                card(status)
                    .background(Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: WidgetMetrics.cornerRadius, style: .continuous))
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .watching([feed])
        .onAppear { model.feeds = [feed, share] }
        .task(id: inCall) {
            // hide three seconds after leaving
            if inCall { hidden = false; return }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { withAnimation { hidden = true } }
        }
        .sheet(isPresented: $chatOpen) {
            NavigationStack {
                Group {
                    if let status { DiscordChatView(connection: context.connection, model: model, status: status) }
                }
                .padding()
                .navigationTitle("Chat")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { chatOpen = false } } }
            }
            .presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder private func card(_ status: DiscordStatus?) -> some View {
        Group {
            if let status, DiscordRules.unavailable(status) == nil {
                // one row when it fits, else the controls under the channel
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        info(status, members: true)
                        Spacer(minLength: 0)
                        controls(status)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        info(status, members: false)
                        HStack(spacing: 6) {
                            Spacer(minLength: 0)
                            controls(status)
                        }
                    }
                }
            } else if let status {
                DeckMessage(text: DiscordRules.unavailable(status) ?? "", symbol: "headphones")
            } else if let error = feed.lastError {
                DeckMessage(text: error.message, symbol: "wifi.exclamationmark")
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .watching(feed.value?.shareState == true && feed.value?.snapshot.inCall == true ? [share] : [])
    }

    private func live(_ status: DiscordStatus) -> Bool {
        status.snapshot.inCall && status.shareState && share.value?.active == true
    }

    @ViewBuilder private func info(_ status: DiscordStatus, members: Bool) -> some View {
        let s = status.snapshot
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: s.inCall ? "speaker.wave.2.fill" : "speaker.slash").foregroundStyle(s.inCall ? .green : .secondary)
                    Text(DiscordRules.channelTitle(s) ?? "Not in a voice channel").font(.callout.weight(.semibold)).lineLimit(1)
                    if live(status) {
                        Text("LIVE").font(.caption2.weight(.bold)).padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.red, in: Capsule()).foregroundStyle(.white).fixedSize()
                    }
                }
                if let guild = s.channels.first(where: { $0.id == s.channelId })?.guild {
                    Text(guild).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .fixedSize()
            if s.inCall {
                if members {
                    DiscordMembers(members: s.members, images: AgentImageCache.of(context.connection), limit: 5).fixedSize()
                } else {
                    Text("\(s.members.count) in call").font(.caption).foregroundStyle(.secondary).fixedSize()
                }
            }
            if let message = model.status {
                Text(message).font(.caption2).foregroundStyle(model.statusIsError ? .red : .secondary).lineLimit(2)
            }
        }
    }

    @ViewBuilder private func controls(_ status: DiscordStatus) -> some View {
        if status.snapshot.inCall {
            HStack(spacing: 6) {
                if live(status) {
                    Button("Stop") { Task { await model.action(DiscordCommand.shareStop.path, key: "share") } }
                        .buttonStyle(ServiceButtonStyle(tint: .red, prominent: true))
                        .frame(width: 64, height: 36)
                        .disabled(!status.control || model.isBusy("share"))
                        .accessibilityLabel("Stop screen share")
                }
                if status.chatTab {
                    Button { chatOpen = true } label: {
                        Image(systemName: status.chatUnread ? "bubble.left.and.exclamationmark.bubble.right.fill" : "bubble.left.and.bubble.right")
                    }
                    .buttonStyle(ServiceButtonStyle())
                    .frame(width: 44, height: 36)
                    .accessibilityLabel(status.chatUnread ? "Chat, unread messages" : "Chat")
                }
                DiscordVoiceButtons(status: status, model: model, compact: true).frame(height: 36).fixedSize()
            }
            .fixedSize()
        }
    }
}

/// Discord quick view (`discord-chat`): the newest messages of the chat, unread and mentions, Clear (on this phone)
/// and Open in Discord.
struct DiscordQuickChatWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<DiscordStatus>
    @State private var chat: ServiceFeed<DiscordChat>
    @State private var cleared: [String: Int64] = [:]

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: DiscordFeeds.status(context.connection))
        _chat = State(initialValue: DiscordFeeds.chat(context.connection, peek: true))
    }

    private var storeKey: String { "discord/chat-clear/" + context.key.agentReference }

    var body: some View {
        ServiceCard(title: ServiceTitle.of(context), symbol: "bubble.left.and.bubble.right", feed: feed, model: model) { status in
            if let reason = DiscordRules.unavailable(status) {
                DeckMessage(text: reason, symbol: "headphones")
            } else if !status.chat {
                DeckMessage(text: "The Discord chat is off in the computer's settings.", symbol: "bubble.left.and.bubble.right")
            } else if let value = chat.value {
                messages(value, status: status)
            } else if let error = chat.lastError {
                DeckMessage(text: error.message, symbol: "wifi.exclamationmark")
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .watching(feed.value?.chat == true ? [chat] : [])
        .onAppear {
            model.feeds = [feed, chat]
            cleared = context.localStore.value([String: Int64].self, for: storeKey) ?? [:]
        }
    }

    @ViewBuilder private func messages(_ value: DiscordChat, status: DiscordStatus) -> some View {
        if !value.ready {
            DeckMessage(text: value.error ?? "The chat is not ready.", symbol: "bubble.left.and.bubble.right")
        } else {
            let channel = value.channel?.id ?? "voice"
            GeometryReader { proxy in
                let limit = max(1, min(5, Int(proxy.size.height / 56)))
                let shown = DiscordRules.quickMessages(value, limit: limit, clearedThrough: cleared[channel])
                let unread = DiscordRules.quickMessages(value, limit: 30, clearedThrough: cleared[channel]).filter { !$0.isSelf }.count
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(value.channel.map { "#\($0.name)" } ?? value.callName ?? "Chat").font(.caption.weight(.semibold)).lineLimit(1)
                        if unread > 0 {
                            Text("\(unread) new").font(.caption2.weight(.bold)).padding(.horizontal, 5)
                                .background(Color.accentColor, in: Capsule()).foregroundStyle(.white)
                        }
                        Spacer(minLength: 0)
                        if let newest = value.messages.last, unread > 0 {
                            Button("Clear") { clear(channel: channel, through: newest.ts) }.font(.caption)
                                .accessibilityIdentifier("discord-quick-clear")
                        }
                        if status.chatControl {
                            Button {
                                Task { await model.action(DiscordCommand.chatOpen.path, key: "open") }
                            } label: { Image(systemName: "arrow.up.forward.app") }
                                .disabled(model.isBusy("open"))
                                .accessibilityLabel("Open in Discord")
                        }
                    }
                    if shown.isEmpty || unread == 0 && cleared[channel] != nil {
                        DeckMessage(text: "No new messages.", symbol: "checkmark.bubble")
                    } else {
                        ForEach(shown) { message in
                            DiscordMessageRow(message: message, mention: DiscordRules.mentions(message, user: status.snapshot.user),
                                              images: AgentImageCache.of(context.connection))
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func clear(channel: String, through ts: Int64) {
        cleared[channel] = ts
        if cleared.count > 25 { cleared = Dictionary(uniqueKeysWithValues: cleared.sorted { $0.value > $1.value }.prefix(25).map { ($0.key, $0.value) }) }
        context.localStore.set(cleared, for: storeKey)
    }
}

/// Discord ping ticker (`discord-pings`): mentions and direct messages of the last four hours, one at a time,
/// with next and clear (on this phone).
struct DiscordPingsWidget: View {
    let context: WidgetContext
    @State private var feed: ServiceFeed<DiscordStatus>
    @State private var cleared = DiscordPingsCleared()
    @State private var index = 0

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: DiscordFeeds.status(context.connection))
    }

    private var storeKey: String { "discord/pings-clear/" + context.key.agentReference }
    private var showText: Bool { DeckOptions(context.options).bool("text") ?? false }
    private var autoHide: Bool { DeckOptions(context.options).bool("autoHide") ?? false }

    var body: some View {
        ServiceCard(title: ServiceTitle.of(context), symbol: "at", feed: feed) { status in
            if let reason = DiscordRules.unavailable(status) {
                DeckMessage(text: reason, symbol: "headphones")
            } else {
                let now = context.connection.state?.ts ?? Int64(Date().timeIntervalSince1970 * 1000)
                let pings = DiscordRules.pings(status.snapshot, agentNow: now, cleared: cleared)
                if pings.isEmpty {
                    if !autoHide { DeckMessage(text: "No pings.", symbol: "checkmark.circle") }
                } else {
                    TimelineView(.periodic(from: .now, by: 5)) { timeline in
                        let shown = pings[(index + Int(timeline.date.timeIntervalSinceReferenceDate / 5)) % pings.count]
                        ping(shown, all: pings)
                    }
                }
            }
        }
        .onAppear { cleared = context.localStore.value(DiscordPingsCleared.self, for: storeKey) ?? DiscordPingsCleared() }
    }

    private func ping(_ ping: DiscordRules.Ping, all: [DiscordRules.Ping]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let badge = DiscordRules.pingBadge(all) {
                    Text(badge).font(.caption.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(ping.mention ? Color.orange : Color.indigo, in: Capsule()).foregroundStyle(.white)
                }
                Text(ping.author).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Text(Date(timeIntervalSince1970: TimeInterval(ping.ts) / 1000), style: .relative).font(.caption2).foregroundStyle(.secondary)
            }
            if let channel = ping.channel {
                Text("#\(channel)" + (ping.server.map { " · \($0)" } ?? "")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text("Direct message").font(.caption).foregroundStyle(.secondary)
            }
            if showText, !ping.text.isEmpty { Text(ping.text).font(.caption).lineLimit(3) }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if all.count > 1 {
                    Button { index += 1 } label: { Label("Next", systemImage: "chevron.right") }
                        .buttonStyle(ServiceButtonStyle()).frame(height: 32)
                }
                Button {
                    cleared.clearAll(through: all.map(\.ts).max() ?? ping.ts)
                    context.localStore.set(cleared, for: storeKey)
                } label: { Label("Clear", systemImage: "xmark") }
                    .buttonStyle(ServiceButtonStyle()).frame(height: 32)
                    .accessibilityIdentifier("discord-pings-clear")
            }
        }
        .accessibilityElement(children: .contain)
    }
}
