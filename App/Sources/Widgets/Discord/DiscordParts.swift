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
    var showsInputMode = true
    var showsDeafen = true
    var size: SymbolButton.Size = .regular

    var body: some View {
        let s = status.snapshot
        voiceButton(.mute, symbol: s.muted ? "mic.slash.fill" : "mic.fill", label: s.muted ? L("Unmute") : L("Mute"),
                    selected: s.muted, enabled: status.control, id: "discord-mute")
        if showsDeafen {
            voiceButton(.deafen, symbol: s.deafened ? "speaker.slash.fill" : "headphones", label: s.deafened ? L("Undeafen") : L("Deafen"),
                        selected: s.deafened, enabled: status.control, id: "discord-deafen")
        }
        if showsInputMode, s.inputMode != nil {
            voiceButton(.inputMode, symbol: s.pushToTalk ? "hand.tap.fill" : "waveform",
                        label: s.pushToTalk ? L("Push to talk") : L("Voice activity"), selected: s.pushToTalk,
                        enabled: status.joinControl, id: "discord-inputmode", tint: nil)
        }
        if s.inCall {
            voiceButton(.leave, symbol: "phone.down.fill", label: L("Leave"), selected: true, enabled: status.control,
                        id: "discord-leave")
        }
    }

    private func voiceButton(_ command: DiscordCommand, symbol: String, label: String, selected: Bool, enabled: Bool,
                             id: String, tint: Color? = .red) -> some View {
        SymbolButton(symbol: symbol, label: label, tint: tint, state: selected ? .on : .off, isBusy: model.isBusy(id), size: size) {
            Task { await model.action(command.path, key: id) }
        }
        .disabled(!enabled)
        .accessibilityValue(selected ? L("On") : L("Off"))
        .accessibilityIdentifier(id)
    }
}

/// The people in the channel, with their state and a ring while they speak.
struct DiscordMembers: View {
    let members: [DiscordMember]
    let images: AgentImageCache
    var limit: Int?
    var showsNames = true

    var body: some View {
        let shown = limit.map { Array(members.prefix($0)) } ?? members
        ScrollView(.horizontal) {
            HStack(spacing: showsNames ? 6 : 4) {
                ForEach(shown) { member in
                    VStack(spacing: 3) {
                        InitialsAvatar(name: member.name, image: DiscordFeeds.avatar(member).flatMap(images.image), size: showsNames ? 36 : 28,
                                       ring: member.speaking ? .green : nil)
                            .overlay(alignment: .bottomTrailing) {
                                if member.deafened || member.muted {
                                    Image(systemName: member.deafened ? "speaker.slash.fill" : "mic.slash.fill")
                                        .font(.caption).imageScale(.small).foregroundStyle(.white)
                                        .padding(2).background(.red, in: Circle()).offset(x: 4, y: 3)
                                }
                            }
                        if showsNames { Text(member.name).font(.caption).lineLimit(1) }
                    }
                    .frame(width: showsNames ? 56 : nil)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(member.name + (member.speaking ? L(", speaking") : "") + (member.deafened ? L(", deafened") : member.muted ? L(", muted") : ""))
                }
                if let limit, members.count > limit {
                    Text(verbatim: "+\(members.count - limit)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .padding(.trailing, 4)
            .padding(.bottom, 3)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// Voice channels grouped by server, with favourites (starred on the phone, saved on the computer), then the last
/// notifications: under the channels where all of it fits, else as a second list, chosen in the header. Rows that scroll
/// have one height, so that none is cut.
struct DiscordChannelList: View {
    let context: WidgetContext
    let status: DiscordStatus
    let model: ServiceWidgetModel
    @Binding var open: Set<String>
    @Binding var override: DiscordFavoritesOverride?
    var columns = 1
    /// Off leaves the notifications alone.
    var showsChannels = true
    var notifications: [DiscordNotification] = []

    @Environment(\.panelLook) private var look
    @ScaledMetric(relativeTo: .subheadline) private var plainRow: CGFloat = 36
    @ScaledMetric(relativeTo: .subheadline) private var textRow: CGFloat = 50
    @ScaledMetric(relativeTo: .footnote) private var header: CGFloat = 18
    @State private var editing = false
    @State private var showsNotifications = false
    @State private var saving = false

    private var configVersion: String? { context.session.config?.version }

    private var favourites: (set: DiscordFavoriteSet, version: String?) {
        guard let configVersion else { return (DiscordFavoriteSet(options: context.options), nil) }
        let e = DiscordFavoritesOverride.effective(override, options: context.options, configVersion: configVersion)
        return (e.set, e.version)
    }

    private var canEdit: Bool { DiscordFavorites.canEdit(widgetID: context.widget.id) && configVersion != nil }

    private enum RowKind {
        case server(DiscordRules.ServerGroup)
        case channels([DiscordChannel])
        case empty, notificationsTitle
        case notification(DiscordNotification)
    }

    private struct Row: Identifiable {
        let id: String
        let kind: RowKind
    }

    private func rows(_ groups: [DiscordRules.ServerGroup]) -> [Row] {
        var rows: [Row] = groups.isEmpty ? [Row(id: "empty", kind: .empty)] : []
        for group in groups {
            rows.append(Row(id: "server/" + group.id, kind: .server(group)))
            guard open.contains(group.id) || group.current || editing else { continue }
            for start in stride(from: 0, to: group.channels.count, by: max(1, columns)) {
                let line = Array(group.channels[start..<min(start + max(1, columns), group.channels.count)])
                rows.append(Row(id: "channels/\(group.id)/\(start)", kind: .channels(line)))
            }
        }
        return rows
    }

    private var notificationRows: [Row] {
        editing ? [] : notifications.enumerated().map { Row(id: "notification/\($0.offset)", kind: .notification($0.element)) }
    }

    private func height(_ row: Row) -> CGFloat {
        if case .notification = row.kind { return textRow }
        return plainRow
    }

    var body: some View {
        let s = status.snapshot
        let favs = favourites
        let channels = showsChannels ? rows(DiscordRules.servers(s, favourites: favs.set, all: editing)) : []
        let notes = notificationRows
        let all = !showsChannels ? notes : notes.isEmpty ? channels : channels + [Row(id: "notifications", kind: .notificationsTitle)] + notes
        GeometryReader { geo in
            let fits = all.reduce(header) { $0 + height($1) + 2 } <= geo.size.height
            let second = !showsChannels || (!fits && !notes.isEmpty && showsNotifications)
            list(fits ? all : second ? notes : channels, current: s.channelId, favs: favs, tabs: showsChannels && !fits && !notes.isEmpty, second: second)
        }
    }

    private func list(_ rows: [Row], current: String?, favs: (set: DiscordFavoriteSet, version: String?), tabs: Bool, second: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 14) {
                if tabs {
                    tab(L("Voice channels"), second: false)
                    tab(L("Notifications"), second: true)
                } else {
                    sectionTitle(second ? L("Notifications") : editing ? L("Star servers and channels") : L("Voice channels"))
                }
                Spacer(minLength: 0)
                if canEdit, !second {
                    Button(editing ? L("Done") : L("Favourites")) { editing.toggle() }
                        .font(.footnote)
                        .foregroundStyle(look.accentColor)
                        .contentShape(Rectangle().inset(by: -12))
                        .buttonStyle(PressedStyle())
                        .accessibilityIdentifier("discord-edit-favourites")
                }
            }
            WidgetRows(data: rows, spacing: 2, scrolls: true) { row in
                Group {
                    switch row.kind {
                    case let .server(group): serverRow(group, favs: favs)
                    case let .channels(line):
                        HStack(spacing: 12) {
                            ForEach(line) { channelRow($0, current: $0.id == current, favs: favs) }
                            ForEach(line.count..<max(1, columns, line.count), id: \.self) { _ in Color.clear }
                        }
                    case .empty: Text("No voice channels.").font(.footnote).foregroundStyle(.secondary)
                    case .notificationsTitle: sectionTitle(L("Notifications")).frame(maxHeight: .infinity, alignment: .bottomLeading)
                    case let .notification(n):
                        VStack(alignment: .leading, spacing: 0) {
                            Text(n.title).font(.footnote.weight(.semibold)).lineLimit(1)
                            if !n.body.isEmpty { Text(n.body).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: height(row))
            }
            .id(second)
        }
    }

    private func tab(_ title: String, second: Bool) -> some View {
        Button { showsNotifications = second } label: {
            Text(title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(showsNotifications == second ? .primary : .secondary)
                .contentShape(Rectangle().inset(by: -12))
        }
        .buttonStyle(PressedStyle())
        .accessibilityAddTraits(showsNotifications == second ? .isSelected : [])
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
    }

    private func serverRow(_ group: DiscordRules.ServerGroup, favs: (set: DiscordFavoriteSet, version: String?)) -> some View {
        HStack(spacing: 8) {
            Button {
                if open.contains(group.id) { open.remove(group.id) } else { open.insert(group.id) }
            } label: {
                HStack(spacing: 8) {
                    InitialsAvatar(name: group.name, image: group.icon.flatMap { DiscordRules.imagePath(kind: "guild", id: group.id, hash: $0) }
                        .flatMap(AgentImageCache.of(context.connection).image), size: 24)
                    Text(group.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    if group.inVoice > 0 { occupancy(group.inVoice) }
                    Text(verbatim: "\(group.channels.count)").font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                    Image(systemName: open.contains(group.id) || group.current ? "chevron.down" : "chevron.forward")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).frame(width: 14)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressedStyle())
            .accessibilityLabel(group.inVoice > 0 ? L("\(group.name), \(group.channels.count) channels, \(group.inVoice) in voice") : L("\(group.name), \(group.channels.count) channels"))
            if editing { star(.guild, group.id, on: favs.set.contains(.guild, group.id), version: favs.version) }
        }
    }

    private func occupancy(_ count: Int) -> some View {
        HStack(spacing: 2) {
            Image(systemName: "person.fill").imageScale(.small)
            Text(verbatim: "\(count)").monospacedDigit()
        }
        .font(.footnote)
        .foregroundStyle(.green)
    }

    private func channelRow(_ channel: DiscordChannel, current: Bool, favs: (set: DiscordFavoriteSet, version: String?)) -> some View {
        HStack(spacing: 4) {
            Button {
                guard !current else { return }
                Task { await model.action(DiscordCommand.join(channel: channel.id).path, key: "join", done: L("Joining \(channel.name)…")) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: current ? "speaker.wave.2.fill" : "speaker.fill")
                        .font(.footnote).foregroundStyle(current ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary)).frame(width: 24)
                    Text(channel.name).font(.subheadline.weight(current ? .semibold : .regular)).lineLimit(1)
                    Spacer(minLength: 0)
                    if let n = channel.occupancy, n > 0 { occupancy(n) }
                    if current { Image(systemName: "checkmark").font(.footnote.weight(.semibold)).foregroundStyle(look.accentColor) }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressedStyle())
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
                .frame(width: 28, height: 28)
                .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(PressedStyle())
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
        FeedContent(feed: feed) { sounds in
            if let message = DiscordRules.soundsMessage(sounds) {
                WidgetMessage(text: message, symbol: "speaker.wave.3")
            } else {
                let ordered = DiscordRules.orderedSounds(sounds.sounds, currentGuild: DiscordRules.currentGuild(snapshot))
                VStack(alignment: .leading, spacing: 8) {
                    if !sounds.control { ControlNote(text: L("Turn on Control for the Discord widget on the computer to play sounds."), isWarning: true) }
                    ControlGrid(items: ordered, minWidth: 92, maxHeight: 56) { sound in
                        ControlButton(title: [sound.emoji, sound.name].compactMap { $0 }.joined(separator: " "),
                                      symbol: sound.emoji == nil ? "speaker.wave.2.fill" : nil, tint: .indigo) {
                            Task {
                                await model.action(DiscordCommand.playSound(id: sound.id, guild: sound.guildId).path, key: "sound") { error in
                                    if case let .coded(code, text) = error { return DiscordRules.soundRefusal(code: code, error: text) }
                                    return error.message
                                }
                            }
                        }
                        .disabled(!sounds.control)
                    }
                }
            }
        }
        .watching([feed])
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
    @Environment(\.panelLook) private var look
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 40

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
                    Text("Choose a channel").font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer()
                    Button("Done") { setPicking(false) }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(look.accentColor)
                        .contentShape(Rectangle().inset(by: -12))
                        .buttonStyle(PressedStyle())
                        .accessibilityIdentifier("discord-chat-channel")
                }
                .frame(minHeight: 30)
                chatFeed(pickerFeed) { picker($0) }
            }
        } else {
            chatFeed(feed) { messages($0) }
        }
    }

    private func chatFeed(_ feed: ServiceFeed<DiscordChat>, @ViewBuilder ready: @escaping (DiscordChat) -> some View) -> some View {
        FeedContent(feed: feed) { chat in
            if !chat.enabled {
                WidgetMessage(text: L("The Discord chat is off in the computer's settings."), symbol: "bubble.left.and.bubble.right")
            } else if !chat.ready {
                WidgetMessage(text: chat.error ?? L("The chat is not ready."), symbol: "bubble.left.and.bubble.right")
            } else {
                ready(chat)
            }
        }
        .watching([feed])
    }

    private func setPicking(_ on: Bool) {
        picking = on
        pickerServer = nil
        pickerChannels = nil
        pickerRequest += 1
    }

    private func messages(_ chat: DiscordChat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(chat.channel.map { "#\($0.name)" } ?? chat.callName ?? L("No channel")).font(.subheadline.weight(.semibold))
                    if let guild = chat.channel?.guild { Text(guild).font(.caption).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                SymbolButton(symbol: "list.bullet", label: L("Choose a channel"), size: .small) { setPicking(true) }
                    .accessibilityIdentifier("discord-chat-channel")
                if status.chatControl {
                    SymbolButton(symbol: "arrow.up.forward.app", label: L("Open in Discord"), isBusy: model.isBusy("open"), size: .small) {
                        Task { await model.action(DiscordCommand.chatOpen.path, key: "open") }
                    }
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(chat.messages) { message in
                            DiscordMessageRow(message: message, mention: DiscordRules.mentions(message, user: status.snapshot.user),
                                              images: AgentImageCache.of(connection))
                                .id(message.id)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onAppear { proxy.scrollTo(chat.messages.last?.id, anchor: .bottom) }
                .onChange(of: chat.messages.last?.id) { _, id in proxy.scrollTo(id, anchor: .bottom) }
            }
        }
    }

    private struct PickerRow: Identifiable {
        let id: String
        let title: String
        var unread = false
        var opens = false
        let action: () -> Void
    }

    /// Servers, then that server's text channels (`?picker=true&guild=`); a choice is sent once with
    /// `POST /api/discord/chat/choose`.
    @ViewBuilder private func picker(_ chat: DiscordChat) -> some View {
        if let server = pickerServer {
            Button { pickerServer = nil; pickerChannels = nil; pickerRequest += 1 } label: {
                Label(server.name, systemImage: "chevron.backward").font(.subheadline.weight(.semibold)).lineLimit(1)
                    .contentShape(Rectangle().inset(by: -10))
            }
            .buttonStyle(PressedStyle())
            if let channels = pickerChannels {
                if channels.isEmpty {
                    WidgetMessage(text: L("No text channels."), symbol: "number")
                } else {
                    pickerRows(channels.map { channel in
                        PickerRow(id: channel.id, title: "#" + channel.name, unread: channel.unread) { choose(channel.id) }
                    })
                }
            } else if let pickerError {
                WidgetMessage(text: pickerError, symbol: "exclamationmark.triangle")
            } else {
                WidgetMessage(text: L("Loading…"), isLoading: true)
            }
        } else {
            // the agent accepts `voice` in or out of a call: the chat then follows the next voice channel
            pickerRows([PickerRow(id: "voice", title: L("Follow the voice channel")) { choose("voice") }]
                + chat.servers.map { server in
                    PickerRow(id: "server/" + server.id, title: server.name, unread: server.unread, opens: true) { open(server) }
                })
        }
    }

    private func pickerRows(_ rows: [PickerRow]) -> some View {
        WidgetRows(data: rows, spacing: 0, scrolls: true) { row in
            Button(action: row.action) {
                HStack(spacing: 8) {
                    Text(row.title).font(.subheadline.weight(row.unread ? .semibold : .regular)).lineLimit(1)
                    if row.unread { Circle().fill(look.accentColor).frame(width: 7, height: 7).accessibilityHidden(true) }
                    Spacer()
                    if row.opens { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
                }
                .frame(minHeight: rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressedStyle())
            .disabled(model.isBusy("choose"))
        }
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
            setPicking(false)
            feed.refresh(after: 0)
        }
    }
}

struct DiscordMessageRow: View {
    let message: DiscordMessage
    let mention: Bool
    let images: AgentImageCache
    var maxLines = 6

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            InitialsAvatar(name: message.author,
                           image: message.avatar.flatMap { hash in message.authorId.flatMap { DiscordRules.imagePath(kind: "user", id: $0, hash: hash) } }
                               .flatMap(images.image),
                           size: 28)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(message.author).font(.footnote.weight(.semibold)).foregroundStyle(Self.color(message.color)).lineLimit(1)
                    if message.bot { Tag(text: L("Bot"), tint: .indigo) }
                    if message.ts > 0 {
                        Text(Date(timeIntervalSince1970: TimeInterval(message.ts) / 1000), style: .time).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).layoutPriority(1)
                    }
                }
                if !message.text.isEmpty { Text(message.text).font(.footnote).lineLimit(maxLines) }
                if message.attachments > 0 {
                    Label(message.attachments == 1 ? L("1 attachment") : L("\(message.attachments) attachments"), systemImage: "paperclip")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let embed = message.embed { Text(embed).font(.caption).foregroundStyle(.secondary).lineLimit(min(2, maxLines)) }
            }
            Spacer(minLength: 0)
        }
        .padding(mention ? 6 : 0)
        .background(mention ? Color.yellow.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
        FeedContent(feed: feed) { share in
            if !share.enabled {
                WidgetMessage(text: L("Screen share is off in the computer's Discord settings."), symbol: "rectangle.on.rectangle.slash")
            } else if !share.ready {
                WidgetMessage(text: share.error ?? (share.refused ? L("Discord did not allow screen share.") : L("Waiting for Discord…")),
                              symbol: "rectangle.on.rectangle.slash")
            } else if !share.inCall {
                WidgetMessage(text: L("Join a voice channel to share your screen."), symbol: "rectangle.on.rectangle")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if share.active == true {
                        ControlButton(title: share.name.map { L("Sharing \($0)") } ?? L("Sharing"), detail: L("Stop"), symbol: "stop.fill", tint: .red,
                                      state: .on, isBusy: model.isBusy("share")) {
                            Task { await model.action(DiscordCommand.shareStop.path, key: "share", describe: describe) }
                        }
                        .frame(height: 48)
                    }
                    ControlButton(title: L("Choose on the computer"), symbol: "macwindow", tint: .indigo) {
                        Task { await model.action(DiscordCommand.sharePick.path, key: "share", describe: describe) }
                    }
                    .frame(height: 48)
                    .disabled(!canStart || model.isBusy("share"))
                    if !canStart {
                        ControlNote(text: L("Turn on Control for the Discord widget on the computer to start a share."), isWarning: true)
                    }
                    if canStart, let apps = share.apps, !apps.isEmpty {
                        Text("Share an app").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        ControlGrid(items: apps, minWidth: 110, maxHeight: 52) { app in
                            ControlButton(title: app.name, symbol: "app.fill", tint: .indigo) {
                                Task { await model.action(DiscordCommand.shareApp(pid: app.pid).path, key: "share", describe: describe) }
                            }
                            .disabled(model.isBusy("share"))
                        }
                    }
                }
            }
        }
        .watching([feed])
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
