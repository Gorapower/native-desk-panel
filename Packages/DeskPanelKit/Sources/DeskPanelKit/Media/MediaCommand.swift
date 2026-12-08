import Foundation

/// One media or volume command for one host. Each is a single `POST`, sent once and never repeated.
public enum MediaCommand: Equatable, Sendable {
    case playPause
    case next
    case previous
    /// Moves the position, ms.
    case seek(ms: Int64)
    /// Shows the next (`1`) or previous (`-1`) player (Windows; needs a Now playing widget with `volume` on).
    case selectPlayer(step: Int)
    /// Sets the volume, 0…100. `perApp`: the playing app's own volume (`/api/media/volume`), else the master volume.
    case setVolume(level: Int, perApp: Bool)
    /// Mutes or unmutes, or steps the volume by 5.
    case volume(VolumeOp, perApp: Bool)

    public enum VolumeOp: String, Sendable {
        case mute, up, down
    }

    public var path: String {
        switch self {
        case .playPause: return "/api/media/playpause"
        case .next: return "/api/media/next"
        case .previous: return "/api/media/prev"
        case let .seek(ms): return "/api/media/seek?ms=\(max(0, ms))"
        case let .selectPlayer(step): return "/api/media/select?step=\(step < 0 ? -1 : 1)"
        case let .setVolume(level, perApp):
            return (perApp ? "/api/media/volume" : "/api/volume") + "?level=\(max(0, min(100, level)))"
        case let .volume(op, perApp):
            return (perApp ? "/api/media/volume" : "/api/volume") + "?op=\(op.rawValue)"
        }
    }

    /// Commands whose answer is a volume (`AudioLevel`) rather than `{"ok":true,"media":…}`.
    public var answersWithLevel: Bool {
        switch self {
        case .setVolume, .volume: return true
        default: return false
        }
    }

    /// What a refusal means, in words for the widget.
    func refusal(status: Int) -> String {
        switch (self, status) {
        case (.selectPlayer, 404), (.setVolume(_, true), 404), (.volume(_, true), 404):
            return L("Turn on \"Control the player\" for this widget on the computer")
        case (.selectPlayer, 400): return L("This computer cannot switch players")
        case (.setVolume(_, true), 500), (.volume(_, true), 500): return L("The playing app's volume could not be changed")
        case (.seek, 400): return L("The player did not move")
        case (.setVolume, 400), (.volume, 400): return L("The computer's volume could not be changed")
        case (_, 400): return L("The player did not respond")
        default: return L("The computer refused (\(status))")
        }
    }
}

/// What a media command changed, to show until the next state arrives.
public enum MediaCommandResult: Equatable, Sendable {
    /// The player after the command (`nil`: nothing plays now).
    case media(MediaSnapshot?)
    /// The volume after the command. `perApp` is false when the agent fell back to the master volume.
    case level(AudioLevel, perApp: Bool)
}

/// Why a media command did not happen.
public enum MediaCommandError: Error, Equatable, Sendable {
    case refused(status: Int, message: String)
    /// No answer: it may or may not have happened, and it is not sent again.
    case noAnswer
    case noAddress

    public var message: String {
        switch self {
        case let .refused(_, message): return message
        case .noAnswer: return L("The computer did not answer. It is not sent again.")
        case .noAddress: return L("No address is stored for this computer.")
        }
    }
}

/// Rules shared by the media widgets.
public enum MediaRules {
    /// Players may be switched: the widget controls the player (`volume` on) and the agent reports more than one.
    public static func canSwitchPlayers(_ media: MediaSnapshot?, perApp: Bool) -> Bool {
        perApp && (media?.players ?? 0) > 1
    }

    /// "2 / 3": the player shown among the players.
    public static func playerCounter(_ media: MediaSnapshot) -> String {
        "\(min(media.playerIndex, max(0, media.players - 1)) + 1) / \(media.players)"
    }

    /// The step a sideways swipe asks for: left shows the next player, right the previous; nil for a short or mostly
    /// vertical drag.
    public static func swipeStep(dx: Double, dy: Double) -> Int? {
        guard abs(dx) > 40, abs(dx) > abs(dy) * 1.5 else { return nil }
        return dx < 0 ? 1 : -1
    }
}

/// The Now playing widget's options.
public struct MediaOptions: Equatable, Sendable {
    /// `volume`: the volume row controls the playing app's own volume and players may be switched (off: the master
    /// volume). The agent allows `/api/media/volume` and `/api/media/select` only while such a widget exists.
    public var perApp: Bool
    /// `align: center`.
    public var centered: Bool

    public init(_ options: JSONValue) {
        perApp = options["volume"]?.boolValue == true
        centered = options["align"]?.stringValue == "center"
    }
}

/// How often the widgets read what plays.
public enum MediaPolling {
    /// `GET /api/media` while a Now playing or Synced lyrics widget is on screen: the agent reads its players every
    /// second only while a panel asks (on macOS each reading starts a process).
    public static let mediaInterval: TimeInterval = 4
    /// `GET /api/spectrum` while the stream brings the bands: it only keeps the analyzer running.
    public static let spectrumKeepAlive: TimeInterval = 2
    /// `GET /api/spectrum` without the stream: the bands come from these reads.
    public static let spectrumPoll: TimeInterval = 0.1
    /// Bands older than this count as silence.
    public static let spectrumStale: TimeInterval = 0.6
}
