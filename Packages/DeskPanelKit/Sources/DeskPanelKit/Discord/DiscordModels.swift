import Foundation

/// `GET /api/discord` (agent 0.10.19, `Program.cs` and `DiscordMonitor.cs`): Discord's voice state and what the
/// computer allows. Every flag is the agent's own decision from its settings and the widgets on enabled pages.
public struct DiscordStatus: Decodable, Equatable, Sendable {
    public var enabled = false
    public var snapshot = DiscordSnapshot()
    /// Mute, deafen and leave are accepted.
    public var control = false
    /// Screen share can be started and its apps listed (Discord widget's Control and the share switch).
    public var share = false
    /// The share state (Live, Stop) can be read.
    public var shareState = false
    /// Joining a channel and switching the input mode are accepted (the bar's own Control is not enough).
    public var joinControl = false
    /// A Discord widget has Control on.
    public var widgetControl = false
    /// "Open in Discord" from the chat is accepted.
    public var chatControl = false
    /// The read-only chat is on.
    public var chat = false
    /// The chat is on and a Discord widget shows it.
    public var chatTab = false
    public var chatUnread = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case enabled, snapshot, control, share, shareState, joinControl, widgetControl, chatControl, chat, chatTab, chatUnread
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.lenient(.enabled) ?? false
        snapshot = c.lenient(.snapshot) ?? DiscordSnapshot()
        control = c.lenient(.control) ?? false
        share = c.lenient(.share) ?? false
        shareState = c.lenient(.shareState) ?? share
        joinControl = c.lenient(.joinControl) ?? control
        widgetControl = c.lenient(.widgetControl) ?? false
        chatControl = c.lenient(.chatControl) ?? false
        chat = c.lenient(.chat) ?? false
        chatTab = c.lenient(.chatTab) ?? false
        chatUnread = c.lenient(.chatUnread) ?? false
    }
}

public struct DiscordSnapshot: Decodable, Equatable, Sendable {
    public var connected = false
    public var error: String?
    public var user: String?
    public var muted = false
    public var deafened = false
    /// nil when not in a voice channel or call.
    public var channelId: String?
    public var channelName: String?
    /// "voice", "call", "group call", "stage".
    public var channelKind: String?
    public var members: [DiscordMember] = []
    /// The voice and stage channels of every server.
    public var channels: [DiscordChannel] = []
    /// Newest first, at most 20.
    public var notifications: [DiscordNotification] = []
    /// "VOICE_ACTIVITY", "PUSH_TO_TALK" or nil (not reported yet).
    public var inputMode: String?
    /// A push-to-talk key is set in Discord.
    public var pttKey = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case connected, error, user, muted, deafened, channelId, channelName, channelKind, members, channels
        case notifications, inputMode, pttKey
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        connected = c.lenient(.connected) ?? false
        error = c.lenient(.error)
        user = c.lenient(.user)
        muted = c.lenient(.muted) ?? false
        deafened = c.lenient(.deafened) ?? false
        channelId = c.lenientID(.channelId)
        channelName = c.lenient(.channelName)
        channelKind = c.lenient(.channelKind)
        members = c.lenient(.members) ?? []
        channels = (c.lenient(.channels, [DiscordChannel].self) ?? []).filter { !$0.id.isEmpty }
        notifications = c.lenient(.notifications) ?? []
        inputMode = c.lenient(.inputMode)
        pttKey = c.lenient(.pttKey) ?? false
    }

    public var inCall: Bool { channelId != nil }
    public var pushToTalk: Bool { inputMode == "PUSH_TO_TALK" }
}

public struct DiscordMember: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var muted: Bool
    public var deafened: Bool
    /// Avatar hash for `/api/discord/img?kind=user`.
    public var avatar: String?
    public var speaking: Bool

    public init(id: String, name: String, muted: Bool = false, deafened: Bool = false, avatar: String? = nil,
                speaking: Bool = false) {
        self.id = id
        self.name = name
        self.muted = muted
        self.deafened = deafened
        self.avatar = avatar
        self.speaking = speaking
    }

    enum CodingKeys: String, CodingKey { case id, name, muted, deafened, avatar, speaking }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? ""
        muted = c.lenient(.muted) ?? false
        deafened = c.lenient(.deafened) ?? false
        avatar = c.lenient(.avatar)
        speaking = c.lenient(.speaking) ?? false
    }
}

public struct DiscordChannel: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var guild: String?
    public var guildId: String?
    public var guildIcon: String?
    /// Who is in it: only for favourite channels.
    public var people: [DiscordMember]?
    /// How many are in it: only for other channels of a server the phone watches.
    public var count: Int?

    public init(id: String, name: String, guild: String? = nil, guildId: String? = nil, guildIcon: String? = nil,
                people: [DiscordMember]? = nil, count: Int? = nil) {
        self.id = id
        self.name = name
        self.guild = guild
        self.guildId = guildId
        self.guildIcon = guildIcon
        self.people = people
        self.count = count
    }

    enum CodingKeys: String, CodingKey { case id, name, guild, guildId, guildIcon, people, count }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? ""
        guild = c.lenient(.guild)
        guildId = c.lenientID(.guildId)
        guildIcon = c.lenient(.guildIcon)
        people = c.lenient(.people)
        count = c.lenientInt(.count).map { Int($0) }
    }

    /// People in it, when the agent said.
    public var occupancy: Int? {
        let n = people?.count ?? count
        return n.flatMap { $0 > 0 ? $0 : nil }
    }
}

public struct DiscordNotification: Decodable, Equatable, Sendable {
    /// Agent clock, Unix milliseconds, when the agent received it.
    public var ts: Int64
    public var title: String
    /// Empty unless the computer shares message text.
    public var body: String

    public init(ts: Int64, title: String, body: String = "") {
        self.ts = ts
        self.title = title
        self.body = body
    }

    enum CodingKeys: String, CodingKey { case ts, title, body }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = c.lenientInt(.ts) ?? 0
        title = c.lenient(.title) ?? ""
        body = c.lenient(.body) ?? ""
    }

    /// A stable id for "clear" (time and title).
    public var key: String { "\(ts):\(title)" }
}

/// `GET /api/discord/chat` (read-only chat).
public struct DiscordChat: Decodable, Equatable, Sendable {
    public var enabled = false
    public var ready = false
    public var error: String?
    public var channel: DiscordChatChannel?
    /// The chat follows the voice channel you are in.
    public var voice = false
    public var callName: String?
    /// Oldest first, at most 30.
    public var messages: [DiscordMessage] = []
    public var servers: [DiscordServer] = []
    /// Text channels of the server asked for (`picker=true&guild=`).
    public var channels: [DiscordTextChannel]?

    public init() {}

    enum CodingKeys: String, CodingKey { case enabled, ready, error, channel, voice, callName, messages, servers, channels }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.lenient(.enabled) ?? false
        ready = c.lenient(.ready) ?? false
        error = c.lenient(.error)
        channel = c.lenient(.channel)
        voice = c.lenient(.voice) ?? false
        callName = c.lenient(.callName)
        messages = c.lenient(.messages) ?? []
        servers = c.lenient(.servers) ?? []
        channels = c.lenient(.channels)
    }
}

public struct DiscordChatChannel: Decodable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var guild: String?
    public var voice: Bool

    enum CodingKeys: String, CodingKey { case id, name, guild, voice }

    public init(id: String, name: String, guild: String? = nil, voice: Bool = false) {
        self.id = id
        self.name = name
        self.guild = guild
        self.voice = voice
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? ""
        guild = c.lenient(.guild)
        voice = c.lenient(.voice) ?? false
    }
}

public struct DiscordMessage: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var author: String
    public var authorId: String?
    public var avatar: String?
    /// The author's role colour, `#rrggbb`.
    public var color: String?
    public var bot: Bool
    public var text: String
    /// Discord's time, Unix milliseconds, or 0.
    public var ts: Int64
    public var attachments: Int
    public var embed: String?
    public var isSelf: Bool
    public var mention: Bool

    public init(id: String, author: String, text: String, ts: Int64 = 0, mention: Bool = false, isSelf: Bool = false) {
        self.id = id
        self.author = author
        self.text = text
        self.ts = ts
        self.mention = mention
        self.isSelf = isSelf
        bot = false
        attachments = 0
    }

    enum CodingKeys: String, CodingKey {
        case id, author, authorId, avatar, color, bot, text, ts, attachments, embed, mention
        case isSelf = "self"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        author = c.lenient(.author) ?? ""
        authorId = c.lenientID(.authorId)
        avatar = c.lenient(.avatar)
        color = c.lenient(.color)
        bot = c.lenient(.bot) ?? false
        text = c.lenient(.text) ?? ""
        ts = c.lenientInt(.ts) ?? 0
        attachments = Int(c.lenientInt(.attachments) ?? 0)
        embed = c.lenient(.embed)
        isSelf = c.lenient(.isSelf) ?? false
        mention = c.lenient(.mention) ?? false
    }
}

public struct DiscordServer: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var icon: String?
    public var unread: Bool

    enum CodingKeys: String, CodingKey { case id, name, icon, unread }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? ""
        icon = c.lenient(.icon)
        unread = c.lenient(.unread) ?? false
    }
}

public struct DiscordTextChannel: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var unread: Bool

    enum CodingKeys: String, CodingKey { case id, name, unread }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? ""
        unread = c.lenient(.unread) ?? false
    }
}

/// `GET /api/discord/sounds`: the soundboard, read only while in a voice channel.
public struct DiscordSounds: Decodable, Equatable, Sendable {
    public var ready = false
    /// `off`, `notConnected`, `noCall`, `unavailable`.
    public var code: String?
    public var error: String?
    public var sounds: [DiscordSound] = []
    public var control = false

    public init() {}

    enum CodingKeys: String, CodingKey { case ready, code, error, sounds, control }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ready = c.lenient(.ready) ?? false
        code = c.lenient(.code)
        error = c.lenient(.error)
        sounds = (c.lenient(.sounds, [DiscordSound].self) ?? []).filter { !$0.id.isEmpty }
        control = c.lenient(.control) ?? false
    }
}

public struct DiscordSound: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var emoji: String?
    /// nil for Discord's own sounds.
    public var guildId: String?

    public init(id: String, name: String, emoji: String? = nil, guildId: String? = nil) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.guildId = guildId
    }

    enum CodingKeys: String, CodingKey { case id, name, emoji, guildId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? ""
        emoji = c.lenient(.emoji)
        guildId = c.lenientID(.guildId)
    }
}

/// `GET /api/discord/share[?apps=true]`: screen share state and, on Windows, the apps that can be shared.
public struct DiscordShare: Decodable, Equatable, Sendable {
    public var enabled = false
    public var ready = false
    public var refused = false
    public var error: String?
    public var inCall = false
    /// nil until Discord reports.
    public var active: Bool?
    /// The app shared now.
    public var name: String?
    /// nil unless asked for and allowed; empty on Linux and macOS.
    public var apps: [DiscordShareApp]?

    public init() {}

    enum CodingKeys: String, CodingKey { case enabled, ready, refused, error, inCall, active, name, apps }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.lenient(.enabled) ?? false
        ready = c.lenient(.ready) ?? false
        refused = c.lenient(.refused) ?? false
        error = c.lenient(.error)
        inCall = c.lenient(.inCall) ?? false
        active = c.lenient(.active)
        name = c.lenient(.name)
        apps = c.lenient(.apps)
    }
}

public struct DiscordShareApp: Decodable, Equatable, Sendable, Identifiable {
    public var pid: Int
    public var name: String
    public var id: Int { pid }

    public init(pid: Int, name: String) {
        self.pid = pid
        self.name = name
    }
}

/// One Discord command, sent once (they toggle or join).
public enum DiscordCommand: Equatable, Sendable {
    case mute
    case deafen
    case inputMode
    case leave
    case join(channel: String)
    case playSound(id: String, guild: String?)
    case shareApp(pid: Int)
    case sharePick
    case shareStop
    case chatChoose(channel: String)
    case chatOpen
    /// Renews which servers this phone has open (read-only on the agent: how many are in their channels).
    case watch(guilds: [String])

    public var path: String {
        switch self {
        case .mute: return "/api/discord/mute"
        case .deafen: return "/api/discord/deafen"
        case .inputMode: return "/api/discord/inputmode"
        case .leave: return "/api/discord/leave"
        case let .join(channel): return ServicePath.make("/api/discord/join", [("channel", channel)])
        case let .playSound(id, guild): return ServicePath.make("/api/discord/sound", [("id", id), ("guild", guild)])
        case let .shareApp(pid): return ServicePath.make("/api/discord/share/app", [("pid", String(pid))])
        case .sharePick: return "/api/discord/share/pick"
        case .shareStop: return "/api/discord/share/stop"
        case let .chatChoose(channel): return ServicePath.make("/api/discord/chat/choose", [("channel", channel)])
        case .chatOpen: return "/api/discord/chat/open"
        case let .watch(guilds):
            return ServicePath.make("/api/discord/watch", [("guilds", guilds.prefix(DiscordRules.maxWatched).joined(separator: ","))])
        }
    }
}
