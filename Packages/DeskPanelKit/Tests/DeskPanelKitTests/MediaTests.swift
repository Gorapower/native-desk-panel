import XCTest
@testable import DeskPanelKit

/// S5: what plays, from Windows, Linux and macOS state payloads; the position counted between samples; lyrics that
/// follow it; spectrum bars.
final class MediaDecodingTests: XCTestCase {
    func testWindowsStateCarriesPlayersAndAppVolume() throws {
        let state = try AgentStateDecoder.decode(Fixture.data("synthetic/media/state-windows.json"))
        let media = try XCTUnwrap(state.playback.media)
        XCTAssertEqual(media.app, "Spotify")
        XCTAssertEqual(media.subtitle, "The Fixture Band · Synthetic Tides")
        XCTAssertEqual(media.players, 2)
        XCTAssertEqual(media.playerIndex, 0)
        XCTAssertTrue(media.seekable)
        XCTAssertEqual(media.ageMs, 420)
        XCTAssertEqual(state.playback.audio, AudioLevel(volume: 40))
        XCTAssertEqual(state.playback.level(perApp: false)?.volume, 40, "the master volume unless the widget opts in")
        XCTAssertEqual(state.playback.level(perApp: true)?.volume, 72, "the app's own volume when it opts in")
        XCTAssertTrue(MediaRules.canSwitchPlayers(media, perApp: true))
        XCTAssertFalse(MediaRules.canSwitchPlayers(media, perApp: false), "switching needs the widget's opt-in")
        XCTAssertEqual(MediaRules.playerCounter(media), "1 / 2")
    }

    func testLinuxStreamWithoutLengthAndMutedMaster() throws {
        let state = try AgentStateDecoder.decode(Fixture.data("synthetic/media/state-linux.json"))
        let media = try XCTUnwrap(state.playback.media)
        XCTAssertFalse(media.hasLength)
        XCTAssertFalse(media.seekable, "no length: the bar cannot be moved")
        XCTAssertEqual(media.players, 0)
        XCTAssertFalse(MediaRules.canSwitchPlayers(media, perApp: true), "Linux reports no player list")
        XCTAssertEqual(state.playback.audio?.muted, true)
        XCTAssertEqual(state.playback.level(perApp: true)?.volume, 30, "Linux 0.10.15 has per-app volume")
    }

    func testMacOSHasNoAppVolumeSoTheRowFallsBackToMaster() throws {
        let state = try AgentStateDecoder.decode(Fixture.data("synthetic/media/state-macos.json"))
        XCTAssertEqual(state.playback.media?.playing, false)
        XCTAssertNil(state.playback.mediaAudio)
        XCTAssertEqual(state.playback.level(perApp: true)?.volume, 25)
        XCTAssertFalse(MediaRules.canSwitchPlayers(state.playback.media, perApp: true))
    }

    func testNothingPlayingAndNoAudioBackend() throws {
        let state = try AgentStateDecoder.decode(Fixture.data("synthetic/media/state-linux-no-audio.json"))
        XCTAssertNil(state.playback.media)
        XCTAssertNil(state.playback.level(perApp: false))
        let stock = try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/state-200.json"))
        XCTAssertNil(stock.playback.media, "the stock agent with no player")
        XCTAssertNotNil(stock.pc, "the media fields cost nothing else")
    }

    func testStockLinuxAgentAnswers() throws {
        // recorded from an isolated stock 0.10.19 Linux agent with no player and its levels switch off
        let media = try JSONDecoder().decode(MediaAnswer.self, from: Fixture.data("stock-0.10.19/media/media-none-linux.json"))
        XCTAssertNil(media.media)
        let spectrum = try JSONDecoder().decode(SpectrumAnswer.self, from: Fixture.data("stock-0.10.19/media/spectrum-linux-levels-off.json"))
        XCTAssertTrue(spectrum.shown)
        XCTAssertFalse(spectrum.active)
        XCTAssertEqual(spectrum.fps, 30)
        XCTAssertEqual(spectrum.waitingNote, "This computer cannot read its audio levels")
        let lyrics = try JSONDecoder().decode(LyricsAnswer.self, from: Fixture.data("stock-0.10.19/media/lyrics-off.json"))
        XCTAssertEqual(LyricsDisplay.make(hasTrack: true, answer: lyrics, hasPosition: true, showPlain: true), .off)
    }

    func testBadMediaFieldsDoNotCostTheState() throws {
        let json = #"{"ts":1,"pc":{"cpu":5},"media":{"title":7,"playing":"yes","posMs":"x","durMs":1e30,"playbackRate":0},"audio":{"volume":140},"mediaAudio":"broken"}"#
        let state = try AgentStateDecoder.decode(Data(json.utf8))
        XCTAssertEqual(state.pc?.cpu, 5)
        let media = try XCTUnwrap(state.playback.media)
        XCTAssertEqual(media.title, "")
        XCTAssertFalse(media.playing)
        XCTAssertEqual(media.posMs, 0)
        XCTAssertEqual(media.rate, 1, "a zero rate counts as normal speed")
        XCTAssertEqual(state.playback.audio?.volume, 100, "clamped")
        XCTAssertNil(state.playback.mediaAudio)
    }

    func testAnswers() throws {
        XCTAssertEqual(try JSONDecoder().decode(MediaAnswer.self, from: Fixture.data("synthetic/media/media-windows.json")).media?.artId, 7)
        XCTAssertNil(try JSONDecoder().decode(MediaAnswer.self, from: Fixture.data("synthetic/media/media-none.json")).media)
        let fallback = try JSONDecoder().decode(AudioLevel.self, from: Fixture.data("synthetic/media/volume-app-fallback.json"))
        XCTAssertEqual(fallback.perApp, false)
    }
}

final class MediaPlayheadTests: XCTestCase {
    private func song(pos: Int64, playing: Bool = true, age: Int64 = 0, title: String = "A", dur: Int64 = 200_000,
                      rate: Double = 1) -> MediaSnapshot {
        MediaSnapshot(app: "Spotify", title: title, playing: playing, posMs: pos, durMs: dur, canSeek: true,
                      playbackRate: rate, ageMs: age)
    }

    func testCountsOnFromWhenTheSampleWasTrue() {
        let head = MediaPlayhead(song(pos: 61_000, age: 500), arrivedAt: 100)
        XCTAssertEqual(head.positionMs(at: 100), 61_500, accuracy: 0.1, "the sample's age is counted in")
        XCTAssertEqual(head.positionMs(at: 102), 63_500, accuracy: 0.1)
        XCTAssertEqual(head.positionMs(at: 1000), 200_000, "never past the end")
        let capped = MediaPlayhead(song(pos: 0, age: 60_000), arrivedAt: 100)
        XCTAssertEqual(capped.positionMs(at: 100), 5000, accuracy: 0.1, "a bogus age cannot jump it")
        let paused = MediaPlayhead(song(pos: 10_000, playing: false), arrivedAt: 100)
        XCTAssertEqual(paused.positionMs(at: 130), 10_000)
        let fast = MediaPlayhead(song(pos: 0, rate: 2), arrivedAt: 0)
        XCTAssertEqual(fast.positionMs(at: 1), 2000, accuracy: 0.1)
    }

    func testSmallDifferencesKeepCountingAndMediumOnesEase() {
        let first = MediaPlayhead(song(pos: 10_000), arrivedAt: 0)
        // one second later, a sample 200 ms off: the bar keeps its own count
        let kept = MediaPlayhead.next(after: first, reading: song(pos: 11_200), at: 1)!
        XCTAssertEqual(kept.positionMs(at: 1), 11_000, accuracy: 0.1)
        // 1 s off: it moves 30 % of the way
        let eased = MediaPlayhead.next(after: kept, reading: song(pos: 13_000), at: 2)!
        XCTAssertEqual(eased.positionMs(at: 2), 12_000 + 300, accuracy: 0.1)
        // 5 s off (a seek on the computer): it snaps
        let snapped = MediaPlayhead.next(after: eased, reading: song(pos: 40_000), at: 3)!
        XCTAssertEqual(snapped.positionMs(at: 3), 40_000, accuracy: 0.1)
        // another song: taken as is
        let other = MediaPlayhead.next(after: snapped, reading: song(pos: 1_000, title: "B"), at: 4)!
        XCTAssertEqual(other.positionMs(at: 4), 1_000, accuracy: 0.1)
        XCTAssertNil(MediaPlayhead.next(after: other, reading: nil, at: 5))
    }

    func testSeekIsHeldUntilTheAgentCatchesUp() {
        var head = MediaPlayhead(song(pos: 10_000), arrivedAt: 0)
        head.seek(toMs: 120_000, at: 1)
        XCTAssertEqual(head.positionMs(at: 1), 120_000, accuracy: 0.1)
        // the agent's next sample still has the old position: the chosen one stays
        let held = MediaPlayhead.next(after: head, reading: song(pos: 11_000), at: 1.5)!
        XCTAssertEqual(held.positionMs(at: 1.5), 120_500, accuracy: 0.1)
        // a sample that agrees ends the hold
        let agreed = MediaPlayhead.next(after: held, reading: song(pos: 121_000), at: 2)!
        XCTAssertEqual(agreed.positionMs(at: 2), 121_000, accuracy: 300)
        // the hold runs out after 2.5 s even if the agent never agrees
        var stuck = MediaPlayhead(song(pos: 10_000), arrivedAt: 0)
        stuck.seek(toMs: 120_000, at: 0)
        let after = MediaPlayhead.next(after: stuck, reading: song(pos: 13_000), at: 3)!
        XCTAssertEqual(after.positionMs(at: 3), 13_000, accuracy: 0.1)
        // seeks stay within the song
        var clamp = MediaPlayhead(song(pos: 0), arrivedAt: 0)
        clamp.seek(toMs: 999_999, at: 0)
        XCTAssertEqual(clamp.positionMs(at: 0), 200_000)
    }

    func testPlayPauseIsShownAtOnce() {
        var head = MediaPlayhead(song(pos: 10_000), arrivedAt: 0)
        head.togglePlaying(at: 2)
        XCTAssertFalse(head.media.playing)
        XCTAssertEqual(head.positionMs(at: 10), 12_000, accuracy: 0.1, "paused where it was")
    }

    func testTimesAndBarTargets() {
        XCTAssertEqual(MediaTime.text(ms: 61_999), "1:01")
        XCTAssertEqual(MediaTime.text(ms: 3_725_000), "1:02:05")
        XCTAssertEqual(MediaTime.text(ms: -5), "0:00")
        XCTAssertEqual(MediaTime.seekTarget(fraction: 0.5, durationMs: 200_001), 100_001, "whole milliseconds")
        XCTAssertEqual(MediaTime.seekTarget(fraction: 1.4, durationMs: 1000), 1000)
        XCTAssertEqual(MediaTime.seekTarget(fraction: 0.3, durationMs: 0), 0)
        XCTAssertEqual(MediaRules.swipeStep(dx: -60, dy: 5), 1, "left: next player")
        XCTAssertEqual(MediaRules.swipeStep(dx: 60, dy: 5), -1)
        XCTAssertNil(MediaRules.swipeStep(dx: 30, dy: 0), "too short")
        XCTAssertNil(MediaRules.swipeStep(dx: 60, dy: 50), "mostly vertical: the page's")
    }
}

final class LyricsTests: XCTestCase {
    private func answer(_ name: String) throws -> LyricsAnswer {
        try JSONDecoder().decode(LyricsAnswer.self, from: Fixture.data("synthetic/media/\(name).json"))
    }

    func testParsesTimedLinesInOrder() throws {
        let lines = LRC.parse(try XCTUnwrap(answer("lyrics-synced").synced))
        XCTAssertEqual(lines.first, LyricLine(ms: 0, text: ""), "a music gap keeps its place")
        XCTAssertEqual(lines.count, 8, "the [ar:] tag is not a line; the chorus is there twice")
        XCTAssertEqual(lines.filter { $0.text == "The chorus comes twice" }.map(\.ms), [25_000, 70_000])
        XCTAssertEqual(lines.map(\.ms), lines.map(\.ms).sorted())
        XCTAssertEqual(LRC.parse("[1:02:50]x\n[01:02.5]y\nno time\n[aa:bb]z"), [
            LyricLine(ms: 62_500, text: "x"), LyricLine(ms: 62_500, text: "y"),
        ])
        XCTAssertEqual(LRC.parse("[00:01.123]a\r\n[00:02]b").map(\.ms), [1123, 2000])
    }

    func testTheLitLineFollowsThePosition() throws {
        let lines = LRC.parse(try XCTUnwrap(answer("lyrics-synced").synced))
        let options = LyricsOptions(.object(["offset": .number(400), "playerOffsets": .array([
            .string("Apple Music=1000"), .string("Spotify="), .string("=5"), .string("VLC=-9000"),
        ])]))
        XCTAssertEqual(options.offset(for: "Spotify"), 400, "an empty value is skipped, not read as 0")
        XCTAssertEqual(options.offset(for: " apple music "), 1000)
        XCTAssertEqual(options.offset(for: "vlc"), -5000, "clamped")
        var head = MediaPlayhead(MediaSnapshot(app: "Spotify", title: "Harbour Lights", playing: true, posMs: 12_000,
                                               durMs: 200_000, canSeek: true), arrivedAt: 0)
        func lit(_ t: TimeInterval) -> String? {
            LRC.index(lines, at: head.positionMs(at: t) + Double(options.offset(for: head.media.app))).map { lines[$0].text }
        }
        XCTAssertEqual(lit(0), "First line of the song", "12.0 s + 0.4 s offset reaches 12.4 s")
        XCTAssertEqual(lit(6.6), "Second line here")
        XCTAssertEqual(lit(13), "The chorus comes twice")
        head.seek(toMs: 65_100, at: 20)
        XCTAssertEqual(lit(20), "Bridge line", "a seek moves the lit line at once")
        XCTAssertEqual(lit(25), "The chorus comes twice", "the second chorus")
        XCTAssertNil(LRC.index(lines, at: -1))
        // a tap on a line seeks to its time minus the offset
        let bridge = lines.first { $0.text == "Bridge line" }!
        XCTAssertEqual(LyricsDisplay.seekTarget(bridge, offset: 400, durationMs: 200_000), 64_600)
        XCTAssertEqual(LyricsDisplay.seekTarget(lines[0], offset: 400, durationMs: 200_000), 0)
    }

    func testWhatTheWidgetShows() throws {
        XCTAssertEqual(LyricsDisplay.make(hasTrack: false, answer: nil, hasPosition: true, showPlain: true), .idle)
        XCTAssertEqual(LyricsDisplay.make(hasTrack: true, answer: nil, hasPosition: true, showPlain: true), .loading)
        if case let .timed(lines) = LyricsDisplay.make(hasTrack: true, answer: try answer("lyrics-synced"), hasPosition: true, showPlain: true) {
            XCTAssertEqual(lines.count, 8)
        } else { XCTFail("timed lyrics") }
        if case let .page(words, note) = LyricsDisplay.make(hasTrack: true, answer: try answer("lyrics-synced"), hasPosition: false, showPlain: true) {
            XCTAssertEqual(note, .noPosition)
            XCTAssertEqual(words[1], "First line of the song")
        } else { XCTFail("a page without a position") }
        XCTAssertEqual(LyricsDisplay.make(hasTrack: true, answer: try answer("lyrics-plain"), hasPosition: true, showPlain: true),
                       .page(["Plain line one", "Plain line two", "", "Plain line four"], note: .plain))
        XCTAssertEqual(LyricsDisplay.make(hasTrack: true, answer: try answer("lyrics-plain"), hasPosition: true, showPlain: false),
                       .notFound, "plain lyrics turned off")
        XCTAssertEqual(LyricsDisplay.make(hasTrack: true, answer: try answer("lyrics-instrumental"), hasPosition: true, showPlain: true), .instrumental)
        XCTAssertEqual(LyricsDisplay.make(hasTrack: true, answer: try answer("lyrics-notfound"), hasPosition: true, showPlain: true), .notFound)
        XCTAssertEqual(LyricsDisplay.make(hasTrack: true, answer: try answer("lyrics-off"), hasPosition: true, showPlain: true), .off)
        XCTAssertEqual(LyricsDisplay.make(hasTrack: true, answer: try answer("lyrics-error"), hasPosition: true, showPlain: true), .error)
        XCTAssertEqual(LyricsDisplay.make(hasTrack: true, answer: LyricsAnswer(status: "newer"), hasPosition: true, showPlain: true), .error)
        XCTAssertNotNil(LyricsDisplay.off.message)
    }

    func testOptionsAndPath() {
        let defaults = LyricsOptions(.object([:]))
        XCTAssertFalse(defaults.lookup, "off unless turned on")
        XCTAssertTrue(defaults.plain)
        XCTAssertEqual(defaults.offset, 0)
        XCTAssertEqual(LyricsOptions(.object(["offset": .string("-250")])).offset, -250)
        XCTAssertEqual(LyricsAnswer.path(page: "music", widget: "ly 1"), "/api/lyrics?widget=music%2Fly%201")
    }

    func testSongKeys() {
        let a = MediaSnapshot(app: "Spotify", title: "A", artist: "X", durMs: 1000)
        var b = a
        b.posMs = 500
        XCTAssertEqual(a.lyricsKey, b.lyricsKey, "a new position is the same song")
        b.title = "B"
        XCTAssertNotEqual(a.trackKey, b.trackKey)
        XCTAssertEqual(MediaSnapshot(app: "x").lyricsKey, "", "nothing to look up without a title")
    }
}

final class SpectrumTests: XCTestCase {
    func testAnswersAndHints() throws {
        let windows = try JSONDecoder().decode(SpectrumAnswer.self, from: Fixture.data("synthetic/media/spectrum-windows.json"))
        XCTAssertEqual(windows.bands?.count, 48)
        let mac = try JSONDecoder().decode(SpectrumAnswer.self, from: Fixture.data("synthetic/media/spectrum-macos.json"))
        XCTAssertNil(mac.bands)
        XCTAssertEqual(mac.waitingNote, "This computer cannot read its audio levels")
        let unshown = try JSONDecoder().decode(SpectrumAnswer.self, from: Fixture.data("synthetic/media/spectrum-unshown.json"))
        XCTAssertEqual(unshown.waitingNote, "Save this page on the computer to start the analyzer")
    }

    func testBandsMergeIntoBars() {
        XCTAssertEqual(SpectrumMeter.merge([10, 20, 30, 40], into: 2), [20, 40], "the loudest band per bar")
        XCTAssertEqual(SpectrumMeter.merge([10, 20], into: 4), [10, 10, 20, 20], "more bars than bands repeat")
        XCTAssertEqual(SpectrumMeter.merge([], into: 3), [0, 0, 0])
        XCTAssertEqual(SpectrumMeter.merge([150, -3], into: 2), [100, 0])
    }

    func testBarsRiseAtOnceFallAndPeaksWait() {
        var meter = SpectrumMeter(bars: 1, fall: 110)
        meter.setBands([80])
        meter.step(dt: 0.016, now: 0)
        XCTAssertEqual(meter.levels[0], 80)
        XCTAssertEqual(meter.peaks[0], 80)
        meter.silence()
        meter.step(dt: 0.1, now: 0.1)
        XCTAssertEqual(meter.levels[0], 69, accuracy: 0.01, "falls 110 %/s")
        XCTAssertEqual(meter.peaks[0], 80, "the cap waits")
        for i in 2...20 { meter.step(dt: 0.1, now: Double(i) / 10) }
        XCTAssertEqual(meter.levels[0], 0)
        XCTAssertLessThan(meter.peaks[0], 80, "then drops")
        let moving = meter.step(dt: 0.1, now: 5)
        XCTAssertFalse(moving, "everything settled: the view can stop its clock")
    }

    func testOptionsAndPalettes() {
        let o = SpectrumOptions(.object(["bars": .number(99), "style": .string("single"), "color": .string("#ff0000"),
                                         "segments": .bool(false), "falloff": .string("fast")]))
        XCTAssertEqual(o.bars, 48)
        XCTAssertEqual(o.style, .single)
        XCTAssertFalse(o.segments)
        XCTAssertTrue(o.peaks)
        XCTAssertEqual(o.falloff.rate, 200)
        XCTAssertEqual(SpectrumOptions(.object(["style": .string("nope")])).style, .classic)
        let stops = SpectrumPalette.stops(.single, single: o.color, album: nil)
        XCTAssertEqual(SpectrumPalette.color(stops, at: 0.5), RGBColor(red: 1, green: 0, blue: 0))
        let album = SpectrumPalette.stops(.album, single: o.color, album: RGBColor(red: 1, green: 0.5, blue: 0))
        XCTAssertEqual(album[1].1, RGBColor(red: 1, green: 0.5, blue: 0), "the cover colour in the middle")
        XCTAssertEqual(album[0].1.red, 0.45, accuracy: 0.001, "darker at the bottom")
    }
}

/// S5 commands: each goes once to the host whose page shows the widget, to the right route, and is never retried.
@MainActor
final class MediaCommandTests: XCTestCase {
    private func connection(_ transport: FakeTransport) -> HostConnection {
        HostConnection(credentials: credentials(hosts: ["10.0.0.2", "10.0.0.3"]), makeTransport: { _, _ in transport }, identity: .test)
    }

    func testRoutes() {
        XCTAssertEqual(MediaCommand.playPause.path, "/api/media/playpause")
        XCTAssertEqual(MediaCommand.next.path, "/api/media/next")
        XCTAssertEqual(MediaCommand.previous.path, "/api/media/prev")
        XCTAssertEqual(MediaCommand.seek(ms: 61_000).path, "/api/media/seek?ms=61000")
        XCTAssertEqual(MediaCommand.seek(ms: -3).path, "/api/media/seek?ms=0")
        XCTAssertEqual(MediaCommand.selectPlayer(step: 1).path, "/api/media/select?step=1")
        XCTAssertEqual(MediaCommand.selectPlayer(step: -4).path, "/api/media/select?step=-1")
        XCTAssertEqual(MediaCommand.setVolume(level: 40, perApp: false).path, "/api/volume?level=40")
        XCTAssertEqual(MediaCommand.setVolume(level: 140, perApp: true).path, "/api/media/volume?level=100")
        XCTAssertEqual(MediaCommand.volume(.mute, perApp: false).path, "/api/volume?op=mute")
        XCTAssertEqual(MediaCommand.volume(.up, perApp: true).path, "/api/media/volume?op=up")
        XCTAssertEqual(MediaCommand.volume(.down, perApp: false).path, "/api/volume?op=down")
        XCTAssertTrue(MediaOptions(.object(["volume": .bool(true)])).perApp)
        XCTAssertFalse(MediaOptions(.object([:])).perApp, "the master volume by default")
    }

    func testPlayPauseIsOnePostAndReturnsThePlayer() async throws {
        let body = try Fixture.data("synthetic/media/playpause-windows.json")
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in (200, body) }
        let result = try await connection(transport).media(.playPause)
        guard case let .media(media) = result else { return XCTFail("a player") }
        XCTAssertEqual(media?.playing, false)
        XCTAssertEqual(transport.sentRequests.count, 1)
        let request = try XCTUnwrap(transport.sentRequests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://10.0.0.2:18766/api/media/playpause")
        XCTAssertNil(request.value(forHTTPHeaderField: "Origin"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
    }

    func testPlayerSwitchShowsTheNextPlayer() async throws {
        let body = try Fixture.data("synthetic/media/select-windows.json")
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in (200, body) }
        let result = try await connection(transport).media(.selectPlayer(step: 1))
        guard case let .media(media) = result else { return XCTFail("a player") }
        XCTAssertEqual(media?.app, "Chrome")
        XCTAssertEqual(media?.playerIndex, 1)
        XCTAssertEqual(media.map(MediaRules.playerCounter), "2 / 2")
        XCTAssertEqual(transport.sentRequests.map { $0.url?.path }, ["/api/media/select"])
        XCTAssertEqual(transport.sentRequests.first?.url?.query, "step=1")
    }

    func testSelectWithoutOptInOrOnLinuxIsExplained() async {
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in (404, Data()) }
        do {
            _ = try await connection(transport).media(.selectPlayer(step: 1))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? MediaCommandError)?.message, "Turn on \"Control the player\" for this widget on the computer")
        }
        transport.setHandler { _ in (400, Data()) }
        do {
            _ = try await connection(transport).media(.selectPlayer(step: -1))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? MediaCommandError, .refused(status: 400, message: "This computer cannot switch players"))
        }
    }

    func testLostAnswerIsNotRetried() async {
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in throw TransportError.timedOut }
        do {
            _ = try await connection(transport).media(.seek(ms: 1000))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? MediaCommandError, .noAnswer)
        }
        XCTAssertEqual(transport.sentRequests.count, 1, "never sent again, nor to a second address")
    }

    func testVolumeAnswers() async throws {
        let master = try Fixture.data("synthetic/media/volume-master.json")
        let app = try Fixture.data("synthetic/media/volume-app.json")
        let fallback = try Fixture.data("synthetic/media/volume-app-fallback.json")
        let failed = try Fixture.data("synthetic/media/volume-app-500.json")
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in (200, master) }
        let host = connection(transport)
        let r1 = try await host.media(.setVolume(level: 45, perApp: false))
        XCTAssertEqual(r1, .level(AudioLevel(volume: 45), perApp: false))
        transport.setHandler { _ in (200, app) }
        let r2 = try await host.media(.volume(.up, perApp: true))
        XCTAssertEqual(r2,
                       .level(AudioLevel(volume: 80, perApp: true), perApp: true))
        transport.setHandler { _ in (200, fallback) }
        let r3 = try await host.media(.setVolume(level: 45, perApp: true))
        XCTAssertEqual(r3,
                       .level(AudioLevel(volume: 45, perApp: false), perApp: false), "no session of its own: master changed")
        transport.setHandler { _ in (500, failed) }
        do {
            _ = try await host.media(.setVolume(level: 10, perApp: true))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? MediaCommandError)?.message, "The playing app's volume could not be changed")
        }
        XCTAssertEqual(transport.sentRequests.map { $0.url?.path ?? "" },
                       ["/api/volume", "/api/media/volume", "/api/media/volume", "/api/media/volume"])
        XCTAssertTrue(transport.sentRequests.allSatisfy { $0.httpMethod == "POST" })
    }

    func testCommandsGoOnlyToTheirOwnHost() async throws {
        let body = try Fixture.data("synthetic/media/playpause-windows.json")
        let a = FakeTransport(pin: "aa") { _ in (200, body) }
        let b = FakeTransport(pin: "bb") { _ in (200, body) }
        let hostA = HostConnection(credentials: credentials(name: "A", fingerprint: String(repeating: "a", count: 64), hosts: ["10.0.0.2"]),
                                   makeTransport: { _, _ in a }, identity: .test)
        _ = HostConnection(credentials: credentials(name: "B", fingerprint: String(repeating: "b", count: 64), hosts: ["10.0.0.9"]),
                           makeTransport: { _, _ in b }, identity: .test)
        _ = try await hostA.media(.next)
        XCTAssertEqual(a.sentRequests.map { $0.url?.path }, ["/api/media/next"])
        XCTAssertTrue(b.sentRequests.isEmpty)
    }

    func testReadsArtLyricsAndSpectrumThroughThePinnedSession() async throws {
        let art = Data([0x89, 0x50, 0x4e, 0x47, 1, 2, 3])
        let lyrics = try Fixture.data("synthetic/media/lyrics-synced.json")
        let spectrum = try Fixture.data("synthetic/media/spectrum-windows.json")
        let media = try Fixture.data("synthetic/media/media-macos.json")
        let handler: FakeTransport.Handler = { request in
            switch request.url?.path {
            case "/api/art": return (200, art)
            case "/api/lyrics": return (200, lyrics)
            case "/api/spectrum": return (200, spectrum)
            case "/api/media": return (200, media)
            default: return (404, Data())
            }
        }
        let made = FakeTransportFactory { _ in handler }
        let host = HostConnection(credentials: credentials(hosts: ["10.0.0.2"]), makeTransport: made.factory, identity: .test)
        let r4 = try await host.albumArt(id: 7)
        XCTAssertEqual(r4, art)
        let r5 = try await host.lyrics(page: "music", widget: "ly").status
        XCTAssertEqual(r5, "ok")
        let r6 = try await host.wantSpectrum().bands?.count
        XCTAssertEqual(r6, 48)
        let r7 = try await host.readMedia()?.app
        XCTAssertEqual(r7, "Apple Music")
        XCTAssertEqual(Set(made.transports.map(\.pin)), [Fixture.stockFingerprint], "only the pinned certificate's transport")
        let transport = try XCTUnwrap(made.transports.first { !$0.sentRequests.isEmpty })
        XCTAssertEqual(transport.sentRequests.map { $0.httpMethod }, ["GET", "GET", "GET", "GET"])
        XCTAssertEqual(transport.sentRequests.map { $0.url.map { $0.path + "?" + ($0.query ?? "") } },
                       ["/api/art?id=7", "/api/lyrics?widget=music%2Fly", "/api/spectrum?", "/api/media?"])
        XCTAssertTrue(transport.sentRequests.allSatisfy { $0.value(forHTTPHeaderField: "Origin") == nil })
    }

    func testStreamedSpectrumFramesReachTheSession() async {
        let session = HostSession(hostID: HostID(String(repeating: "c", count: 64)))
        let first = Date(timeIntervalSince1970: 100)
        _ = session.applyStream(SSEFrame(event: "spectrum", data: #"{"b":[1,2,3]}"#), at: first)
        XCTAssertEqual(session.spectrum, [1, 2, 3])
        XCTAssertEqual(session.spectrumAt, first)
        // the same bands again (a steady tone) still count as a fresh frame
        _ = session.applyStream(SSEFrame(event: "spectrum", data: #"{"b":[1,2,3]}"#), at: first.addingTimeInterval(0.05))
        XCTAssertEqual(session.spectrumAt, first.addingTimeInterval(0.05))
    }
}
