import Foundation

/// A Spotify track, episode or playlist as the agent hands it out (`TrackOf`/`PlaylistOf` in `SpotifyControl.cs`):
/// an id (`spotify:track:…`, `spotify:episode:…`, `spotify:playlist:…`), a name, the artist (or show, or the
/// playlist's owner) and a cover on `i.scdn.co`.
public struct SpotifyItem: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var artist: String
    /// Only an `https://i.scdn.co/image/<id>` address passes (`SpotifyRules.coverURL`).
    public var image: String?

    public init(id: String, name: String, artist: String = "", image: String? = nil) {
        self.id = id
        self.name = name
        self.artist = artist
        self.image = image
    }

    enum CodingKeys: String, CodingKey { case id, name, artist, image }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? ""
        artist = c.lenient(.artist) ?? ""
        image = c.lenient(.image)
    }

    public var coverURL: URL? { SpotifyRules.coverURL(image) }
}

/// `GET /api/controls/spotify/state`: the item playing now and the next 30 in the queue, or why not.
public struct SpotifyState: Decodable, Equatable, Sendable {
    public var connected = false
    public var error: String?
    public var current: SpotifyItem?
    public var playing: Bool?
    public var queue: [SpotifyItem] = []
    /// A Spotify library widget is shown and the account lacks the library scopes.
    public var libraryReconnect = false

    public init() {}

    enum CodingKeys: String, CodingKey { case connected, error, current, playing, queue, libraryReconnect }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        connected = c.lenient(.connected) ?? false
        error = c.lenient(.error)
        current = c.lenient(.current)
        playing = c.lenient(.playing)
        queue = (c.lenient(.queue, [SpotifyItem?].self) ?? []).compactMap { $0 }.filter { !$0.id.isEmpty }
        libraryReconnect = c.lenient(.libraryReconnect) ?? false
    }
}

/// The lists of the Spotify library widget (`GET /api/controls/spotify/library?view=&id=&page=`).
public enum SpotifyLibraryView: Equatable, Hashable, Sendable {
    case playlists
    case liked
    /// The tracks of a playlist the agent listed (`spotify:playlist:…`).
    case playlist(id: String, name: String)

    /// Pages the agent serves: 5 × 50 playlists, 10 × 50 tracks.
    public var maxPages: Int {
        switch self {
        case .playlists: return 5
        case .liked, .playlist: return 10
        }
    }

    public func path(page: Int) -> String {
        switch self {
        case .playlists: return ServicePath.make("/api/controls/spotify/library", [("view", "playlists"), ("page", String(page))])
        case .liked: return ServicePath.make("/api/controls/spotify/library", [("view", "liked"), ("page", String(page))])
        case let .playlist(id, _):
            return ServicePath.make("/api/controls/spotify/library", [("view", "playlist"), ("id", id), ("page", String(page))])
        }
    }
}

/// One page of a library list.
public struct SpotifyLibraryPage: Decodable, Equatable, Sendable {
    public var connected = false
    public var items: [SpotifyItem] = []
    public var more = false
    /// The account must be connected again to allow playlists (the answer still says `connected`).
    public var reconnect = false
    public var error: String?
    /// A playlist whose tracks Spotify does not list (not yours): it can still be played whole.
    public var note: String?

    public init(connected: Bool = true, items: [SpotifyItem] = [], more: Bool = false, reconnect: Bool = false,
                error: String? = nil, note: String? = nil) {
        self.connected = connected
        self.items = items
        self.more = more
        self.reconnect = reconnect
        self.error = error
        self.note = note
    }

    enum CodingKeys: String, CodingKey { case connected, items, more, reconnect, error, note }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        connected = c.lenient(.connected) ?? false
        items = (c.lenient(.items, [SpotifyItem?].self) ?? []).compactMap { $0 }.filter { !$0.id.isEmpty }
        more = c.lenient(.more) ?? false
        reconnect = c.lenient(.reconnect) ?? false
        error = c.lenient(.error)
        note = c.lenient(.note)
    }
}

/// A library list loaded page by page ("Load more"), as the agent pages it. Pure state: the widget feeds it
/// answers and asks it what to read next.
public struct SpotifyLibraryList: Equatable, Sendable {
    public let view: SpotifyLibraryView
    public private(set) var items: [SpotifyItem] = []
    /// Pages loaded so far.
    public private(set) var pages = 0
    public private(set) var more = true
    public private(set) var note: String?
    /// Why the list stopped (an error or "reconnect"); the list is then empty.
    public private(set) var problem: String?
    public private(set) var needsReconnect = false

    public init(view: SpotifyLibraryView) { self.view = view }

    /// The next page to read for "Load more", or nil at the end.
    public var nextPage: Int? { problem == nil && more && pages < view.maxPages ? pages : nil }

    /// Adds the answer for `page`. Page 0 starts the list again (a reload).
    public mutating func apply(_ answer: SpotifyLibraryPage, page: Int) {
        if answer.reconnect || !answer.connected {
            items = []
            pages = 0
            more = false
            note = nil
            needsReconnect = answer.reconnect
            problem = answer.error ?? (answer.reconnect ? L("Reconnect Spotify to allow playlists") : L("Spotify is unavailable"))
            return
        }
        problem = nil
        needsReconnect = false
        if page == 0 { items = [] }
        guard page == pages || page == 0 else { return }
        var seen = Set(items.map(\.id))
        items += answer.items.filter { seen.insert($0.id).inserted }
        pages = page + 1
        more = answer.more && pages < view.maxPages
        note = answer.note
    }

    /// A read failed without an answer (no connection): the list stays, with the reason.
    public mutating func failed(_ reason: String) {
        if items.isEmpty { problem = reason }
    }
}

/// `POST /api/controls/spotify/action/{action}` (200 `{ok, error}`), sent once.
public enum SpotifyCommand: Equatable, Sendable {
    /// Plays an item of the current queue (its id must still be in the agent's last queue).
    case playQueued(id: String)
    /// Plays a playlist the library listed.
    case playPlaylist(id: String)
    /// Plays a track inside `playlist`, or a liked song with the liked songs after it.
    case playTrack(id: String, playlist: String?)
    /// Saves the item playing now to the library.
    case saveCurrent

    public var path: String {
        let base = "/api/controls/spotify/action/"
        switch self {
        case let .playQueued(id): return ServicePath.make(base + "play-queued", [("id", id)])
        case let .playPlaylist(id): return ServicePath.make(base + "play-playlist", [("id", id)])
        case let .playTrack(id, playlist): return ServicePath.make(base + "play-track", [("id", id), ("playlist", playlist)])
        case .saveCurrent: return base + "favorite"
        }
    }
}

public enum SpotifyRules {
    public static let statePath = "/api/controls/spotify/state"

    /// The cover address, only when it is Spotify's own image host (`i.scdn.co/image/<id>`, as the agent filters it).
    public static func coverURL(_ text: String?) -> URL? {
        guard let text, text.count <= 200, text.hasPrefix("https://i.scdn.co/image/") else { return nil }
        let id = text.dropFirst("https://i.scdn.co/image/".count)
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return URL(string: text)
    }

    /// How long the library widget waits before reading again after `list` stopped or loaded.
    public static func retryDelay(_ list: SpotifyLibraryList, networkError: Bool) -> TimeInterval {
        if networkError { return 10 }
        if list.needsReconnect { return 60 }
        if list.problem != nil { return 30 }
        return 600 // a good list is read again every ten minutes, inside the agent's 15-minute play window
    }
}

/// `GET /api/controls/plex/state`: the Plex Companion player's current item and the next 30.
public struct PlexState: Decodable, Equatable, Sendable {
    public var connected = false
    public var error: String?
    public var playing = false
    public var current: PlexItem?
    public var queue: [PlexItem] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case connected, error, playing, current, queue }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        connected = c.lenient(.connected) ?? false
        error = c.lenient(.error)
        playing = c.lenient(.playing) ?? false
        current = c.lenient(.current)
        queue = (c.lenient(.queue, [PlexItem?].self) ?? []).compactMap { $0 }.filter { !$0.id.isEmpty }
    }
}

/// A play-queue item (`playQueueItemID`). Plex sends no covers.
public struct PlexItem: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var artist: String

    public init(id: String, name: String, artist: String = "") {
        self.id = id
        self.name = name
        self.artist = artist
    }

    enum CodingKeys: String, CodingKey { case id, name, artist }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? ""
        artist = c.lenient(.artist) ?? ""
    }
}

/// `POST /api/controls/plex/action/{action}` (200 `{ok, error}`), sent once.
public enum PlexCommand: Equatable, Sendable {
    case playQueued(id: String)

    public var path: String {
        switch self {
        case let .playQueued(id): return ServicePath.make("/api/controls/plex/action/play-queued", [("id", id)])
        }
    }
}

public enum PlexRules {
    public static let statePath = "/api/controls/plex/state"
}

/// Which deck actions the playlist widgets show: Spotify `playlists` shows the computer's `playlist` controls,
/// `plex-playlists` its `plex-playlist` controls, each narrowed by the widget's `ids` option (S6's action groups).
public enum PlaylistWidgets {
    public static let kinds: [String: [String]] = ["playlists": ["playlist"], "plex-playlists": ["plex-playlist"]]
}
