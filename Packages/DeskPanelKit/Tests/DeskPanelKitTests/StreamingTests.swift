import Foundation
import XCTest
@testable import DeskPanelKit

// S10: the shared integration client (built on S6's DeckClient), Spotify and Plex. The fixtures under
// Fixtures/synthetic/{spotify,plex}/ are written from the agent 0.10.19 C# records (SpotifyControl.cs,
// SpotifyControl.Library.cs, PlexControl.cs): no Spotify or Plex account was connected to produce them.

/// An integration host that records every request and answers from a script.
@MainActor
final class FakeServiceHost: ServiceHost {
    nonisolated let id: HostID
    private(set) var posts: [String] = []
    private(set) var reads: [String] = []
    /// Answers a POST: (status, body), or a thrown `HostCommandError`.
    var answer: (String) throws -> (Int, Data) = { _ in (200, Data(#"{"ok":true}"#.utf8)) }
    var readAnswer: (String) throws -> (Int, Data) = { _ in (200, Data("{}".utf8)) }

    init(id: HostID = HostID(String(repeating: "e", count: 64))) { self.id = id }

    func sendCommand(_ path: String) async throws -> Data {
        posts.append(path)
        let (status, body) = try answer(path)
        guard status == 200 else { throw HostCommandError.refused(status: status) }
        return body
    }

    private(set) var timeouts: [TimeInterval] = []

    func sendCommandAnswer(_ path: String, timeout: TimeInterval) async throws -> (status: Int, body: Data) {
        posts.append(path)
        timeouts.append(timeout)
        let (status, body) = try answer(path)
        return (status, body)
    }

    func deckRead(_ path: String) async throws -> (status: Int, body: Data) {
        reads.append(path)
        let (status, body) = try readAnswer(path)
        return (status, body)
    }

    func serviceRead(_ path: String, timeout: TimeInterval) async throws -> (status: Int, body: Data) {
        try await deckRead(path)
    }
}

private func data(_ json: String) -> Data { Data(json.utf8) }

final class ServiceClientTests: XCTestCase {
    @MainActor
    func testDeckActionsGoThroughTheDeckClientOnceAndShowTheAgentsReason() async throws {
        let host = FakeServiceHost()
        let client = ServiceClient(host: host)
        XCTAssertEqual(client.hostID, host.id)
        XCTAssertTrue(client.deck.host === host, "the deck client is bound to the same host")
        host.answer = { _ in (200, try Fixture.data("synthetic/spotify/spotify-action-refused.json")) }
        do {
            try await client.deckAction(SpotifyCommand.playQueued(id: "spotify:track:x").path)
            XCTFail("refused")
        } catch let error as ServiceError {
            XCTAssertEqual(error, .refused("That queue item is no longer available"))
        }
        XCTAssertEqual(host.posts, ["/api/controls/spotify/action/play-queued?id=spotify%3Atrack%3Ax"])
    }

    @MainActor
    func testStatusesBecomeSentencesAnd403IsNotAllowedOnTheComputer() async throws {
        let host = FakeServiceHost()
        let client = ServiceClient(host: host)
        let cases: [(Int, Data, ServiceError)] = [
            (403, Data(), .notAllowed),
            (404, Data(), .notOffered),
            (501, data(#"{"error":"not supported"}"#), .unsupported),
            (400, try Fixture.data("synthetic/obs/obs-refused-400.json"), .refused("controlling OBS is turned off in the widget's settings")),
            (500, Data(), .status(500)),
        ]
        for (status, body, expected) in cases {
            host.answer = { _ in (status, body) }
            do {
                try await client.action(ObsCommand.toggleRecord.path)
                XCTFail("status \(status) is an error")
            } catch let error as ServiceError {
                XCTAssertEqual(error, expected)
            }
        }
        XCTAssertEqual(ServiceError.notAllowed.message, "Not allowed on the computer.")
        XCTAssertEqual(host.posts.count, cases.count, "each command was sent exactly once")

        // a 403 through the deck route (sendCommand drops the body) is also "not allowed"
        host.answer = { _ in (403, Data()) }
        do {
            try await client.deckAction(ObsCommand.deckRecord.path)
            XCTFail("403")
        } catch let error as ServiceError {
            XCTAssertEqual(error, .notAllowed)
        }
        // reads: 403 too
        host.readAnswer = { _ in (403, Data()) }
        do {
            _ = try await client.read(SpotifyRules.statePath, as: SpotifyState.self)
            XCTFail("403")
        } catch let error as ServiceError {
            XCTAssertEqual(error, .notAllowed)
        }
    }

    @MainActor
    func testSpotifyAndPlexCommandsWaitTheLongerBudgetAndAreStillSentOnce() async throws {
        let host = FakeServiceHost()
        let client = ServiceClient(host: host)
        host.answer = { _ in (200, try Fixture.data("synthetic/spotify/spotify-action-ok.json")) }
        try await client.deckAction(SpotifyCommand.saveCurrent.path, slow: true)
        XCTAssertEqual(host.timeouts, [ServiceClient.timeout])
        XCTAssertEqual(ServiceClient.timeout, 20)
        host.answer = { _ in throw HostCommandError.noAnswer }
        do {
            try await client.deckAction(PlexCommand.playQueued(id: "1").path, slow: true)
            XCTFail("no answer")
        } catch let error as ServiceError {
            XCTAssertEqual(error, .unknownOutcome)
        }
        XCTAssertEqual(host.posts.count, 2)
    }

    @MainActor
    func testALostAnswerIsNeverRetried() async throws {
        let host = FakeServiceHost()
        let client = ServiceClient(host: host)
        host.answer = { _ in throw HostCommandError.noAnswer }
        do {
            try await client.action(DiscordCommand.mute.path)
            XCTFail("no answer")
        } catch let error as ServiceError {
            XCTAssertEqual(error, .unknownOutcome)
            XCTAssertTrue(error.message.contains("may still have happened"))
        }
        do {
            try await client.deckAction(PlexCommand.playQueued(id: "1").path)
            XCTFail("no answer")
        } catch let error as ServiceError {
            XCTAssertEqual(error, .unknownOutcome)
        }
        XCTAssertEqual(host.posts.count, 2)
        host.answer = { _ in throw HostCommandError.noAddress }
        do {
            try await client.action(DiscordCommand.leave.path)
            XCTFail("no address")
        } catch let error as ServiceError {
            XCTAssertEqual(error, .notSent)
        }
    }

    @MainActor
    func testFeedsAreKeptPerHostAndPath() {
        let one = FakeServiceHost(id: HostID(String(repeating: "1", count: 64)))
        let two = FakeServiceHost(id: HostID(String(repeating: "2", count: 64)))
        let a = ServiceFeed<SpotifyState>.for(one, path: SpotifyRules.statePath)
        XCTAssertTrue(a === ServiceFeed<SpotifyState>.for(one, path: SpotifyRules.statePath))
        let b = ServiceFeed<SpotifyState>.for(two, path: SpotifyRules.statePath)
        XCTAssertFalse(a === b)
        XCTAssertEqual(b.client.hostID, two.id)
        let c = ServiceFeed<PlexState>.for(one, path: PlexRules.statePath)
        XCTAssertEqual(c.client.hostID, one.id)
    }

    @MainActor
    func testFeedReadsWhileWatchedAndAgainAfterACommand() async throws {
        let host = FakeServiceHost()
        let body = try Fixture.data("synthetic/plex/plex-state.json")
        host.readAnswer = { _ in (200, body) }
        let sleeper = ManualSleeper()
        let feed = ServiceFeed<PlexState>(client: ServiceClient(host: host), path: PlexRules.statePath,
                                          interval: { _ in 1 }, sleep: sleeper.sleep, clock: { 100 })
        let token = feed.watch()
        await waitUntil("first read") { feed.value != nil }
        XCTAssertEqual(feed.receivedAt, 100)
        XCTAssertEqual(host.reads, ["/api/controls/plex/state"])
        await waitUntil("next read is timed") { sleeper.pending == 1 }
        XCTAssertEqual(sleeper.asked.last, 1)
        feed.refresh(after: 0.6)
        await waitUntil("refresh timer") { sleeper.asked.last == 0.6 }
        sleeper.fire()
        await waitUntil("read after refresh") { feed.reads == 2 }
        feed.unwatch(token)
        XCTAssertFalse(feed.isWatched)
        let count = host.reads.count
        sleeper.fire()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(host.reads.count, count, "no reads once nobody watches")
    }

    @MainActor
    func testFeedKeepsTheLastValueAndBacksOffAfterErrors() async throws {
        let host = FakeServiceHost()
        let body = try Fixture.data("synthetic/plex/plex-state.json")
        var fail = false
        host.readAnswer = { _ in fail ? (403, Data()) : (200, body) }
        let sleeper = ManualSleeper()
        let feed = ServiceFeed<PlexState>(client: ServiceClient(host: host), path: PlexRules.statePath,
                                          interval: { _ in 2 }, sleep: sleeper.sleep)
        let token = feed.watch()
        await waitUntil("first read") { feed.value != nil }
        fail = true
        await waitUntil("timer") { sleeper.pending == 1 }
        sleeper.fire()
        await waitUntil("error") { feed.lastError != nil }
        XCTAssertEqual(feed.lastError, .notAllowed)
        XCTAssertNotNil(feed.value, "the last value stays")
        await waitUntil("backoff timer") { sleeper.pending == 1 }
        XCTAssertEqual(sleeper.asked.last, 4)
        feed.unwatch(token)
    }
}

final class SpotifyTests: XCTestCase {
    func testStateDecodesAndOnlySpotifyCoversPass() throws {
        let state = try JSONDecoder().decode(SpotifyState.self, from: Fixture.data("synthetic/spotify/spotify-state.json"))
        XCTAssertTrue(state.connected)
        XCTAssertEqual(state.playing, true)
        XCTAssertEqual(state.current?.name, "Northern Lights")
        XCTAssertEqual(state.queue.map(\.name), ["Take It Slow", "Harbour", "Episode 12"])
        XCTAssertNotNil(state.current?.coverURL)
        XCTAssertNotNil(state.queue[0].coverURL)
        XCTAssertNil(state.queue[1].coverURL, "a cover outside i.scdn.co is dropped")
        XCTAssertNil(state.queue[2].coverURL)
        XCTAssertNil(SpotifyRules.coverURL("https://i.scdn.co/image/abc?x=1"))
        XCTAssertNil(SpotifyRules.coverURL("https://i.scdn.co/image/"))
        let withNull = try JSONDecoder().decode(SpotifyState.self, from: Data(
            #"{"connected":true,"queue":[null,{"id":"spotify:track:a","name":"A","artist":"","image":null}]}"#.utf8))
        XCTAssertEqual(withNull.queue.map(\.id), ["spotify:track:a"], "a null entry costs only itself")

        let error = try JSONDecoder().decode(SpotifyState.self, from: Fixture.data("synthetic/spotify/spotify-state-error.json"))
        XCTAssertFalse(error.connected)
        XCTAssertEqual(error.error, "Connect Spotify in desktop settings")
        let idle = try JSONDecoder().decode(SpotifyState.self, from: Fixture.data("synthetic/spotify/spotify-state-idle.json"))
        XCTAssertNil(idle.current)
        XCTAssertNil(idle.playing)
        XCTAssertTrue(idle.queue.isEmpty)
    }

    func testCommandsSendOnlyIdsEncoded() {
        XCTAssertEqual(SpotifyCommand.playQueued(id: "spotify:track:abc").path,
                       "/api/controls/spotify/action/play-queued?id=spotify%3Atrack%3Aabc")
        XCTAssertEqual(SpotifyCommand.playPlaylist(id: "spotify:playlist:P").path,
                       "/api/controls/spotify/action/play-playlist?id=spotify%3Aplaylist%3AP")
        XCTAssertEqual(SpotifyCommand.playTrack(id: "spotify:track:t", playlist: "spotify:playlist:p").path,
                       "/api/controls/spotify/action/play-track?id=spotify%3Atrack%3At&playlist=spotify%3Aplaylist%3Ap")
        XCTAssertEqual(SpotifyCommand.playTrack(id: "spotify:track:t", playlist: nil).path,
                       "/api/controls/spotify/action/play-track?id=spotify%3Atrack%3At")
        XCTAssertEqual(SpotifyCommand.saveCurrent.path, "/api/controls/spotify/action/favorite")
        XCTAssertEqual(PlexCommand.playQueued(id: "10433&x=1").path, "/api/controls/plex/action/play-queued?id=10433%26x%3D1")
    }

    func testLibraryPagesAppendUpToTheAgentsCap() throws {
        var list = SpotifyLibraryList(view: .playlists)
        XCTAssertEqual(list.nextPage, 0)
        XCTAssertEqual(list.view.path(page: 0), "/api/controls/spotify/library?view=playlists&page=0")
        let first = try JSONDecoder().decode(SpotifyLibraryPage.self, from: Fixture.data("synthetic/spotify/spotify-library-playlists-0.json"))
        list.apply(first, page: 0)
        XCTAssertEqual(list.items.count, 50)
        XCTAssertEqual(list.nextPage, 1)
        let second = try JSONDecoder().decode(SpotifyLibraryPage.self, from: Fixture.data("synthetic/spotify/spotify-library-playlists-1.json"))
        list.apply(second, page: 1)
        XCTAssertEqual(list.items.count, 57, "a playlist already listed is not shown twice")
        XCTAssertNil(list.nextPage, "no more pages")
        // a stale answer for an old page is ignored; page 0 starts again
        list.apply(second, page: 1)
        XCTAssertEqual(list.items.count, 57)
        list.apply(first, page: 0)
        XCTAssertEqual(list.items.count, 50)

        // the cap: five pages of playlists even if Spotify says more
        var capped = SpotifyLibraryList(view: .playlists)
        for page in 0..<5 {
            capped.apply(SpotifyLibraryPage(items: [SpotifyItem(id: "spotify:playlist:\(page)", name: "\(page)")], more: true), page: page)
        }
        XCTAssertNil(capped.nextPage)
        XCTAssertEqual(SpotifyLibraryView.liked.maxPages, 10)
        XCTAssertEqual(SpotifyLibraryView.playlist(id: "spotify:playlist:x", name: "X").path(page: 2),
                       "/api/controls/spotify/library?view=playlist&id=spotify%3Aplaylist%3Ax&page=2")
    }

    func testLibraryNotesReconnectAndErrors() throws {
        var list = SpotifyLibraryList(view: .playlist(id: "spotify:playlist:x", name: "X"))
        list.apply(try JSONDecoder().decode(SpotifyLibraryPage.self, from: Fixture.data("synthetic/spotify/spotify-library-playlist-note.json")), page: 0)
        XCTAssertEqual(list.note, "Spotify lists the tracks only of playlists you own or collaborate on")
        XCTAssertTrue(list.items.isEmpty)
        XCTAssertNil(list.problem)

        var library = SpotifyLibraryList(view: .liked)
        library.apply(try JSONDecoder().decode(SpotifyLibraryPage.self, from: Fixture.data("synthetic/spotify/spotify-library-liked-0.json")), page: 0)
        XCTAssertEqual(library.items.count, 12)
        XCTAssertEqual(SpotifyRules.retryDelay(library, networkError: false), 600)
        library.apply(try JSONDecoder().decode(SpotifyLibraryPage.self, from: Fixture.data("synthetic/spotify/spotify-library-reconnect.json")), page: 0)
        XCTAssertTrue(library.needsReconnect)
        XCTAssertTrue(library.items.isEmpty, "the list is cleared")
        XCTAssertEqual(library.problem, "Reconnect Spotify to allow playlists")
        XCTAssertNil(library.nextPage)
        XCTAssertEqual(SpotifyRules.retryDelay(library, networkError: false), 60)
        library.apply(try JSONDecoder().decode(SpotifyLibraryPage.self, from: Fixture.data("synthetic/spotify/spotify-library-error.json")), page: 0)
        XCTAssertFalse(library.needsReconnect)
        XCTAssertEqual(library.problem, "That item is no longer available; refresh the list")
        XCTAssertEqual(SpotifyRules.retryDelay(library, networkError: false), 30)
        XCTAssertEqual(SpotifyRules.retryDelay(library, networkError: true), 10)
        library.failed("No answer")
        XCTAssertEqual(library.problem, "No answer")
    }

    func testPlexStateDecodes() throws {
        let state = try JSONDecoder().decode(PlexState.self, from: Fixture.data("synthetic/plex/plex-state.json"))
        XCTAssertTrue(state.connected)
        XCTAssertTrue(state.playing)
        XCTAssertEqual(state.current, PlexItem(id: "10432", name: "Night Drive", artist: "Fixture Ensemble"))
        XCTAssertEqual(state.queue.map(\.id), ["10433", "10434"])
        let error = try JSONDecoder().decode(PlexState.self, from: Fixture.data("synthetic/plex/plex-state-error.json"))
        XCTAssertFalse(error.connected)
        XCTAssertEqual(error.error, "Start Caldera Amp (or another Plex player) on this computer")
        let other = try JSONDecoder().decode(PlexState.self, from: Fixture.data("synthetic/plex/plex-state-other-server.json"))
        XCTAssertTrue(other.connected)
        XCTAssertEqual(other.error, "The player is playing from another Plex server")
    }

    func testPlaylistWidgetsShowTheirKindNarrowedByIds() throws {
        var snapshot = try JSONDecoder().decode(DeckSnapshot.self, from: Fixture.data("synthetic/deck/controls-state-windows.json"))
        snapshot.actions += try JSONDecoder().decode([DeckItem].self, from: Fixture.data("synthetic/spotify/deck-actions.json"))
        let spotify = DeckRules.actionItems(type: "playlists", kinds: PlaylistWidgets.kinds["playlists"]!, snapshot: snapshot,
                                            options: DeckOptions(.null))
        XCTAssertEqual(spotify.map(\.id), ["pl-focus", "pl-road"])
        let options = try JSONDecoder().decode(JSONValue.self, from: data(#"{"ids":["plex-12345","plex-12346"]}"#))
        let plex = DeckRules.actionItems(type: "plex-playlists", kinds: PlaylistWidgets.kinds["plex-playlists"]!, snapshot: snapshot,
                                         options: DeckOptions(options))
        XCTAssertEqual(plex.map(\.id), ["plex-12345", "plex-12346"])
        XCTAssertEqual(DeckRules.actionCommand(type: "plex-playlists", item: plex[0]).path,
                       "/api/controls/command/action?id=plex-12345")
    }
}

/// Answers recorded from a stock 0.10.19 agent with no integration configured (Fixtures/stock-0.10.19/integrations).
final class StockIntegrationFixtureTests: XCTestCase {
    private func load<T: Decodable>(_ name: String, _ type: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: Fixture.data("stock-0.10.19/integrations/\(name).json"))
    }

    func testOffStatesDecodeToTheirSentences() throws {
        XCTAssertEqual(ObsRules.unavailable(try load("obs-off", ObsStatus.self)),
                       "Turn on OBS in the computer's settings (General › OBS).")
        XCTAssertEqual(ObsRules.unavailable(try load("controls-obs-off", ObsDeck.self)), "Configure the OBS connection in desktop settings")
        let discord = try load("discord-off", DiscordStatus.self)
        XCTAssertFalse(discord.enabled)
        XCTAssertFalse(discord.control)
        XCTAssertEqual(DiscordRules.unavailable(discord), "Turn on Discord in the computer's settings (General › Discord).")
        XCTAssertEqual(DiscordRules.soundsMessage(try load("discord-sounds-off", DiscordSounds.self)), "Discord is off on the computer.")
        XCTAssertFalse(try load("discord-share-off", DiscordShare.self).enabled)
        XCTAssertFalse(try load("discord-chat-off", DiscordChat.self).enabled)
        let spotify = try load("spotify-state-not-connected", SpotifyState.self)
        XCTAssertFalse(spotify.connected)
        XCTAssertEqual(spotify.error, "Connect Spotify in desktop settings")
        var list = SpotifyLibraryList(view: .playlists)
        list.apply(try load("spotify-library-not-connected", SpotifyLibraryPage.self), page: 0)
        XCTAssertEqual(list.problem, "Connect Spotify in desktop settings")
        XCTAssertEqual(try load("plex-state-not-connected", PlexState.self).error, "Connect Plex in desktop settings")
    }

    @MainActor
    func testRefusalsShowTheAgentsWords() async throws {
        let host = FakeServiceHost()
        let client = ServiceClient(host: host)
        let cases: [(String, Int, String, Bool)] = [
            ("obs-record-control-off-400", 400, "controlling OBS is turned off in the widget's settings", false),
            ("controls-obs-record-control-off", 200, "Enable OBS control in the widget's desktop settings", true),
            ("discord-mute-control-off-400", 400,
             "controlling Discord is turned off in the widget's settings and in Settings › General › Discord", false),
            ("spotify-favorite-nothing-playing", 200, "No Spotify item is playing", true),
            ("plex-play-queued-not-connected", 200, "Connect Plex in desktop settings", true),
        ]
        for (name, status, reason, deck) in cases {
            let body = try Fixture.data("stock-0.10.19/integrations/\(name).json")
            host.answer = { _ in (status, body) }
            do {
                if deck { try await client.deckAction("/x") } else { try await client.action("/x") }
                XCTFail("\(name) is a refusal")
            } catch let error as ServiceError {
                XCTAssertEqual(error, .refused(reason), name)
            }
        }
        XCTAssertEqual(DiscordFavorites.result(status: 409, body: try Fixture.data("stock-0.10.19/integrations/discord-favorite-409.json")), .conflict)
        XCTAssertEqual(DiscordFavorites.result(status: 400, body: try Fixture.data("stock-0.10.19/integrations/discord-favorite-no-version-400.json")),
                       .refused("version is missing"))
        // the Wi-Fi gate's 403 has no body
        host.answer = { _ in (403, Data()) }
        do {
            try await client.action("/api/controls/plex/check")
            XCTFail("403")
        } catch let error as ServiceError {
            XCTAssertEqual(error.message, "Not allowed on the computer.")
        }
    }
}
