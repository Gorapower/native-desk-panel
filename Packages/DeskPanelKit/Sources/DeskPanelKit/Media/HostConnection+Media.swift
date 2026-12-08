import Foundation

extension HostConnection {
    /// Sends one media or volume command to this host, once (never retried). Returns what changed.
    public func media(_ command: MediaCommand) async throws -> MediaCommandResult {
        let body: Data
        do {
            body = try await sendCommand(command.path)
        } catch let error as HostCommandError {
            switch error {
            case let .refused(status): throw MediaCommandError.refused(status: status, message: command.refusal(status: status))
            case .noAddress: throw MediaCommandError.noAddress
            case .noAnswer, .badAnswer: throw MediaCommandError.noAnswer
            }
        }
        if command.answersWithLevel {
            guard let level = try? JSONDecoder().decode(AudioLevel.self, from: body) else { throw MediaCommandError.noAnswer }
            let perApp: Bool
            switch command {
            case let .setVolume(_, wanted), let .volume(_, wanted): perApp = wanted && level.perApp != false
            default: perApp = false
            }
            return .level(level, perApp: perApp)
        }
        let answer = try? JSONDecoder().decode(MediaAnswer.self, from: body)
        return .media(answer?.media)
    }

    /// Reads the player now (`GET /api/media`). The agent reads its players every second only while a panel asks,
    /// so a widget that shows the song asks every few seconds while it is on screen.
    public func readMedia() async throws -> MediaSnapshot? {
        try await read(MediaAnswer.self, "/api/media").media
    }

    /// The cover of the song (`GET /api/art`), over this host's pinned session. `id` only tells covers apart: the
    /// agent always answers with the current one.
    public func albumArt(id: Int64) async throws -> Data {
        try await read("/api/art?id=\(id)")
    }

    /// The lyrics of the song playing now, for one widget (`GET /api/lyrics?widget=page/widget`). The agent looks
    /// them up only for a widget whose own "look up lyrics" option is on.
    public func lyrics(page: String, widget: String) async throws -> LyricsAnswer {
        try await read(LyricsAnswer.self, LyricsAnswer.path(page: page, widget: widget))
    }

    /// Keeps the spectrum analyzer running for a few seconds and reads the latest bands (`GET /api/spectrum`).
    public func wantSpectrum() async throws -> SpectrumAnswer {
        try await read(SpectrumAnswer.self, "/api/spectrum")
    }
}
