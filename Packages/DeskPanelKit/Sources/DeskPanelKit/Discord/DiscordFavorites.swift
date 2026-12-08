import Foundation

/// A Discord widget's favourite servers and voice channels (`favGuilds`, `favChannels` options, at most 30 each).
public struct DiscordFavoriteSet: Equatable, Sendable {
    public var guilds: [String]
    public var channels: [String]

    public init(guilds: [String] = [], channels: [String] = []) {
        self.guilds = guilds
        self.channels = channels
    }

    public init(options: JSONValue) {
        guilds = (options["favGuilds"]?.arrayValue ?? []).compactMap(\.stringValue)
        channels = (options["favChannels"]?.arrayValue ?? []).compactMap(\.stringValue)
    }

    public var isEmpty: Bool { guilds.isEmpty && channels.isEmpty }

    public func contains(_ kind: DiscordFavoriteKind, _ id: String) -> Bool {
        kind == .guild ? guilds.contains(id) : channels.contains(id)
    }

    public func setting(_ kind: DiscordFavoriteKind, _ id: String, on: Bool) -> DiscordFavoriteSet {
        var copy = self
        func apply(_ list: inout [String]) {
            list.removeAll { $0 == id }
            if on { list.append(id) }
        }
        if kind == .guild { apply(&copy.guilds) } else { apply(&copy.channels) }
        return copy
    }
}

public enum DiscordFavoriteKind: String, Sendable {
    case guild
    case channel
}

/// The answer to a favourite write.
public enum DiscordFavoriteResult: Equatable, Sendable {
    /// Saved; the computer's settings now have this version.
    case saved(version: String)
    /// 409: the settings changed on the computer since this phone read them.
    case conflict
    case refused(String)
}

/// One of the three phone-side writes (`POST /api/widget/{page}/{widget}/discord-favorite`, `DiscordFavorites.cs`):
/// star or unstar a server or voice channel the agent reported, over the settings version this phone has loaded.
public enum DiscordFavorites {
    public static let maxPerList = 30

    /// Smart Stack children (`:` in the id) and widgets without a page cannot be edited from the phone.
    public static func canEdit(widgetID: String) -> Bool { !widgetID.isEmpty && !widgetID.contains(":") }

    public static func path(page: String, widget: String, kind: DiscordFavoriteKind, id: String, on: Bool, version: String) -> String {
        ServicePath.make("/api/widget/\(DeckPath.encode(page))/\(DeckPath.encode(widget))/discord-favorite",
                         [("kind", kind.rawValue), ("id", id), ("on", on ? "true" : "false"), ("version", version)])
    }

    public static func result(status: Int, body: Data) -> DiscordFavoriteResult {
        switch status {
        case 200:
            let version = (try? JSONDecoder().decode(JSONValue.self, from: body)).flatMap { value -> String? in
                if let text = value["version"]?.stringValue { return text }
                return value["version"]?.int64Value.map(String.init)
            }
            return version.map { .saved(version: $0) } ?? .refused(L("The computer's answer could not be read."))
        case 409: return .conflict
        case 403: return .refused(ServiceError.notAllowed.message)
        default:
            return .refused(ServiceAnswer.reason(body) ?? L("The computer did not save this (HTTP \(status))."))
        }
    }

    /// Sends one write, once. A lost answer is `ServiceError.unknownOutcome` (the star may have changed).
    @MainActor
    public static func send(_ host: any ServiceHost, page: String, widget: String, kind: DiscordFavoriteKind, id: String,
                            on: Bool, version: String) async throws -> DiscordFavoriteResult {
        do {
            let (status, body) = try await host.sendCommandAnswer(path(page: page, widget: widget, kind: kind, id: id, on: on, version: version),
                                                                  timeout: AgentRequest.stateTimeout)
            return result(status: status, body: body)
        } catch let error as HostCommandError {
            throw error == .noAddress ? ServiceError.notSent : ServiceError.unknownOutcome
        }
    }
}

/// The favourites this phone saved but whose new settings it has not loaded yet. Kept until the host's config is
/// reloaded (or changes some other way); until then the next write uses the version the agent returned.
public struct DiscordFavoritesOverride: Equatable, Sendable {
    /// The settings version the phone had loaded before the write.
    public var base: String
    /// The version the agent returned.
    public var version: String
    public var set: DiscordFavoriteSet

    public init(base: String, version: String, set: DiscordFavoriteSet) {
        self.base = base
        self.version = version
        self.set = set
    }

    /// The favourites and the version to write over, given the loaded config.
    public static func effective(_ override: DiscordFavoritesOverride?, options: JSONValue,
                                 configVersion: String) -> (set: DiscordFavoriteSet, version: String) {
        if let override, configVersion == override.base {
            return (override.set, override.version)
        }
        return (DiscordFavoriteSet(options: options), configVersion)
    }
}
