import Foundation

/// `MediaSnapshot` on the agent (`Models.cs`): the player Now playing shows. Positions and lengths in milliseconds.
/// Every field may be missing (older agents, Linux players without a timeline); `players` and `playerIndex` arrived
/// in 0.10.14 and are 0 where the agent cannot switch players (Linux and macOS).
public struct MediaSnapshot: Decodable, Equatable, Sendable {
    /// The player's display name ("Spotify", "Chrome", "Internet Radio").
    public var app: String
    public var title: String
    public var artist: String
    public var album: String
    public var playing: Bool
    public var posMs: Int64
    /// 0 when the player gives no length (a live stream, Firefox's own MPRIS player).
    public var durMs: Int64
    /// The cover's id for `GET /api/art?id=`; 0 when there is none.
    public var artId: Int64
    public var canSeek: Bool
    public var playbackRate: Double
    /// How many players have a media session, and which of them this is.
    public var players: Int
    public var playerIndex: Int
    /// How old `posMs` was when the agent sent it.
    public var ageMs: Int64

    public init(app: String = "", title: String = "", artist: String = "", album: String = "", playing: Bool = false,
                posMs: Int64 = 0, durMs: Int64 = 0, artId: Int64 = 0, canSeek: Bool = false, playbackRate: Double = 1,
                players: Int = 0, playerIndex: Int = 0, ageMs: Int64 = 0) {
        self.app = app
        self.title = title
        self.artist = artist
        self.album = album
        self.playing = playing
        self.posMs = posMs
        self.durMs = durMs
        self.artId = artId
        self.canSeek = canSeek
        self.playbackRate = playbackRate
        self.players = players
        self.playerIndex = playerIndex
        self.ageMs = ageMs
    }

    enum CodingKeys: String, CodingKey {
        case app, title, artist, album, playing, posMs, durMs, artId, canSeek, playbackRate, players, playerIndex, ageMs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String { ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil) ?? "" }
        func whole(_ key: CodingKeys) -> Int64 {
            guard let v = (try? c.decodeIfPresent(JSONValue.self, forKey: key)) ?? nil, let n = v.doubleValue,
                  n.isFinite else { return 0 }
            return Int64(max(-9e15, min(9e15, n.rounded())))
        }
        app = text(.app)
        title = text(.title)
        artist = text(.artist)
        album = text(.album)
        playing = ((try? c.decodeIfPresent(Bool.self, forKey: .playing)) ?? nil) ?? false
        posMs = max(0, whole(.posMs))
        durMs = max(0, whole(.durMs))
        artId = whole(.artId)
        canSeek = ((try? c.decodeIfPresent(Bool.self, forKey: .canSeek)) ?? nil) ?? false
        playbackRate = ((try? c.decodeIfPresent(Double.self, forKey: .playbackRate)) ?? nil) ?? 1
        players = Int(max(0, whole(.players)))
        playerIndex = Int(max(0, whole(.playerIndex)))
        ageMs = whole(.ageMs)
    }

    /// The speed the position moves at; 1 for a missing, zero or broken rate.
    public var rate: Double { playbackRate.isFinite && playbackRate > 0 ? playbackRate : 1 }

    /// The player reports a length, so the position can be shown, followed and moved.
    public var hasLength: Bool { durMs > 0 }

    /// The agent's own radio player: no length, shown as live.
    public var isRadio: Bool { app == "Internet Radio" }

    /// A live stream: a radio without a length.
    public var isLive: Bool { isRadio && !hasLength }

    /// The position bar may be moved.
    public var seekable: Bool { canSeek && hasLength }

    /// The line under the title: artist and album, whichever are known.
    public var subtitle: String {
        [artist, album].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Identifies the song: a position or a seek meant for one song must not apply to the next.
    public var trackKey: String { [app, title, String(durMs)].joined(separator: "\n") }

    /// The lyrics lookup's key (the agent looks up by title, artist, album and length): empty without a title.
    public var lyricsKey: String {
        title.isEmpty ? "" : [app, title, artist, album, String(durMs)].joined(separator: "\n")
    }
}

/// `AudioSnapshot` (`/api/volume`, `state.audio`) or the playing app's own volume (`/api/media/volume`,
/// `state.mediaAudio`). `perApp` is only in the answer of `/api/media/volume`: false when the app had no mixer session
/// of its own and the agent changed the master volume instead.
public struct AudioLevel: Decodable, Equatable, Sendable {
    /// 0…100.
    public var volume: Int
    public var muted: Bool
    /// False when the computer cannot change its volume (no audio backend).
    public var canControl: Bool
    public var perApp: Bool?

    public init(volume: Int, muted: Bool = false, canControl: Bool = true, perApp: Bool? = nil) {
        self.volume = volume
        self.muted = muted
        self.canControl = canControl
        self.perApp = perApp
    }

    enum CodingKeys: String, CodingKey { case volume, muted, canControl, perApp }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decode(Double.self, forKey: .volume)
        volume = Int(max(0, min(100, raw.isFinite ? raw.rounded() : 0)))
        muted = ((try? c.decodeIfPresent(Bool.self, forKey: .muted)) ?? nil) ?? false
        canControl = ((try? c.decodeIfPresent(Bool.self, forKey: .canControl)) ?? nil) ?? true
        perApp = (try? c.decodeIfPresent(Bool.self, forKey: .perApp)) ?? nil
    }
}

/// The media fields of `GET /api/state`: `media` (null while nothing plays or the players are not read), `audio`
/// (the master volume; null without an audio backend) and `mediaAudio` (the playing app's own volume, where the agent
/// finds its mixer session: Windows, and Linux from 0.10.15).
public struct MediaReadings: Decodable, Equatable, Sendable {
    public var media: MediaSnapshot?
    public var audio: AudioLevel?
    public var mediaAudio: AudioLevel?

    public init(media: MediaSnapshot? = nil, audio: AudioLevel? = nil, mediaAudio: AudioLevel? = nil) {
        self.media = media
        self.audio = audio
        self.mediaAudio = mediaAudio
    }

    enum CodingKeys: String, CodingKey { case media, audio, mediaAudio }

    /// Each field on its own: one the app cannot read is left out without costing the others.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        media = (try? c.decodeIfPresent(MediaSnapshot.self, forKey: .media)) ?? nil
        audio = (try? c.decodeIfPresent(AudioLevel.self, forKey: .audio)) ?? nil
        mediaAudio = (try? c.decodeIfPresent(AudioLevel.self, forKey: .mediaAudio)) ?? nil
    }

    /// The level a volume control shows: with `perApp` (a Now playing widget whose `volume` option is on) the playing
    /// app's own volume where the agent reports one, else the master volume.
    public func level(perApp: Bool) -> AudioLevel? {
        perApp ? (mediaAudio ?? audio) : audio
    }
}

/// `{"media": …}`: the answer of `GET /api/media`, and with `ok` of `POST /api/media/{action}` and `/api/media/select`.
public struct MediaAnswer: Decodable, Equatable, Sendable {
    public var ok: Bool?
    public var media: MediaSnapshot?

    enum CodingKeys: String, CodingKey { case ok, media }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? nil
        media = (try? c.decodeIfPresent(MediaSnapshot.self, forKey: .media)) ?? nil
    }
}
