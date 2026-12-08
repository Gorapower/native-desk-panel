import DeskPanelKit
import SwiftUI

/// The feeds a Discord widget reads, all from its own host.
@MainActor
enum DiscordFeeds {
    static func status(_ connection: HostConnection) -> ServiceFeed<DiscordStatus> {
        ServiceFeed<DiscordStatus>.for(connection, path: DiscordRules.statusPath, interval: { DiscordRules.interval($0) })
    }

    static func sounds(_ connection: HostConnection) -> ServiceFeed<DiscordSounds> {
        ServiceFeed<DiscordSounds>.for(connection, path: DiscordRules.soundsPath, interval: { _ in 10 })
    }

    static func chat(_ connection: HostConnection, peek: Bool) -> ServiceFeed<DiscordChat> {
        ServiceFeed<DiscordChat>.for(connection, path: DiscordRules.chatPath(peek: peek), interval: { _ in peek ? 5 : 2 })
    }

    static func share(_ connection: HostConnection, apps: Bool) -> ServiceFeed<DiscordShare> {
        ServiceFeed<DiscordShare>.for(connection, path: DiscordRules.sharePath(apps: apps), interval: { _ in apps ? 2 : 4 })
    }

    /// The image path of a member's avatar.
    static func avatar(_ member: DiscordMember) -> String? {
        member.avatar.flatMap { DiscordRules.imagePath(kind: "user", id: member.id, hash: $0) }
    }
}

/// Mute, deafen, input mode and leave: only what the agent reports as allowed is enabled.
struct DiscordVoiceButtons: View {
    let status: DiscordStatus
    let model: ServiceWidgetModel
    var compact = false

    var body: some View {
        let s = status.snapshot
        HStack(spacing: 6) {
            voiceButton(.mute, symbol: s.muted ? "mic.slash.fill" : "mic.fill", label: s.muted ? L("Unmute") : L("Mute"),
                        selected: s.muted, enabled: status.control, id: "discord-mute")
            voiceButton(.deafen, symbol: s.deafened ? "speaker.slash.fill" : "headphones", label: s.deafened ? L("Undeafen") : L("Deafen"),
                        selected: s.deafened, enabled: status.control, id: "discord-deafen")
            if !compact, s.inputMode != nil {
                voiceButton(.inputMode, symbol: s.pushToTalk ? "hand.tap.fill" : "waveform",
                            label: s.pushToTalk ? L("Push to talk") : L("Voice activity"), selected: s.pushToTalk,
                            enabled: status.joinControl, id: "discord-inputmode", tint: .indigo)
            }
            if s.inCall {
                voiceButton(.leave, symbol: "phone.down.fill", label: L("Leave"), selected: true, enabled: status.control,
                            id: "discord-leave", tint: .red)
            }
        }
    }

    private func voiceButton(_ command: DiscordCommand, symbol: String, label: String, selected: Bool, enabled: Bool,
                             id: String, tint: Color = .red) -> some View {
        Button {
            Task { await model.action(command.path, key: id) }
        } label: {
            if compact { Image(systemName: symbol) } else { Label(label, systemImage: symbol).labelStyle(.iconOnly) }
        }
        .buttonStyle(ServiceButtonStyle(tint: tint, selected: selected))
        .frame(minWidth: 30, maxWidth: compact ? 44 : 56, minHeight: 34, maxHeight: 44)
        .disabled(!enabled || model.isBusy(id))
        .accessibilityLabel(label)
        .accessibilityValue(selected ? L("On") : L("Off"))
        .accessibilityIdentifier(id)
    }
}

/// The people in the channel, with their state and a ring while they speak.
struct DiscordMembers: View {
    let members: [DiscordMember]
    let images: AgentImageCache
    var limit: Int?

    var body: some View {
        let shown = limit.map { Array(members.prefix($0)) } ?? members
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(shown) { member in
                    VStack(spacing: 2) {
                        ZStack(alignment: .bottomTrailing) {
                            InitialsAvatar(name: member.name, image: DiscordFeeds.avatar(member).flatMap(images.image), size: 32,
                                           ring: member.speaking ? .green : nil)
                            if member.deafened || member.muted {
                                Image(systemName: member.deafened ? "speaker.slash.fill" : "mic.slash.fill")
                                    .font(.system(size: 9)).padding(2).background(.red, in: Circle()).foregroundStyle(.white)
                            }
                        }
                        Text(member.name).font(.caption2).lineLimit(1).frame(maxWidth: 56)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(member.name + (member.speaking ? L(", speaking") : "") + (member.deafened ? L(", deafened") : member.muted ? L(", muted") : ""))
                }
                if let limit, members.count > limit {
                    Text(verbatim: "+\(members.count - limit)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// Voice channels grouped by server, with favourites (starred on the phone, saved on the computer).
struct DiscordChannelList: View {
    let context: WidgetContext
    let status: DiscordStatus
    let model: ServiceWidgetModel
    @Binding var open: Set<String>
    @Binding var override: DiscordFavoritesOverride?
    var columns = 1

    @State private var editing = false
    @State private var saving = false

    private var configVersion: String? { context.session.config?.version }

    private var favourites: (set: DiscordFavoriteSet, version: String?) {
        guard let configVersion else { return (DiscordFavoriteSet(options: context.options), nil) }
        let e = DiscordFavoritesOverride.effective(override, options: context.options, configVersion: configVersion)
        return (e.set, e.version)
    }

    private var canEdit: Bool { DiscordFavorites.canEdit(widgetID: context.widget.id) && configVersion != nil }

    var body: some View {
        let s = status.snapshot
        let favs = favourites
        let groups = DiscordRules.servers(s, favourites: favs.set, all: editing)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(editing ? L("Star servers and channels") : L("Voice channels"))
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                Spacer()
                if canEdit {
                    Button(editing ? L("Done") : L("Favourites")) { editing.toggle() }
                        .font(.caption)
                        .accessibilityIdentifier("discord-edit-favourites")
                }
            }
            if groups.isEmpty {
                Text("No voice channels.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 3) {
                    serverHeader(group, favs: favs)
                    if open.contains(group.id) || group.current || editing {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: max(1, columns)), spacing: 4) {
                            ForEach(group.channels) { channel in
                                channelRow(channel, current: channel.id == s.channelId, favs: favs)
                            }
                        }
                    }
                }
            }
        }
    }

    private func serverHeader(_ group: DiscordRules.ServerGroup, favs: (set: DiscordFavoriteSet, version: String?)) -> some View {
        HStack(spacing: 6) {
            Button {
                if open.contains(group.id) { open.remove(group.id) } else { open.insert(group.id) }
            } label: {
                HStack(spacing: 6) {
                    InitialsAvatar(name: group.name, image: group.icon.flatMap { DiscordRules.imagePath(kind: "guild", id: group.id, hash: $0) }
                        .flatMap(AgentImageCache.of(context.connection).image), size: 20)
                    Text(group.name).font(.caption.weight(.semibold)).lineLimit(1)
                    Text(verbatim: "\(group.channels.count)").font(.caption2).foregroundStyle(.secondary)
                    if group.inVoice > 0 {
                        Label { Text(verbatim: "\(group.inVoice)") } icon: { Image(systemName: "person.fill") }.font(.caption2).foregroundStyle(.green)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: open.contains(group.id) || group.current ? "chevron.down" : "chevron.right")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(group.inVoice > 0 ? L("\(group.name), \(group.channels.count) channels, \(group.inVoice) in voice") : L("\(group.name), \(group.channels.count) channels"))
            if editing { star(.guild, group.id, on: favs.set.contains(.guild, group.id), version: favs.version) }
        }
    }

    private func channelRow(_ channel: DiscordChannel, current: Bool, favs: (set: DiscordFavoriteSet, version: String?)) -> some View {
        HStack(spacing: 4) {
            Button {
                guard !current else { return }
                Task { await model.action(DiscordCommand.join(channel: channel.id).path, key: "join", done: L("Joining \(channel.name)…")) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "speaker.wave.2").font(.caption2)
                    Text(channel.name).font(.caption).lineLimit(1)
                    Spacer(minLength: 0)
                    if let n = channel.occupancy { Text(verbatim: "\(n)").font(.caption2.weight(.semibold)).foregroundStyle(.green) }
                }
                .padding(.horizontal, 6).padding(.vertical, 5)
                .background(current ? Color.accentColor.opacity(0.25) : Color(.tertiarySystemFill).opacity(0.6),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!status.joinControl || model.isBusy("join") || editing)
            .accessibilityLabel(current ? L("\(channel.name), you are here") : L("Join \(channel.name)"))
            .accessibilityIdentifier("discord-channel-\(channel.id)")
            if editing { star(.channel, channel.id, on: favs.set.contains(.channel, channel.id), version: favs.version) }
        }
    }

    private func star(_ kind: DiscordFavoriteKind, _ id: String, on: Bool, version: String?) -> some View {
        Button {
            guard let version, let configVersion else { return }
            Task { await save(kind, id, on: !on, version: version, base: configVersion) }
        } label: {
            Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? Color.yellow : Color.secondary)
        }
        .buttonStyle(.plain)
        .frame(width: 28, height: 28)
        .disabled(saving || version == nil)
        .accessibilityLabel(on ? L("Remove from favourites") : L("Add to favourites"))
        .accessibilityIdentifier("discord-star-\(id)")
    }

    /// One write at a time, over the version this phone loaded; a conflict asks to try again after the reload.
    private func save(_ kind: DiscordFavoriteKind, _ id: String, on: Bool, version: String, base: String) async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        let current = favourites.set
        let wanted = current.setting(kind, id, on: on)
        if on, (kind == .guild ? wanted.guilds : wanted.channels).count > DiscordFavorites.maxPerList {
            model.show(L("At most \(DiscordFavorites.maxPerList) favourites."), error: true)
            return
        }
        DeckHaptics.tap()
        do {
            let result = try await DiscordFavorites.send(context.connection, page: context.page.id, widget: context.widget.id,
                                                         kind: kind, id: id, on: on, version: version)
            switch result {
            case let .saved(newVersion):
                override = DiscordFavoritesOverride(base: base, version: newVersion, set: wanted)
            case .conflict:
                model.show(L("The settings changed on the computer. Try again in a moment."), error: true)
                DeckHaptics.failure()
            case let .refused(reason):
                model.show(reason, error: true)
                DeckHaptics.failure()
            }
        } catch let error as ServiceError {
            model.show(error.message, error: true)
        } catch {
            model.show(ServiceError.unknownOutcome.message, error: true)
        }
    }
}

/// The last Discord notifications.
struct DiscordNotificationList: View {
    let notifications: [DiscordNotification]
    var limit = 6

    var body: some View {
        if !notifications.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text("Notifications").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                ForEach(Array(notifications.prefix(limit).enumerated()), id: \.offset) { _, n in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(n.title).font(.caption.weight(.semibold)).lineLimit(1)
                        if !n.body.isEmpty { Text(n.body).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// The soundboard: sounds you can play while in a voice channel.
struct DiscordSoundboard: View {
    let connection: HostConnection
    let model: ServiceWidgetModel
    let snapshot: DiscordSnapshot
    @State private var feed: ServiceFeed<DiscordSounds>

    init(connection: HostConnection, model: ServiceWidgetModel, snapshot: DiscordSnapshot) {
        self.connection = connection
        self.model = model
        self.snapshot = snapshot
        _feed = State(initialValue: DiscordFeeds.sounds(connection))
    }

    var body: some View {
        ServiceCard(title: "", symbol: "", feed: feed, padding: 0) { sounds in
            if let message = DiscordRules.soundsMessage(sounds) {
                DeckMessage(text: message, symbol: "speaker.wave.3")
            } else {
                let ordered = DiscordRules.orderedSounds(sounds.sounds, currentGuild: DiscordRules.currentGuild(snapshot))
                VStack(alignment: .leading, spacing: 4) {
                    if !sounds.control {
                        Text("Turn on Control for the Discord widget on the computer to play sounds.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    DeckButtonGrid(items: ordered, minWidth: 92, height: 44) { sound in
                        Button {
                            Task {
                                await model.action(DiscordCommand.playSound(id: sound.id, guild: sound.guildId).path, key: "sound") { error in
                                    if case let .coded(code, text) = error { return DiscordRules.soundRefusal(code: code, error: text) }
                                    return error.message
                                }
                            }
                        } label: {
                            Text([sound.emoji, sound.name].compactMap { $0 }.joined(separator: " "))
                        }
                        .buttonStyle(ServiceButtonStyle())
                        .disabled(!sounds.control || model.isBusy("sound"))
                    }
                }
            }
        }
        .onChange(of: snapshot.channelId) { _, _ in feed.refresh(after: 0) }
    }
}

/// The read-only chat of the channel Discord shows (or the voice channel's), with Open in Discord.
struct DiscordChatView: View {
    let connection: HostConnection
    let model: ServiceWidgetModel
    let status: DiscordStatus
    @State private var feed: ServiceFeed<DiscordChat>
    /// The servers without reading messages (`?picker=true`), watched instead of the chat while choosing, so the
    /// agent does not mark messages seen that are not on screen.
    @State private var pickerFeed: ServiceFeed<DiscordChat>
    /// Choosing the channel: the servers, then the text channels of the one tapped.
    @State private var picking = false
    @State private var pickerServer: DiscordServer?
    @State private var pickerChannels: [DiscordTextChannel]?
    @State private var pickerError: String?
    @State private var pickerRequest = 0

    init(connection: HostConnection, model: ServiceWidgetModel, status: DiscordStatus) {
        self.connection = connection
        self.model = model
        self.status = status
        _feed = State(initialValue: DiscordFeeds.chat(connection, peek: false))
        _pickerFeed = State(initialValue: ServiceFeed<DiscordChat>.for(connection, path: DiscordRules.chatPath(picker: true),
                                                                       interval: { _ in 5 }))
    }

    var body: some View {
        if picking {
            VStack(alignment: .leading, spacing: 6) {
                // the header stays while the list loads or fails, so Done always leaves the picker
                HStack {
                    Label("Choose a channel", systemImage: "number").font(.caption.weight(.semibold))
                    Spacer()
                    channelButton
                }
                ServiceCard(title: "", symbol: "", feed: pickerFeed, padding: 0) { chat in
                    if !chat.enabled {
                        DeckMessage(text: L("The Discord chat is off in the computer's settings."), symbol: "bubble.left.and.bubble.right")
                    } else if !chat.ready {
                        DeckMessage(text: chat.error ?? L("The chat is not ready."), symbol: "bubble.left.and.bubble.right")
                    } else {
                        picker(chat)
                    }
                }
            }
        } else {
            ServiceCard(title: "", symbol: "", feed: feed, padding: 0) { chat in
                if !chat.enabled {
                    DeckMessage(text: L("The Discord chat is off in the computer's settings."), symbol: "bubble.left.and.bubble.right")
                } else if !chat.ready {
                    DeckMessage(text: chat.error ?? L("The chat is not ready."), symbol: "bubble.left.and.bubble.right")
                } else {
                    messages(chat)
                }
            }
        }
    }

    private var channelButton: some View {
        Button(picking ? L("Done") : L("Channel")) {
            picking.toggle()
            pickerServer = nil
            pickerChannels = nil
            pickerRequest += 1
        }
        .font(.caption)
        .accessibilityIdentifier("discord-chat-channel")
    }

    private func messages(_ chat: DiscordChat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(chat.channel.map { "#\($0.name)" } ?? chat.callName ?? L("No channel"), systemImage: "number")
                    .font(.caption.weight(.semibold)).lineLimit(1)
                if let guild = chat.channel?.guild { Text(guild).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                Spacer()
                channelButton
                if status.chatControl {
                    Button("Open in Discord") {
                        Task { await model.action(DiscordCommand.chatOpen.path, key: "open") }
                    }
                    .font(.caption)
                    .disabled(model.isBusy("open"))
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(chat.messages) { message in
                            DiscordMessageRow(message: message, mention: DiscordRules.mentions(message, user: status.snapshot.user),
                                              images: AgentImageCache.of(connection))
                                .id(message.id)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(chat.messages.last?.id, anchor: .bottom) }
                .onChange(of: chat.messages.last?.id) { _, id in proxy.scrollTo(id, anchor: .bottom) }
            }
        }
    }

    /// Servers, then that server's text channels (`?picker=true&guild=`); a choice is sent once with
    /// `POST /api/discord/chat/choose`.
    @ViewBuilder private func picker(_ chat: DiscordChat) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if let server = pickerServer {
                    Button { pickerServer = nil; pickerChannels = nil; pickerRequest += 1 } label: {
                        Label(server.name, systemImage: "chevron.left").font(.caption.weight(.semibold))
                    }
                    if let channels = pickerChannels {
                        if channels.isEmpty { Text("No text channels.").font(.caption).foregroundStyle(.secondary) }
                        ForEach(channels) { channel in
                            pickerRow("#" + channel.name, unread: channel.unread) { choose(channel.id) }
                        }
                    } else if let pickerError {
                        Text(pickerError).font(.caption).foregroundStyle(.red)
                    } else {
                        ProgressView()
                    }
                } else {
                    // the agent accepts `voice` in or out of a call: the chat then follows the next voice channel
                    pickerRow(L("Follow the voice channel"), unread: false) { choose("voice") }
                    ForEach(chat.servers) { server in
                        pickerRow(server.name, unread: server.unread) { open(server) }
                    }
                }
            }
        }
    }

    private func pickerRow(_ title: String, unread: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.callout).lineLimit(1)
                if unread { Circle().fill(Color.accentColor).frame(width: 6, height: 6) }
                Spacer()
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isBusy("choose"))
    }

    private func open(_ server: DiscordServer) {
        pickerServer = server
        pickerChannels = nil
        pickerError = nil
        pickerRequest += 1
        let request = pickerRequest
        Task {
            do {
                let answer = try await model.client.read(DiscordRules.chatPath(picker: true, guild: server.id), as: DiscordChat.self)
                guard request == pickerRequest else { return }
                pickerChannels = answer.channels ?? []
            } catch let error as ServiceError {
                guard request == pickerRequest else { return }
                pickerError = error.message
            } catch {}
        }
    }

    private func choose(_ channel: String) {
        Task {
            await model.action(DiscordCommand.chatChoose(channel: channel).path, key: "choose")
            picking = false
            pickerServer = nil
            pickerChannels = nil
            pickerRequest += 1
            feed.refresh(after: 0)
        }
    }
}

struct DiscordMessageRow: View {
    let message: DiscordMessage
    let mention: Bool
    let images: AgentImageCache

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            InitialsAvatar(name: message.author,
                           image: message.avatar.flatMap { hash in message.authorId.flatMap { DiscordRules.imagePath(kind: "user", id: $0, hash: hash) } }
                               .flatMap(images.image),
                           size: 24)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(message.author).font(.caption.weight(.semibold)).foregroundStyle(Self.color(message.color))
                    if message.bot { Text("BOT").font(.system(size: 8, weight: .bold)).padding(.horizontal, 3).background(.indigo, in: Capsule()).foregroundStyle(.white) }
                    if message.ts > 0 {
                        Text(Date(timeIntervalSince1970: TimeInterval(message.ts) / 1000), style: .time).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if !message.text.isEmpty { Text(message.text).font(.caption).lineLimit(6) }
                if message.attachments > 0 {
                    Label(message.attachments == 1 ? L("1 attachment") : L("\(message.attachments) attachments"), systemImage: "paperclip")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if let embed = message.embed { Text(embed).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }
            }
        }
        .padding(4)
        .background(mention ? Color.yellow.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
    }

    static func color(_ hex: String?) -> Color {
        guard let hex, hex.hasPrefix("#"), hex.count == 7, let value = UInt32(hex.dropFirst(), radix: 16), value != 0 else { return .primary }
        return Color(red: Double((value >> 16) & 0xff) / 255, green: Double((value >> 8) & 0xff) / 255, blue: Double(value & 0xff) / 255)
    }
}

/// Screen share: start sharing an app (Windows lists them), Discord's own picker, or stop.
struct DiscordShareView: View {
    let connection: HostConnection
    let model: ServiceWidgetModel
    /// `/api/discord`'s `share`: starting a share is allowed (the bar's Control only allows Stop).
    let canStart: Bool
    @State private var feed: ServiceFeed<DiscordShare>

    init(connection: HostConnection, model: ServiceWidgetModel, canStart: Bool) {
        self.connection = connection
        self.model = model
        self.canStart = canStart
        _feed = State(initialValue: DiscordFeeds.share(connection, apps: true))
    }

    private func describe(_ error: ServiceError) -> String {
        if case let .coded(code, text) = error { return DiscordRules.shareRefusal(code: code, error: text) }
        return error.message
    }

    var body: some View {
        ServiceCard(title: "", symbol: "", feed: feed, padding: 0) { share in
            if !share.enabled {
                DeckMessage(text: L("Screen share is off in the computer's Discord settings."), symbol: "rectangle.on.rectangle.slash")
            } else if !share.ready {
                DeckMessage(text: share.error ?? (share.refused ? L("Discord did not allow screen share.") : L("Waiting for Discord…")),
                            symbol: "rectangle.on.rectangle.slash")
            } else if !share.inCall {
                DeckMessage(text: L("Join a voice channel to share your screen."), symbol: "rectangle.on.rectangle")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    if share.active == true {
                        HStack {
                            Label(share.name.map { L("Sharing \($0)") } ?? L("Sharing"), systemImage: "dot.radiowaves.left.and.right")
                                .font(.callout.weight(.semibold)).foregroundStyle(.red)
                            Spacer()
                            Button("Stop") { Task { await model.action(DiscordCommand.shareStop.path, key: "share", describe: describe) } }
                                .buttonStyle(ServiceButtonStyle(tint: .red, prominent: true))
                                .frame(width: 80, height: 34)
                                .disabled(model.isBusy("share"))
                        }
                    }
                    Button {
                        Task { await model.action(DiscordCommand.sharePick.path, key: "share", describe: describe) }
                    } label: {
                        Label("Choose on the computer", systemImage: "macwindow")
                    }
                    .buttonStyle(ServiceButtonStyle())
                    .frame(height: 40)
                    .disabled(!canStart || model.isBusy("share"))
                    if !canStart {
                        Text("Turn on Control for the Discord widget on the computer to start a share.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if canStart, let apps = share.apps, !apps.isEmpty {
                        Text("Share an app").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                        DeckButtonGrid(items: apps, minWidth: 110, height: 40) { app in
                            Button(app.name) {
                                Task { await model.action(DiscordCommand.shareApp(pid: app.pid).path, key: "share", describe: describe) }
                            }
                            .buttonStyle(ServiceButtonStyle())
                            .disabled(model.isBusy("share"))
                        }
                    }
                }
            }
        }
    }
}

/// Sheets the Discord widgets open.
enum DiscordPanel: String, Identifiable {
    case channels, sounds, chat, share
    var id: String { rawValue }

    var title: String {
        switch self {
        case .channels: return L("Channels")
        case .sounds: return L("Soundboard")
        case .chat: return L("Chat")
        case .share: return L("Screen share")
        }
    }
}
