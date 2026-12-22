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
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1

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
    private var controlOff: String { L("Control is off: turn on Control for a Discord widget on the computer.") }

    var body: some View {
        ServiceCard(title: ServiceTitle.of(context), symbol: "headphones", tint: .indigo, feed: feed, model: model) { status in
            if !status.control, DiscordRules.unavailable(status) == nil { ControlLock(reason: controlOff) }
        } content: { status in
            if let reason = DiscordRules.unavailable(status) {
                WidgetMessage(text: reason, symbol: "headphones")
            } else {
                GeometryReader { geo in
                    if focusLayout, geo.size.width > 420 {
                        HStack(alignment: .top, spacing: 16) {
                            call(status, height: geo.size.height, panels: false)
                                .frame(width: min(300, geo.size.width * 0.42), alignment: .leading)
                            Divider()
                            tabs(status)
                        }
                    } else {
                        // The call, then the channels where at least two rows of them fit; otherwise they open from its buttons.
                        let listFits = geo.size.height >= 180 * unit
                        let hasList = showChannels || (showNotifications && !status.snapshot.notifications.isEmpty)
                        VStack(alignment: .leading, spacing: 10) {
                            call(status, height: geo.size.height, channelsButton: hasList && !listFits)
                            if listFits, hasList {
                                channels(status, columns: geo.size.width > 420 ? 2 : 1, notifications: 6)
                            }
                        }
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
                .navigationTitle(panel == .channels && !showChannels ? L("Notifications") : panel.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { self.panel = nil } } }
                .safeAreaInset(edge: .bottom) { ServiceStatusLine(model: model).padding() }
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

    /// The channel, its buttons and, in a card high enough, who is in it. `panels`: the chat, soundboard and screen share
    /// buttons (the side-by-side layout has tabs instead).
    private func call(_ status: DiscordStatus, height: CGFloat, panels: Bool = true, channelsButton: Bool = false) -> some View {
        let s = status.snapshot
        let roomy = height >= 130 * unit
        return VStack(alignment: .leading, spacing: roomy ? 10 : 6) {
            HStack(spacing: 8) {
                Image(systemName: s.inCall ? "speaker.wave.2.fill" : "speaker.slash.fill").foregroundStyle(s.inCall ? .green : .secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(DiscordRules.channelTitle(s) ?? L("Not in a voice channel")).font(roomy ? .headline : .subheadline.weight(.semibold))
                    if roomy, let kind = s.channelKind, s.inCall {
                        Text(DiscordRules.channelKindName(kind)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            let shown = panels ? self.panels(status, channels: channelsButton) : []
            // Every button in sight, or the panels behind one menu.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    DiscordVoiceButtons(status: status, model: model)
                    ForEach(shown) { panelButton($0, status, size: .regular) }
                }
                HStack(spacing: 8) {
                    DiscordVoiceButtons(status: status, model: model, size: .small)
                    ForEach(shown) { panelButton($0, status, size: .small) }
                }
                HStack(spacing: 8) {
                    DiscordVoiceButtons(status: status, model: model, showsInputMode: false, size: .small)
                    if !shown.isEmpty || s.inputMode != nil { moreMenu(shown, status) }
                }
            }
            if height >= 170 * unit, !s.members.isEmpty { DiscordMembers(members: s.members, images: images) }
            if roomy, DiscordRules.pushToTalkWithoutKey(s) {
                ControlNote(text: L("Push to talk is on but Discord has no key for it."), isWarning: true)
            }
            if roomy, !status.control { ControlNote(text: controlOff, isWarning: true) }
        }
    }

    private func panels(_ status: DiscordStatus, channels: Bool) -> [DiscordPanel] {
        (channels ? [.channels] : []) + (status.chat ? [.chat] : []) + (status.snapshot.inCall ? [.sounds] : []) + (status.share ? [.share] : [])
    }

    private func label(_ panel: DiscordPanel, _ status: DiscordStatus) -> (title: String, symbol: String) {
        switch panel {
        case .channels: return showChannels ? (panel.title, "list.bullet") : (L("Notifications"), "bell.fill")
        case .chat: return status.chatUnread ? (L("Chat, unread messages"), "bubble.left.and.exclamationmark.bubble.right.fill")
            : (panel.title, "bubble.left.and.bubble.right.fill")
        case .sounds: return (panel.title, "speaker.wave.3.fill")
        case .share: return (panel.title, "rectangle.on.rectangle")
        }
    }

    private func show(_ panel: DiscordPanel) {
        if focusLayout { tab = panel }
        self.panel = focusLayout && isWide ? nil : panel
    }

    private func panelButton(_ panel: DiscordPanel, _ status: DiscordStatus, size: SymbolButton.Size) -> some View {
        let (title, symbol) = label(panel, status)
        return SymbolButton(symbol: symbol, label: title, size: size) { show(panel) }
            .accessibilityIdentifier("discord-panel-\(panel.rawValue)")
    }

    private func moreMenu(_ panels: [DiscordPanel], _ status: DiscordStatus) -> some View {
        Menu {
            ForEach(panels) { panel in
                let (title, symbol) = label(panel, status)
                Button(title, systemImage: symbol) { show(panel) }
            }
            if status.snapshot.inputMode != nil {
                Button(status.snapshot.pushToTalk ? L("Push to talk") : L("Voice activity"), systemImage: status.snapshot.pushToTalk ? "hand.tap.fill" : "waveform") {
                    Task { await model.action(DiscordCommand.inputMode.path, key: "discord-inputmode") }
                }
                .disabled(!status.joinControl || model.isBusy("discord-inputmode"))
                .accessibilityIdentifier("discord-inputmode")
            }
        } label: {
            Image(systemName: "ellipsis").font(.footnote.weight(.semibold))
                .frame(width: 30, height: 30)
                .background(Color(.tertiarySystemFill), in: Circle())
                .contentShape(Rectangle().inset(by: -7))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More")
        .accessibilityIdentifier("discord-panel-menu")
    }

    private func channels(_ status: DiscordStatus, columns: Int, notifications: Int) -> some View {
        DiscordChannelList(context: context, status: status, model: model, open: $open, override: $override, columns: columns,
                           showsChannels: showChannels || isWide,
                           notifications: showNotifications ? Array(status.snapshot.notifications.prefix(notifications)) : [])
    }

    @State private var isWide = false

    @ViewBuilder private func tabs(_ status: DiscordStatus) -> some View {
        let available = [DiscordPanel.channels] + (status.snapshot.inCall ? [.sounds] : []) + (status.chat ? [.chat] : [])
            + (status.share ? [.share] : [])
        let shown = available.contains(tab) ? tab : .channels
        VStack(alignment: .leading, spacing: 10) {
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
            channels(status, columns: 2, notifications: 4)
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
                    .widgetCard() // the host's theme, like the standard card (S13)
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
                // one row when it fits, then without the people in it, else the controls under the channel
                ViewThatFits(in: .horizontal) {
                    bar(status, members: true)
                    bar(status, members: false)
                    ViewThatFits(in: .vertical) {
                        VStack(alignment: .leading, spacing: 6) {
                            info(status, members: false).frame(maxWidth: .infinity, alignment: .leading)
                            controls(status)
                        }
                        ViewThatFits(in: .horizontal) {
                            controls(status)
                            HStack(spacing: 8) { DiscordVoiceButtons(status: status, model: model, showsInputMode: false, size: .small) }
                            HStack(spacing: 8) {
                                DiscordVoiceButtons(status: status, model: model, showsInputMode: false, showsDeafen: false, size: .small)
                            }
                        }
                    }
                }
            } else if let status {
                WidgetMessage(text: DiscordRules.unavailable(status) ?? "", symbol: "headphones")
            } else if let error = feed.lastError {
                WidgetMessage(text: error.message, symbol: "wifi.exclamationmark")
            } else {
                WidgetMessage(text: L("Loading…"), isLoading: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) { ControlStatusBanner(status: model.controlStatus) }
        .watching(feed.value?.shareState == true && feed.value?.snapshot.inCall == true ? [share] : [])
    }

    private func live(_ status: DiscordStatus) -> Bool {
        status.snapshot.inCall && status.shareState && share.value?.active == true
    }

    private func bar(_ status: DiscordStatus, members: Bool) -> some View {
        HStack(spacing: 12) {
            info(status, members: members).fixedSize()
            Spacer(minLength: 0)
            controls(status)
        }
    }

    private func info(_ status: DiscordStatus, members: Bool) -> some View {
        let s = status.snapshot
        let guild = s.channels.first { $0.id == s.channelId }?.guild
        let people = s.inCall && !members ? L("\(s.members.count) in call") : nil
        return HStack(spacing: 10) {
            Image(systemName: s.inCall ? "speaker.wave.2.fill" : "speaker.slash.fill").foregroundStyle(s.inCall ? .green : .secondary)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(DiscordRules.channelTitle(s) ?? L("Not in a voice channel")).font(.subheadline.weight(.semibold))
                    if live(status) { Tag(text: L("Live"), tint: .red) }
                }
                let detail = [guild, people].compactMap { $0 }.joined(separator: " · ")
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            if s.inCall, members { DiscordMembers(members: s.members, images: AgentImageCache.of(context.connection), limit: 5, showsNames: false) }
        }
    }

    @ViewBuilder private func controls(_ status: DiscordStatus) -> some View {
        if status.snapshot.inCall {
            HStack(spacing: 10) {
                if live(status) {
                    SymbolButton(symbol: "rectangle.on.rectangle.slash", label: L("Stop screen share"), tint: .red, state: .on, isBusy: model.isBusy("share"),
                                 size: .small) {
                        Task { await model.action(DiscordCommand.shareStop.path, key: "share") }
                    }
                    .disabled(!status.control)
                }
                if status.chatTab {
                    SymbolButton(symbol: status.chatUnread ? "bubble.left.and.exclamationmark.bubble.right.fill" : "bubble.left.and.bubble.right.fill",
                                 label: status.chatUnread ? L("Chat, unread messages") : L("Chat"), size: .small) { chatOpen = true }
                }
                DiscordVoiceButtons(status: status, model: model, showsInputMode: false, size: .small)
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
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: DiscordFeeds.status(context.connection))
        _chat = State(initialValue: DiscordFeeds.chat(context.connection, peek: true))
    }

    private var storeKey: String { "discord/chat-clear/" + context.key.agentReference }

    var body: some View {
        ServiceCard(title: chatName, symbol: "bubble.left.and.bubble.right.fill", tint: .indigo, feed: feed, model: model) { status in
            if status.chat, DiscordRules.unavailable(status) == nil, let value = chat.value, value.ready {
                let unread = unread(value)
                if unread > 0, space.size.width >= 220 { Tag(text: L("\(unread) new"), tint: look.accentColor) }
                if let newest = value.messages.last, unread > 0 {
                    SymbolButton(symbol: "checkmark", label: L("Clear"), size: .small) { clear(channel: channelID(value), through: newest.ts) }
                        .accessibilityIdentifier("discord-quick-clear")
                }
                if status.chatControl {
                    SymbolButton(symbol: "arrow.up.forward.app", label: L("Open in Discord"), isBusy: model.isBusy("open"), size: .small) {
                        Task { await model.action(DiscordCommand.chatOpen.path, key: "open") }
                    }
                }
            }
        } content: { status in
            if let reason = DiscordRules.unavailable(status) {
                WidgetMessage(text: reason, symbol: "headphones")
            } else if !status.chat {
                WidgetMessage(text: L("The Discord chat is off in the computer's settings."), symbol: "bubble.left.and.bubble.right")
            } else {
                FeedContent(feed: chat) { messages($0, status: status) }
            }
        }
        .watching(feed.value?.chat == true ? [chat] : [])
        .onAppear {
            model.feeds = [feed, chat]
            cleared = context.localStore.value([String: Int64].self, for: storeKey) ?? [:]
        }
    }

    /// The channel shown stands in for the widget's own name.
    private var chatName: String {
        guard DeckOptions(context.options).title == nil, let value = chat.value, value.ready else { return ServiceTitle.of(context) }
        return value.channel.map { "#\($0.name)" } ?? value.callName ?? ServiceTitle.of(context)
    }

    private func channelID(_ value: DiscordChat) -> String { value.channel?.id ?? "voice" }

    private func unread(_ value: DiscordChat) -> Int {
        DiscordRules.quickMessages(value, limit: 30, clearedThrough: cleared[channelID(value)]).filter { !$0.isSelf }.count
    }

    @ViewBuilder private func messages(_ value: DiscordChat, status: DiscordStatus) -> some View {
        let through = cleared[channelID(value)]
        if !value.ready {
            WidgetMessage(text: value.error ?? L("The chat is not ready."), symbol: "bubble.left.and.bubble.right")
        } else if DiscordRules.quickMessages(value, limit: 1, clearedThrough: through).isEmpty || unread(value) == 0 && through != nil {
            WidgetMessage(text: L("No new messages."), symbol: "checkmark.bubble")
        } else {
            // As many of the newest messages as fit whole.
            ViewThatFits(in: .vertical) {
                ForEach([5, 4, 3, 2, 1], id: \.self) { stack(value, count: $0, lines: 3, status: status) }
                stack(value, count: 1, lines: 1, status: status)
            }
        }
    }

    private func stack(_ value: DiscordChat, count: Int, lines: Int, status: DiscordStatus) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(DiscordRules.quickMessages(value, limit: count, clearedThrough: cleared[channelID(value)])) { message in
                DiscordMessageRow(message: message, mention: DiscordRules.mentions(message, user: status.snapshot.user),
                                  images: AgentImageCache.of(context.connection), maxLines: lines)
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
    @Environment(\.widgetSpace) private var space
    @State private var index = 0

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: DiscordFeeds.status(context.connection))
    }

    private var storeKey: String { "discord/pings-clear/" + context.key.agentReference }
    private var showText: Bool { DeckOptions(context.options).bool("text") ?? false }
    private var autoHide: Bool { DeckOptions(context.options).bool("autoHide") ?? false }

    var body: some View {
        ServiceCard(title: ServiceTitle.of(context), symbol: "at", tint: .orange, feed: feed) { status in
            if let reason = DiscordRules.unavailable(status) {
                WidgetMessage(text: reason, symbol: "headphones")
            } else {
                let now = context.connection.state?.ts ?? Int64(Date().timeIntervalSince1970 * 1000)
                let pings = DiscordRules.pings(status.snapshot, agentNow: now, cleared: cleared)
                if pings.isEmpty {
                    if !autoHide { WidgetMessage(text: L("No pings."), symbol: "checkmark.circle") }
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
        let place = ping.channel.map { "#\($0)" + (ping.server.map { " · \($0)" } ?? "") } ?? L("Direct message")
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        if let badge = DiscordRules.pingBadge(all) { Tag(text: badge, tint: ping.mention ? .orange : .indigo) }
                        Text(ping.author).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            Text(place)
                            Text(Date(timeIntervalSince1970: TimeInterval(ping.ts) / 1000), style: .relative)
                        }
                        Text(place)
                    }
                    .lineLimit(1)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if all.count > 1 { SymbolButton(symbol: "chevron.forward", label: L("Next"), size: .small) { index += 1 } }
                SymbolButton(symbol: "xmark", label: L("Clear"), size: .small) {
                    cleared.clearAll(through: all.map(\.ts).max() ?? ping.ts)
                    context.localStore.set(cleared, for: storeKey)
                }
                .accessibilityIdentifier("discord-pings-clear")
            }
            if showText, !ping.text.isEmpty, space.size.height >= 90 {
                ViewThatFits(in: .vertical) {
                    ForEach([3, 2, 1], id: \.self) { Text(ping.text).font(.footnote).lineLimit($0) }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}
