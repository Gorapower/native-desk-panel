// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/pc.js` (the `steam` and
// `steam-activity` widgets) and `www/widgets/steam-library.js` (tiles, favourites, launch answers).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// Steam (`steam`, `steam-activity`, agent 0.9.25+; `steam-library`, 0.9.28+): `GET /api/steam`,
// `/api/steam/avatar?id=`, `/api/steam/library`, `/api/steam/cover?id=` and
// `POST /api/steam/launch?id=&widget=`. The agent holds the Steam key. Shapes from `SteamSnapshot`, `SteamFriend`,
// `SteamActivityEvent` (SteamMonitor.cs), `SteamGame` (SteamLibrary.cs) and `OtherGame` (OtherGames.cs).

public struct SteamAnswer: Decodable, Equatable, Sendable {
    /// The computer's Steam switch.
    public var enabled: Bool
    public var snapshot: SteamSnapshot

    public init(enabled: Bool, snapshot: SteamSnapshot) {
        self.enabled = enabled
        self.snapshot = snapshot
    }

    enum CodingKeys: String, CodingKey { case enabled, snapshot }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.lenient(.enabled) ?? false
        snapshot = c.lenient(.snapshot) ?? SteamSnapshot()
    }

    public static let path = "/api/steam"

    public static func avatarPath(_ id: String) -> String { ServicePath.make("/api/steam/avatar", [("id", id)]) }
}

public struct SteamSnapshot: Decodable, Equatable, Sendable {
    public var connected = false
    public var error: String?
    public var totalFriends = 0
    public var onlineCount = 0
    public var friends: [SteamFriend] = []
    public var activity: [SteamActivity] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case connected, error, totalFriends, onlineCount, friends, activity }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        connected = c.lenient(.connected) ?? false
        error = c.lenient(.error, String.self).flatMap { $0.isEmpty ? nil : $0 }
        totalFriends = Int(c.lenientInt(.totalFriends) ?? 0)
        onlineCount = Int(c.lenientInt(.onlineCount) ?? 0)
        friends = c.lenient(.friends) ?? []
        activity = c.lenient(.activity) ?? []
    }
}

public struct SteamFriend: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// Steam's persona state: 0 offline, 1 online, 2 busy, 3 away, 4 snooze, 5 looking to trade, 6 looking to play.
    public var state: Int?
    public var game: String?
    /// Unix seconds.
    public var lastLogoff: Int64?
    public var hasAvatar: Bool

    public init(id: String, name: String, state: Int? = nil, game: String? = nil, lastLogoff: Int64? = nil,
                hasAvatar: Bool = false) {
        self.id = id
        self.name = name
        self.state = state
        self.game = game
        self.lastLogoff = lastLogoff
        self.hasAvatar = hasAvatar
    }

    enum CodingKeys: String, CodingKey { case id, name, state, game, lastLogoff, hasAvatar }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? "?"
        state = c.lenientInt(.state).map(Int.init)
        game = c.lenient(.game, String.self).flatMap { $0.isEmpty ? nil : $0 }
        lastLogoff = c.lenientInt(.lastLogoff)
        hasAvatar = c.lenient(.hasAvatar) ?? false
    }

    public var isOnline: Bool { (state ?? 0) > 0 }

    public static func stateLabel(_ state: Int) -> String {
        switch state {
        case 0: return L("Offline")
        case 1: return L("Online")
        case 2: return L("Busy")
        case 3: return L("Away")
        case 4: return L("Snooze")
        case 5: return L("Looking to trade")
        case 6: return L("Looking to play")
        default: return L("Online")
        }
    }

    /// "Playing X", the state, "Last seen 3 h ago".
    public func line(now: Date) -> String {
        if let game { return L("Playing \(game)") }
        if let state, state > 0 { return Self.stateLabel(state) }
        if let lastLogoff, lastLogoff > 0 {
            return L("Last seen \(PushFormat.duration(now.timeIntervalSince1970 - Double(lastLogoff))) ago")
        }
        if let state { return Self.stateLabel(state) }
        return "?"
    }
}

public struct SteamActivity: Decodable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// `playing`, `online`, `offline`.
    public var kind: String
    public var game: String?
    /// Unix ms.
    public var at: Int64
    public var hasAvatar: Bool

    enum CodingKeys: String, CodingKey { case id, name, kind, game, at, hasAvatar }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? "?"
        kind = c.lenient(.kind) ?? "online"
        game = c.lenient(.game, String.self).flatMap { $0.isEmpty ? nil : $0 }
        at = c.lenientInt(.at) ?? 0
        hasAvatar = c.lenient(.hasAvatar) ?? false
    }

    public var label: String {
        switch kind {
        case "playing": return game.map { L("Started playing \($0)") } ?? L("Started playing a game")
        case "offline": return L("Went offline")
        default: return L("Came online")
        }
    }
}

public enum SteamRules {
    public static var turnOn: String { L("Connect Steam in the computer’s settings (General › Steam).") }

    public enum Body: Equatable, Sendable {
        case loading
        case message(String)
        case friends([SteamFriend])
    }

    /// The friends list: online only unless `offline`; playing first, then by name.
    public static func friends(_ answer: SteamAnswer?, offline: Bool) -> Body {
        guard let answer else { return .loading }
        guard answer.enabled else { return .message(turnOn) }
        let s = answer.snapshot
        if !s.connected, s.friends.isEmpty { return .message(s.error ?? L("Connecting…")) }
        if s.totalFriends == 0 { return .message(L("No Steam friends found.")) }
        if s.friends.isEmpty { return .message(L("Steam did not return friend details.")) }
        let shown = s.friends.filter { offline || $0.isOnline }.sorted { a, b in
            if (a.game != nil) != (b.game != nil) { return a.game != nil }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return shown.isEmpty ? .message(L("No friends online.")) : .friends(shown)
    }

    /// The line over a stale list: the last read failed.
    public static func stale(_ answer: SteamAnswer?) -> String? {
        guard let s = answer?.snapshot, let error = s.error else { return nil }
        return L("Steam refresh failed; showing older data. \(error)")
    }
}

public struct SteamLibraryAnswer: Decodable, Equatable, Sendable {
    /// A library widget is on an enabled page.
    public var enabled: Bool
    /// Steam is on this computer.
    public var found: Bool
    public var error: String?
    /// The app id running now.
    public var running: String?
    public var games: [SteamGame]
    /// Games found outside Steam (Epic, GOG, Heroic, Lutris…; none on macOS).
    public var others: [OtherGame]

    enum CodingKeys: String, CodingKey { case enabled, found, error, running, games, others }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.lenient(.enabled) ?? false
        found = c.lenient(.found) ?? false
        error = c.lenient(.error, String.self).flatMap { $0.isEmpty ? nil : $0 }
        running = c.lenientID(.running)
        games = c.lenient(.games) ?? []
        others = c.lenient(.others) ?? []
    }

    public static let path = "/api/steam/library"

    public static func coverPath(_ id: String) -> String { ServicePath.make("/api/steam/cover", [("id", id)]) }

    /// `POST /api/steam/launch?id=&widget=<page>/<widget>`, sent once.
    public static func launchPath(_ id: String, widget: WidgetKey) -> String {
        ServicePath.make("/api/steam/launch", [("id", id), ("widget", widget.agentReference)])
    }
}

public struct SteamGame: Decodable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// Unix seconds, 0 never.
    public var lastPlayed: Int64
    public var sizeGb: Double
    /// `ready`, `update`, `updating`, `paused`.
    public var state: String
    /// 0…1 while downloading.
    public var progress: Double?
    public var cover: Bool

    enum CodingKeys: String, CodingKey { case id, name, lastPlayed, sizeGb, state, progress, cover }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? "App \(id)"
        lastPlayed = c.lenientInt(.lastPlayed) ?? 0
        sizeGb = c.lenient(.sizeGb) ?? 0
        state = c.lenient(.state) ?? "ready"
        progress = c.lenient(.progress)
        cover = c.lenient(.cover) ?? false
    }
}

public struct OtherGame: Decodable, Equatable, Sendable {
    /// `x:` and 16 hex characters.
    public var id: String
    public var name: String
    public var source: String
    public var cover: Bool
    public var shortcuts: [String]
    /// Store art (portrait), not a program icon.
    public var art: Bool

    enum CodingKeys: String, CodingKey { case id, name, source, cover, shortcuts, art }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(.id) ?? ""
        name = c.lenient(.name) ?? ""
        source = c.lenient(.source) ?? ""
        cover = c.lenient(.cover) ?? false
        shortcuts = c.lenient(.shortcuts) ?? []
        art = c.lenient(.art) ?? false
    }
}

/// The Game library widget's options and tiles.
public struct SteamLibraryOptions: Sendable {
    public var favorites: [String]
    public var onlyFavorites: Bool
    public var limit: Int
    public var allowLaunch: Bool
    public var allowLaunchOthers: Bool
    /// The first tap arms, a second within 4 s starts.
    public var confirm: Bool

    public init(_ options: JSONValue) {
        let o = DeckOptions(options)
        favorites = o.strings("favorites")
        onlyFavorites = o.bool("onlyFavorites") ?? false
        limit = min(60, max(1, o.int("limit") ?? 8))
        allowLaunch = o.bool("allowLaunch") ?? false
        allowLaunchOthers = o.bool("allowLaunchOthers") ?? false
        confirm = o.bool("confirm") ?? true
    }

    public struct Tile: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        /// A game found outside Steam.
        public var other: Bool
        public var cover: Bool
        public var favorite: Bool
        public var running: Bool
        public var state: String
        public var progress: Double?

        /// "Playing now", "Updating 41%", "Paused at 8%", "Update queued".
        public var status: String? {
            if running { return L("Playing now") }
            let percent = progress.map { Int(($0 * 100).rounded()) }
            switch state {
            case "updating": return percent.map { L("Updating \($0)%") } ?? L("Updating")
            case "paused": return percent.map { L("Paused at \($0)%") } ?? L("Update paused")
            case "update": return L("Update queued")
            default: return nil
            }
        }

        /// Up to two initials of the words.
        public var initials: String {
            let words = name.split(whereSeparator: { " :._–-".contains($0) }).prefix(2)
            let text = words.compactMap(\.first).map(String.init).joined().uppercased()
            return text.isEmpty ? "?" : text
        }
    }

    /// Favourites first in their order, then the rest; at most `limit`. Steam games only when Steam was found.
    public func tiles(_ answer: SteamLibraryAnswer) -> [Tile] {
        var all: [Tile] = []
        if answer.enabled, answer.found {
            all += answer.games.map {
                Tile(id: $0.id, name: $0.name, other: false, cover: $0.cover, favorite: favorites.contains($0.id),
                     running: answer.running == $0.id, state: $0.state, progress: $0.state == "ready" ? nil : $0.progress)
            }
        }
        all += answer.others.map {
            Tile(id: $0.id, name: $0.name, other: true, cover: $0.cover, favorite: favorites.contains($0.id),
                 running: false, state: "ready", progress: nil)
        }
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var picked = favorites.compactMap { byID[$0] }
        if !onlyFavorites { picked += all.filter { !favorites.contains($0.id) } }
        return Array(picked.prefix(limit))
    }

    public func message(_ answer: SteamLibraryAnswer?, tiles: [Tile]) -> String? {
        guard let answer else { return L("Loading…") }
        guard tiles.isEmpty else { return nil }
        if answer.others.isEmpty {
            if !answer.enabled { return L("Put this widget on an enabled page to read the library.") }
            if !answer.found { return L("Steam was not found on this computer.") }
            if answer.error != nil { return L("The Steam library could not be read.") }
        }
        return answer.games.isEmpty && answer.others.isEmpty ? L("No installed games found.") : L("None of the favorite games is installed.")
    }

    /// Why a tap does not start this tile, before anything is sent.
    public func refusal(_ tile: Tile) -> String? {
        if !allowLaunch { return L("Turn on “Let the phone start games” in this widget’s settings on the computer.") }
        if tile.other, !allowLaunchOthers {
            return L("Turn on “Let the phone start the games found outside Steam” in this widget’s settings on the computer.")
        }
        if tile.running { return L("\(tile.name) is already running.") }
        return nil
    }

    /// The sentence for a launch refusal (400 `{error, code}`).
    public static func describe(_ error: ServiceError, game: String) -> String {
        switch error {
        case let .coded(code, text):
            switch code {
            case "notinstalled": return L("\(game) is no longer installed.")
            case "off", "othersoff", "nosteam": return text ?? L("Could not start \(game).")
            default: return L("Could not start \(game).")
            }
        default: return error.message
        }
    }
}
