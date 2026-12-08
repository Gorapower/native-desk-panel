import Foundation
import XCTest
@testable import DeskPanelKit

// S10 Discord. Fixtures/synthetic/discord/ are written from the agent 0.10.19 records (DiscordMonitor*.cs,
// DiscordFavorites.cs): no Discord account was connected to produce them.

final class DiscordTests: XCTestCase {
    private func status(_ name: String = "discord") throws -> DiscordStatus {
        try JSONDecoder().decode(DiscordStatus.self, from: Fixture.data("synthetic/discord/\(name).json"))
    }

    func testStatusDecodes() throws {
        let s = try status()
        XCTAssertTrue(s.enabled)
        XCTAssertTrue(s.control)
        XCTAssertTrue(s.joinControl)
        XCTAssertTrue(s.chat)
        XCTAssertTrue(s.chatUnread)
        XCTAssertEqual(s.snapshot.user, "Robin")
        XCTAssertTrue(s.snapshot.inCall)
        XCTAssertEqual(DiscordRules.channelTitle(s.snapshot), "General")
        XCTAssertEqual(s.snapshot.members.map(\.name), ["Robin", "Alex", "Kim"])
        XCTAssertTrue(s.snapshot.members[0].speaking)
        XCTAssertEqual(s.snapshot.channels.count, 5)
        XCTAssertEqual(s.snapshot.channels[1].occupancy, 1)
        XCTAssertNil(s.snapshot.channels[2].occupancy, "zero is not shown")
        XCTAssertEqual(s.snapshot.channels[3].occupancy, 4)
        XCTAssertEqual(DiscordRules.interval(s), 0.5)
        XCTAssertNil(DiscordRules.unavailable(s))

        let idle = try status("discord-idle-no-control")
        XCTAssertFalse(idle.snapshot.inCall)
        XCTAssertFalse(idle.control)
        XCTAssertEqual(DiscordRules.interval(idle), 2)
        XCTAssertTrue(DiscordRules.pushToTalkWithoutKey(idle.snapshot))
        XCTAssertEqual(DiscordRules.unavailable(try status("discord-off")), "Turn on Discord in the computer's settings (General › Discord).")
        XCTAssertEqual(DiscordRules.unavailable(try status("discord-not-running")), "Discord is not running")
    }

    func testOlderAgentFlagsFallBack() throws {
        let s = try JSONDecoder().decode(DiscordStatus.self, from: Data(#"{"enabled":true,"control":true,"share":true,"snapshot":{"connected":true}}"#.utf8))
        XCTAssertTrue(s.joinControl, "joinControl ?? control")
        XCTAssertTrue(s.shareState, "shareState ?? share")
    }

    func testCommandPaths() {
        XCTAssertEqual(DiscordCommand.mute.path, "/api/discord/mute")
        XCTAssertEqual(DiscordCommand.deafen.path, "/api/discord/deafen")
        XCTAssertEqual(DiscordCommand.inputMode.path, "/api/discord/inputmode")
        XCTAssertEqual(DiscordCommand.leave.path, "/api/discord/leave")
        XCTAssertEqual(DiscordCommand.join(channel: "1100000000000000011").path, "/api/discord/join?channel=1100000000000000011")
        XCTAssertEqual(DiscordCommand.playSound(id: "1", guild: nil).path, "/api/discord/sound?id=1")
        XCTAssertEqual(DiscordCommand.playSound(id: "14", guild: "10").path, "/api/discord/sound?id=14&guild=10")
        XCTAssertEqual(DiscordCommand.shareApp(pid: 4312).path, "/api/discord/share/app?pid=4312")
        XCTAssertEqual(DiscordCommand.shareStop.path, "/api/discord/share/stop")
        XCTAssertEqual(DiscordCommand.chatOpen.path, "/api/discord/chat/open")
        XCTAssertEqual(DiscordCommand.chatChoose(channel: "voice").path, "/api/discord/chat/choose?channel=voice")
        XCTAssertEqual(DiscordRules.chatPath(peek: true), "/api/discord/chat?peek=true")
        XCTAssertEqual(DiscordRules.chatPath(picker: true, guild: "10"), "/api/discord/chat?picker=true&guild=10")
        XCTAssertEqual(DiscordRules.imagePath(kind: "user", id: "200000000000000001", hash: "a1b2c3"),
                       "/api/discord/img?kind=user&id=200000000000000001&hash=a1b2c3")
        XCTAssertNil(DiscordRules.imagePath(kind: "user", id: "../x", hash: "a"))
        XCTAssertNil(DiscordRules.imagePath(kind: "emoji", id: "1", hash: "a"))
        XCTAssertNil(DiscordRules.imagePath(kind: "user", id: "1", hash: "a/b"))
    }

    func testWatchListIsCheckedAndCapped() {
        let ids = (0..<14).map { "10000000000000000\($0 + 10)" }
        XCTAssertEqual(DiscordRules.watchList(ids + ["bad", ids[0]]).count, 10)
        XCTAssertEqual(DiscordRules.watchList(["123", "1000000000000000001", "1000000000000000001"]), ["1000000000000000001"])
        XCTAssertEqual(DiscordCommand.watch(guilds: ["1", "2"]).path, "/api/discord/watch?guilds=1%2C2")
    }

    func testServersFollowFavourites() throws {
        let s = try status().snapshot
        let all = DiscordRules.servers(s, favourites: DiscordFavoriteSet())
        XCTAssertEqual(all.map(\.name), ["Friends", "Big Server"])
        XCTAssertTrue(all[0].current)
        XCTAssertEqual(all[0].channels.count, 3)
        XCTAssertEqual(all[0].inVoice, 1)
        XCTAssertEqual(all[1].inVoice, 4)

        // a favourite channel: its server shows only that channel and the one you are in; other servers hide
        let fav = DiscordFavoriteSet(guilds: [], channels: ["1100000000000000011"])
        let filtered = DiscordRules.servers(s, favourites: fav)
        XCTAssertEqual(filtered.map(\.name), ["Friends"])
        XCTAssertEqual(filtered[0].channels.map(\.name), ["General", "Gaming"])
        // a favourite server shows whole
        let favServer = DiscordRules.servers(s, favourites: DiscordFavoriteSet(guilds: ["1000000000000000002"]))
        XCTAssertEqual(favServer.map(\.name), ["Friends", "Big Server"], "the current server stays")
        XCTAssertEqual(favServer[0].channels.count, 3)
        XCTAssertTrue(favServer[1].favourite)
        // editing shows everything
        XCTAssertEqual(DiscordRules.servers(s, favourites: fav, all: true)[0].channels.count, 3)
    }

    func testSoundsOrderAndMessages() throws {
        let s = try status().snapshot
        let sounds = try JSONDecoder().decode(DiscordSounds.self, from: Fixture.data("synthetic/discord/discord-sounds.json"))
        XCTAssertTrue(sounds.ready)
        XCTAssertTrue(sounds.control)
        let ordered = DiscordRules.orderedSounds(sounds.sounds, currentGuild: DiscordRules.currentGuild(s))
        XCTAssertEqual(ordered.map(\.name), ["quack", "cricket", "airhorn", "drumroll"])
        XCTAssertNil(DiscordRules.soundsMessage(sounds))
        let noCall = try JSONDecoder().decode(DiscordSounds.self, from: Fixture.data("synthetic/discord/discord-sounds-nocall.json"))
        XCTAssertEqual(DiscordRules.soundsMessage(noCall), "Join a voice channel to use the soundboard.")
        XCTAssertEqual(DiscordRules.soundRefusal(code: "refused", error: "Discord says no"), "Discord says no")
        XCTAssertEqual(DiscordRules.shareRefusal(code: "noCall", error: "x"), "Join a voice channel first.")
        XCTAssertEqual(DiscordRules.shareRefusal(code: nil, error: "odd"), "odd")
    }

    func testShareAndChatDecode() throws {
        let share = try JSONDecoder().decode(DiscordShare.self, from: Fixture.data("synthetic/discord/discord-share-apps.json"))
        XCTAssertTrue(share.ready)
        XCTAssertEqual(share.active, false)
        XCTAssertEqual(share.apps?.map(\.name), ["Firefox", "Hades II"])
        let live = try JSONDecoder().decode(DiscordShare.self, from: Fixture.data("synthetic/discord/discord-share-live.json"))
        XCTAssertEqual(live.active, true)
        XCTAssertNil(live.apps)
        XCTAssertFalse(try JSONDecoder().decode(DiscordShare.self, from: Fixture.data("synthetic/discord/discord-share-off.json")).enabled)

        let chat = try JSONDecoder().decode(DiscordChat.self, from: Fixture.data("synthetic/discord/discord-chat.json"))
        XCTAssertTrue(chat.ready)
        XCTAssertTrue(chat.voice)
        XCTAssertEqual(chat.channel?.name, "General")
        XCTAssertEqual(chat.messages.count, 3)
        XCTAssertTrue(chat.messages[1].isSelf)
        XCTAssertEqual(chat.messages[2].attachments, 1)
        XCTAssertEqual(chat.servers.map(\.unread), [false, true])
        XCTAssertTrue(DiscordRules.mentions(chat.messages[2], user: "Robin"))
        XCTAssertFalse(DiscordRules.mentions(chat.messages[0], user: "Robin"))
        XCTAssertTrue(DiscordRules.mentions(DiscordMessage(id: "1", author: "x", text: "hey @robin"), user: "Robin"))
        XCTAssertTrue(DiscordRules.mentions(DiscordMessage(id: "1", author: "x", text: "@here meeting"), user: nil))

        let quick = DiscordRules.quickMessages(chat, limit: 2, clearedThrough: nil)
        XCTAssertEqual(quick.map(\.author), ["Alex", "Robin"], "newest first")
        XCTAssertEqual(DiscordRules.quickMessages(chat, limit: 5, clearedThrough: 1_765_189_800_000).map(\.author), ["Alex"])

        let off = try JSONDecoder().decode(DiscordChat.self, from: Fixture.data("synthetic/discord/discord-chat-off.json"))
        XCTAssertFalse(off.enabled)
        let notReady = try JSONDecoder().decode(DiscordChat.self, from: Fixture.data("synthetic/discord/discord-chat-not-ready.json"))
        XCTAssertFalse(notReady.ready)
        XCTAssertEqual(notReady.error, "Discord is not running")
    }

    func testPingsParseAgeAndClear() throws {
        let s = try status().snapshot
        let now: Int64 = 1_765_190_060_000
        var cleared = DiscordPingsCleared()
        let pings = DiscordRules.pings(s, agentNow: now, cleared: cleared)
        XCTAssertEqual(pings.map(\.author), ["Alex", "Kim"], "the ping older than four hours is dropped")
        XCTAssertEqual(pings[0].channel, "general")
        XCTAssertEqual(pings[0].server, "Friends")
        XCTAssertTrue(pings[0].mention)
        XCTAssertNil(pings[1].server)
        XCTAssertFalse(pings[1].mention, "a direct message")
        XCTAssertEqual(DiscordRules.pingBadge(pings), "@1")
        XCTAssertEqual(DiscordRules.pingBadge([pings[1]]), "DM 1")
        XCTAssertNil(DiscordRules.pingBadge([]))
        cleared.clear(pings[0])
        XCTAssertEqual(DiscordRules.pings(s, agentNow: now, cleared: cleared).map(\.author), ["Kim"])
        cleared.clearAll(through: pings[0].ts)
        XCTAssertTrue(DiscordRules.pings(s, agentNow: now, cleared: cleared).isEmpty)
        XCTAssertTrue(cleared.keys.isEmpty)
        let dm = DiscordRules.ping(DiscordNotification(ts: 1, title: "Kim", body: "ping @Robin"), user: "Robin")
        XCTAssertTrue(dm.mention)
    }

    // MARK: - Favourites (a phone-side write)

    func testFavouritePathAndAnswers() throws {
        XCTAssertEqual(DiscordFavorites.path(page: "discord", widget: "dc", kind: .channel, id: "1100000000000000011", on: true,
                                             version: "639013622834500000"),
                       "/api/widget/discord/dc/discord-favorite?kind=channel&id=1100000000000000011&on=true&version=639013622834500000")
        XCTAssertEqual(DiscordFavorites.path(page: "a b", widget: "w/1", kind: .guild, id: "1", on: false, version: "7"),
                       "/api/widget/a%20b/w%2F1/discord-favorite?kind=guild&id=1&on=false&version=7")
        XCTAssertTrue(DiscordFavorites.canEdit(widgetID: "dc"))
        XCTAssertFalse(DiscordFavorites.canEdit(widgetID: "stack:dc"), "a Smart Stack child is not editable")
        XCTAssertEqual(DiscordFavorites.result(status: 200, body: try Fixture.data("synthetic/discord/discord-favorite-200.json")),
                       .saved(version: "639013622834567890"))
        XCTAssertEqual(DiscordFavorites.result(status: 409, body: try Fixture.data("synthetic/discord/discord-favorite-409.json")), .conflict)
        XCTAssertEqual(DiscordFavorites.result(status: 400, body: Data(#"{"error":"too many favourites"}"#.utf8)), .refused("too many favourites"))
        XCTAssertEqual(DiscordFavorites.result(status: 403, body: Data()), .refused("Not allowed on the computer."))
    }

    func testFavouritesFromOptionsAndTheOverrideUntilTheConfigReloads() throws {
        let options = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"favGuilds":["1"],"favChannels":["11"]}"#.utf8))
        let base = DiscordFavoriteSet(options: options)
        XCTAssertEqual(base, DiscordFavoriteSet(guilds: ["1"], channels: ["11"]))
        let starred = base.setting(.channel, "12", on: true)
        XCTAssertEqual(starred.channels, ["11", "12"])
        XCTAssertEqual(starred.setting(.channel, "11", on: false).channels, ["12"])
        XCTAssertEqual(starred.setting(.channel, "12", on: true).channels, ["11", "12"], "starring twice keeps one")

        let override = DiscordFavoritesOverride(base: "100", version: "101", set: starred)
        let before = DiscordFavoritesOverride.effective(override, options: options, configVersion: "100")
        XCTAssertEqual(before.set, starred, "until the config reloads, the saved favourites show")
        XCTAssertEqual(before.version, "101", "and the next write goes over the returned version")
        let after = DiscordFavoritesOverride.effective(override, options: options, configVersion: "101")
        XCTAssertEqual(after.set, base, "once reloaded, the computer's options rule")
        XCTAssertEqual(after.version, "101")
        XCTAssertEqual(DiscordFavoritesOverride.effective(nil, options: options, configVersion: "5").version, "5")
    }

    @MainActor
    func testFavouriteWriteIsSentOnceAndConflictIsReported() async throws {
        let host = FakeServiceHost()
        host.answer = { _ in (409, try Fixture.data("synthetic/discord/discord-favorite-409.json")) }
        let result = try await DiscordFavorites.send(host, page: "discord", widget: "dc", kind: .guild, id: "1000000000000000002",
                                                     on: true, version: "1")
        XCTAssertEqual(result, .conflict)
        host.answer = { _ in throw HostCommandError.noAnswer }
        do {
            _ = try await DiscordFavorites.send(host, page: "discord", widget: "dc", kind: .guild, id: "1", on: true, version: "1")
            XCTFail("no answer")
        } catch let error as ServiceError {
            XCTAssertEqual(error, .unknownOutcome)
        }
        XCTAssertEqual(host.posts.count, 2)
    }

    @MainActor
    func testDiscordActionRefusalShowsTheReasonAndShareCode() async throws {
        let host = FakeServiceHost()
        let client = ServiceClient(host: host)
        host.answer = { _ in (400, try Fixture.data("synthetic/discord/discord-share-refused-400.json")) }
        do {
            try await client.action(DiscordCommand.sharePick.path)
            XCTFail("refused")
        } catch let error as ServiceError {
            XCTAssertEqual(error, .coded(code: "noCall", error: "not in a call"))
        }
        XCTAssertEqual(ServiceAnswer.code(try Fixture.data("synthetic/discord/discord-share-refused-400.json")), "noCall")
    }
}
