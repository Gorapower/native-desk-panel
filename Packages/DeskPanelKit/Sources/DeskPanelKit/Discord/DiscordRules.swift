import Foundation

/// The Discord widgets' rules (what the web panel does in `pc.js`, written again for the phone).
public enum DiscordRules {
    public static let statusPath = "/api/discord"
    public static let soundsPath = "/api/discord/sounds"
    /// The agent keeps at most this many watched servers.
    public static let maxWatched = 10
    /// The agent drops a watch after 30 s; the phone renews every 10 s.
    public static let watchRenewal: TimeInterval = 10
    /// Pings older than this (agent clock) are not shown.
    public static let pingMaxAge: Int64 = 4 * 3600 * 1000

    public static func sharePath(apps: Bool) -> String { apps ? "/api/discord/share?apps=true" : "/api/discord/share" }

    public static func chatPath(peek: Bool = false, picker: Bool = false, guild: String? = nil) -> String {
        ServicePath.make("/api/discord/chat", [("picker", picker ? "true" : nil), ("guild", guild), ("peek", peek ? "true" : nil)])
    }

    /// An avatar or server icon through the agent (only ids and hashes it reported are served).
    public static func imagePath(kind: String, id: String, hash: String) -> String? {
        guard kind == "guild" || kind == "user", !id.isEmpty, id.allSatisfy(\.isASCII), id.allSatisfy(\.isNumber),
              (1...64).contains(hash.count), hash.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
        else { return nil }
        return ServicePath.make("/api/discord/img", [("kind", kind), ("id", id), ("hash", hash)])
    }

    /// Read every half second in a call (speaking rings), every two seconds otherwise.
    public static func interval(_ status: DiscordStatus?) -> TimeInterval {
        status?.snapshot.inCall == true ? 0.5 : 2
    }

    /// Why a Discord widget shows no voice state, or nil when it can.
    public static func unavailable(_ status: DiscordStatus) -> String? {
        if !status.enabled { return L("Turn on Discord in the computer's settings (General › Discord).") }
        if !status.snapshot.connected { return status.snapshot.error ?? L("Connecting to Discord…") }
        return nil
    }

    /// The channel's title: its name, or the kind of call.
    public static func channelTitle(_ snapshot: DiscordSnapshot) -> String? {
        guard snapshot.inCall else { return nil }
        if let name = snapshot.channelName, !name.isEmpty { return name }
        return snapshot.channelKind == "call" ? L("Direct call") : L("Call")
    }

    /// The kind of channel the agent names (`call`, `group call`, `voice`, `stage`), for display.
    public static func channelKindName(_ kind: String) -> String {
        switch kind {
        case "call": return L("Direct call")
        case "group call": return L("Group call")
        case "voice": return L("Voice")
        case "stage": return L("Stage")
        default: return kind.capitalized
        }
    }

    /// Push to talk is on but Discord has no key for it: nobody hears you.
    public static func pushToTalkWithoutKey(_ snapshot: DiscordSnapshot) -> Bool { snapshot.pushToTalk && !snapshot.pttKey }

    // MARK: - Servers and channels

    /// A server and the channels the widget shows of it.
    public struct ServerGroup: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var icon: String?
        public var channels: [DiscordChannel]
        /// You are in one of its channels.
        public var current: Bool
        public var favourite: Bool
        /// People in its listed channels, when the agent said.
        public var inVoice: Int
    }

    /// Groups the channels by server, in the agent's order. With favourites set, only favourite servers, servers
    /// holding a favourite channel and the server you are in are shown, and a server with favourite channels shows
    /// only those (plus the one you are in). `all` (editing favourites) shows everything.
    public static func servers(_ snapshot: DiscordSnapshot, favourites: DiscordFavoriteSet, all: Bool = false) -> [ServerGroup] {
        var order: [String] = []
        var groups: [String: ServerGroup] = [:]
        for channel in snapshot.channels {
            let gid = channel.guildId ?? "-"
            if groups[gid] == nil {
                order.append(gid)
                groups[gid] = ServerGroup(id: gid, name: channel.guild ?? L("Server"), icon: channel.guildIcon, channels: [],
                                          current: false, favourite: favourites.guilds.contains(gid), inVoice: 0)
            }
            groups[gid]!.channels.append(channel)
            if channel.id == snapshot.channelId { groups[gid]!.current = true }
        }
        let filtering = !all && !favourites.isEmpty
        var result: [ServerGroup] = []
        for gid in order {
            guard var group = groups[gid] else { continue }
            let favChannels = group.channels.filter { favourites.channels.contains($0.id) }
            if filtering {
                guard group.favourite || !favChannels.isEmpty || group.current else { continue }
                if !favChannels.isEmpty {
                    group.channels = group.channels.filter { favourites.channels.contains($0.id) || $0.id == snapshot.channelId }
                }
            }
            group.inVoice = group.channels.reduce(0) { $0 + ($1.occupancy ?? 0) }
            result.append(group)
        }
        return result
    }

    /// The servers to watch for counts: the ones open on the phone, in the agent's id form, at most ten.
    public static func watchList(_ open: [String]) -> [String] {
        var seen = Set<String>()
        return open.filter { id in
            !id.isEmpty && id.count <= 21 && id.count >= 15 && id.allSatisfy { $0.isASCII && $0.isNumber } && seen.insert(id).inserted
        }.prefix(maxWatched).map { $0 }
    }

    // MARK: - Soundboard

    /// Discord's own sounds first, then the current server's, then the rest.
    public static func orderedSounds(_ sounds: [DiscordSound], currentGuild: String?) -> [DiscordSound] {
        let own = sounds.filter { $0.guildId == nil }
        let here = sounds.filter { $0.guildId != nil && $0.guildId == currentGuild }
        let rest = sounds.filter { $0.guildId != nil && $0.guildId != currentGuild }
        return own + here + rest
    }

    /// The server of the channel you are in.
    public static func currentGuild(_ snapshot: DiscordSnapshot) -> String? {
        snapshot.channels.first { $0.id == snapshot.channelId }?.guildId
    }

    public static func soundsMessage(_ sounds: DiscordSounds) -> String? {
        guard !sounds.ready else { return sounds.sounds.isEmpty ? L("No sounds to play.") : nil }
        switch sounds.code {
        case "off": return L("Discord is off on the computer.")
        case "notConnected": return sounds.error ?? L("Discord is not connected.")
        case "noCall": return L("Join a voice channel to use the soundboard.")
        default: return sounds.error ?? L("The soundboard is unavailable.")
        }
    }

    /// A sentence for a refused sound (`code` of the 400 answer).
    public static func soundRefusal(code: String?, error: String?) -> String {
        switch code {
        case "off": return L("Discord is off on the computer.")
        case "notConnected": return L("Discord is not connected.")
        case "unknown": return L("That sound is no longer available.")
        case "noCall": return L("Join a voice channel first.")
        case "refused": return error ?? L("Discord refused the sound.")
        default: return error ?? L("The sound did not play.")
        }
    }

    /// A sentence for a refused screen share action (`code` of the 400 answer).
    public static func shareRefusal(code: String?, error: String?) -> String {
        switch code {
        case "control": return L("Control is off for the Discord widget on the computer.")
        case "off": return L("Screen share is off in the computer's Discord settings.")
        case "notAllowed": return L("Discord did not allow PhoneBox to share the screen.")
        case "busy": return L("Discord is busy; try again.")
        case "noCall": return L("Join a voice channel first.")
        case "sharing": return L("Already sharing.")
        case "gone": return L("That app has closed.")
        case "notDirect": return L("Discord opened its own picker on the computer.")
        case "unknown": return L("That app is not in the list.")
        default: return error ?? L("Screen share failed.")
        }
    }

    // MARK: - Chat and pings

    /// A message that names you: Discord's mention flag, or `@you`, `@everyone`, `@here` in the text.
    public static func mentions(_ message: DiscordMessage, user: String?) -> Bool {
        if message.mention { return true }
        let text = message.text.lowercased()
        if text.contains("@everyone") || text.contains("@here") { return true }
        if let user, !user.isEmpty, text.contains("@" + user.lowercased()) { return true }
        return false
    }

    /// A Discord notification read as a ping: `Author (#channel, Server)` is a server mention, anything else a
    /// direct message.
    public struct Ping: Equatable, Sendable, Identifiable {
        public var id: String
        public var author: String
        public var channel: String?
        public var server: String?
        public var text: String
        public var ts: Int64
        public var mention: Bool
    }

    public static func ping(_ n: DiscordNotification, user: String?) -> Ping {
        let title = n.title
        if title.hasSuffix(")"), let open = title.range(of: " (#", options: .backwards) {
            let inner = title[open.upperBound..<title.index(before: title.endIndex)]
            if let comma = inner.range(of: ", ") {
                return Ping(id: n.key, author: String(title[..<open.lowerBound]), channel: String(inner[..<comma.lowerBound]),
                            server: String(inner[comma.upperBound...]), text: n.body, ts: n.ts, mention: true)
            }
        }
        let names = n.body.lowercased()
        let mention = names.contains("@everyone") || names.contains("@here")
            || (user.map { !$0.isEmpty && names.contains("@" + $0.lowercased()) } ?? false)
        return Ping(id: n.key, author: title, channel: nil, server: nil, text: n.body, ts: n.ts, mention: mention)
    }

    /// The pings to show: younger than four hours by the agent's clock, not cleared, newest first.
    public static func pings(_ snapshot: DiscordSnapshot, agentNow: Int64, cleared: DiscordPingsCleared) -> [Ping] {
        snapshot.notifications
            .filter { agentNow - $0.ts <= pingMaxAge && $0.ts > cleared.before && !cleared.keys.contains($0.key) }
            .sorted { $0.ts > $1.ts }
            .map { ping($0, user: snapshot.user) }
    }

    /// `@N` when any ping is a mention, else `DM N`.
    public static func pingBadge(_ pings: [Ping]) -> String? {
        guard !pings.isEmpty else { return nil }
        let mentions = pings.filter(\.mention).count
        return mentions > 0 ? "@\(mentions)" : L("DM \(pings.count)")
    }

    /// The quick view's messages: newest first, at most `limit`, after the ones cleared on this phone.
    public static func quickMessages(_ chat: DiscordChat, limit: Int, clearedThrough: Int64?) -> [DiscordMessage] {
        let fresh = chat.messages.filter { clearedThrough == nil || $0.ts > clearedThrough! }
        return Array(fresh.reversed().prefix(max(1, limit)))
    }
}

/// Pings cleared on this phone (per widget, in the host's local store): everything up to `before`, plus single keys.
public struct DiscordPingsCleared: Codable, Equatable, Sendable {
    public var before: Int64
    public var keys: [String]

    public init(before: Int64 = 0, keys: [String] = []) {
        self.before = before
        self.keys = keys
    }

    public mutating func clear(_ ping: DiscordRules.Ping) {
        keys = Array((keys + [ping.id]).suffix(40))
    }

    public mutating func clearAll(through ts: Int64) {
        before = max(before, ts)
        keys = []
    }
}
