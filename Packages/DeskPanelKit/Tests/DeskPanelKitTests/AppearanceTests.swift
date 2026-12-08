import XCTest
@testable import DeskPanelKit

private func config(_ path: String) throws -> JSONValue {
    try JSONDecoder().decode(AgentConfig.self, from: Fixture.data(path)).config
}

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

final class DisplaySettingsTests: XCTestCase {
    func testStockConfigDefaults() throws {
        let s = DisplaySettings(config: try config("stock-0.10.19/state/config.json"))
        XCTAssertEqual(s.standby, .off)
        XCTAssertEqual(s.standbyGraceSec, 30)
        XCTAssertEqual(s.night, NightSettings(enabled: true, start: 30, end: 450, brightness: 0.02, torch: .off, torchMinutes: 5))
        XCTAssertFalse(s.nightWhenUnreachable)
        XCTAssertEqual(s.unreachableNightDelayMin, 5)
        XCTAssertTrue(s.proximityWake)
        XCTAssertFalse(s.pixelShift)
        XCTAssertEqual(s.idleDimMin, 0)
        XCTAssertFalse(s.eInk)
        XCTAssertEqual(s.orientation, .landscape)
        XCTAssertFalse(s.pin)
        XCTAssertNil(s.wallpaperRevision)
        XCTAssertEqual(s.wallpaper, BackdropLook(dim: 0.45, blur: 0))
        XCTAssertTrue(s.nightRules.isEmpty)
    }

    func testDisplayFixture() throws {
        let s = DisplaySettings(config: try config("synthetic/display/display-behavior.json"))
        XCTAssertEqual(s.standby, .data)
        XCTAssertEqual(s.standbyGraceSec, 10)
        XCTAssertEqual(s.night.start, 22 * 60)
        XCTAssertEqual(s.night.end, 6 * 60 + 30)
        XCTAssertEqual(s.night.torch, .flash)
        XCTAssertEqual(s.night.torchMinutes, 1)
        XCTAssertEqual(s.orientation, .auto)
        XCTAssertTrue(s.pin)
        XCTAssertEqual(s.nightRules, ["bedtime"])
        XCTAssertEqual(s.wallpaperPath, "/api/wallpaper?v=1700000000001")
        XCTAssertEqual(s.wallpaper, BackdropLook(dim: 0.3, blur: 4))
        XCTAssertTrue(s.ruleNight(activeRules: ["focus", "bedtime"]))
        XCTAssertFalse(s.ruleNight(activeRules: ["focus"]))
        XCTAssertFalse(s.ruleNight(activeRules: nil))
    }

    /// Recorded from a stock 0.10.19 agent whose saved `display.standby` is `data`: over Wi-Fi it says `off`, so the
    /// panel keeps holding the screen; the uploaded wallpaper's revision is a string.
    func testStockAgentSendsStandbyOffOverWiFi() throws {
        let c = try config("stock-0.10.19/display/config-standby-data-wifi.json")
        let s = DisplaySettings(config: c)
        XCTAssertEqual(s.standby, .off)
        XCTAssertTrue(s.pixelShift)
        XCTAssertEqual(s.idleDimMin, 3)
        XCTAssertEqual(s.night.torch, .flash)
        XCTAssertEqual(s.wallpaperPath, "/api/wallpaper?v=-2172275600048297825")
        XCTAssertEqual(PanelLook(config: c).theme.name, .terminal)
        let photos = try PhotoList(data: Fixture.data("stock-0.10.19/display/photos-empty.json"))
        XCTAssertEqual(photos, PhotoList(ids: []))
    }

    func testBoundsAndOddValues() {
        let s = DisplaySettings(config: .object([
            "display": .object([
                "standby": .string(" DATA "), "standbyGraceSec": .number(1), "unreachableNightDelayMin": .number(99),
                "idleDimMin": .number(2.7), "orientation": .string("sideways"), "proximityWake": .bool(false),
                "wallpaper": .object(["dim": .number(150), "blur": .number(-3)]),
            ]),
            "night": .object(["enabled": .bool(true), "start": .string("x"), "end": .string("7"),
                              "brightness": .number(4), "torch": .string("laser"), "torchMin": .number(7)]),
            "wallpaperRev": .number(1_700_000_000_123),
        ]))
        XCTAssertEqual(s.standby, .data)
        XCTAssertEqual(s.standbyGraceSec, 3)
        XCTAssertEqual(s.unreachableNightDelayMin, 30)
        XCTAssertEqual(s.idleDimMin, 2)
        XCTAssertEqual(s.orientation, .landscape)
        XCTAssertFalse(s.proximityWake)
        XCTAssertEqual(s.wallpaper, BackdropLook(dim: 0.9, blur: 0))
        XCTAssertEqual(s.night.start, 0)
        XCTAssertEqual(s.night.end, 420)
        XCTAssertEqual(s.night.brightness, 1)
        XCTAssertEqual(s.night.torch, .off)
        XCTAssertEqual(s.night.torchMinutes, 5)
        XCTAssertEqual(s.wallpaperRevision, "1700000000123")
        // No `night` object: no schedule.
        XCTAssertFalse(DisplaySettings(config: .object([:])).night.enabled)
    }

    func testPaths() {
        XCTAssertEqual(DisplaySettings.pagePicturePath(pageID: "a b&c", revision: "12"), "/api/wallpaper?page=a%20b%26c&v=12")
        XCTAssertEqual(DisplaySettings.photoPath(id: "x/y z"), "/api/photos/x%2Fy%20z")
    }
}

final class NightScheduleTests: XCTestCase {
    func testWindowWrapsMidnight() {
        let n = NightSettings(enabled: true, start: 22 * 60, end: 6 * 60 + 30)
        XCTAssertTrue(n.contains(minuteOfDay: 22 * 60))
        XCTAssertTrue(n.contains(minuteOfDay: 23 * 60 + 59))
        XCTAssertTrue(n.contains(minuteOfDay: 0))
        XCTAssertTrue(n.contains(minuteOfDay: 6 * 60 + 29))
        XCTAssertFalse(n.contains(minuteOfDay: 6 * 60 + 30))
        XCTAssertFalse(n.contains(minuteOfDay: 12 * 60))
        XCTAssertFalse(n.contains(minuteOfDay: 21 * 60 + 59))
    }

    func testSameDayWindowAndDisabled() {
        let n = NightSettings(enabled: true, start: 30, end: 450)
        XCTAssertFalse(n.contains(minuteOfDay: 29))
        XCTAssertTrue(n.contains(minuteOfDay: 30))
        XCTAssertFalse(n.contains(minuteOfDay: 450))
        XCTAssertFalse(NightSettings(enabled: false, start: 30, end: 450).contains(minuteOfDay: 100))
    }

    func testPhoneClock() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Tallinn")!
        let n = NightSettings(enabled: true, start: 30, end: 450)
        // 2027-01-15 03:00 in Tallinn (UTC+2) is 01:00 UTC.
        let night = calendar.date(from: DateComponents(year: 2027, month: 1, day: 15, hour: 3))!
        XCTAssertTrue(n.isNight(at: night, calendar: calendar))
        XCTAssertFalse(n.isNight(at: night.addingTimeInterval(6 * 3600), calendar: calendar))
    }

    func testParse() {
        XCTAssertEqual(NightSettings.minutes("07:05"), 425)
        XCTAssertEqual(NightSettings.minutes("23:59"), 1439)
        XCTAssertEqual(NightSettings.minutes("8"), 480)
        XCTAssertEqual(NightSettings.minutes(""), 0)
    }
}

final class StandbyTests: XCTestCase {
    private func settings(_ mode: StandbyMode, grace: Int = 30) -> DisplaySettings {
        DisplaySettings(standby: mode, standbyGraceSec: grace)
    }

    func testOffAlwaysHolds() {
        var m = StandbyMonitor()
        m.configure(settings(.off))
        m.update(lastAnswer: nil, startedAt: t0, charging: false, at: t0.addingTimeInterval(3600))
        XCTAssertTrue(m.keepAwake)
    }

    func testDataReleasesAfterSilenceAndGrace() {
        var m = StandbyMonitor()
        m.configure(settings(.data, grace: 30))
        let answer = t0
        // Answers keep it held.
        XCTAssertFalse(m.update(lastAnswer: answer, startedAt: t0, charging: true, at: t0.addingTimeInterval(11)))
        XCTAssertTrue(m.keepAwake)
        XCTAssertNil(m.lostSince)
        // 12 s of silence: gone from now on, but the grace period runs first.
        m.update(lastAnswer: answer, startedAt: t0, charging: true, at: t0.addingTimeInterval(12))
        XCTAssertEqual(m.lostSince, t0.addingTimeInterval(12))
        XCTAssertTrue(m.keepAwake)
        m.update(lastAnswer: answer, startedAt: t0, charging: true, at: t0.addingTimeInterval(41))
        XCTAssertTrue(m.keepAwake)
        XCTAssertTrue(m.update(lastAnswer: answer, startedAt: t0, charging: true, at: t0.addingTimeInterval(42)))
        XCTAssertFalse(m.keepAwake)
        // The computer answers again: held at once.
        XCTAssertTrue(m.update(lastAnswer: t0.addingTimeInterval(100), startedAt: t0, charging: true,
                               at: t0.addingTimeInterval(100.5)))
        XCTAssertTrue(m.keepAwake)
        XCTAssertNil(m.lostSince)
    }

    func testDataHiccupShorterThanGraceKeepsHold() {
        var m = StandbyMonitor()
        m.configure(settings(.data, grace: 30))
        m.update(lastAnswer: t0, startedAt: t0, charging: true, at: t0.addingTimeInterval(15))
        XCTAssertNotNil(m.lostSince)
        m.update(lastAnswer: t0.addingTimeInterval(20), startedAt: t0, charging: true, at: t0.addingTimeInterval(21))
        XCTAssertNil(m.lostSince)
        m.update(lastAnswer: t0.addingTimeInterval(20), startedAt: t0, charging: true, at: t0.addingTimeInterval(50))
        XCTAssertTrue(m.keepAwake, "the grace counts from the first look that saw the new silence")
    }

    func testDataBeforeFirstAnswerCountsFromStart() {
        var m = StandbyMonitor()
        m.configure(settings(.data, grace: 3))
        m.update(lastAnswer: nil, startedAt: t0, charging: true, at: t0.addingTimeInterval(11))
        XCTAssertNil(m.lostSince)
        m.update(lastAnswer: nil, startedAt: t0, charging: true, at: t0.addingTimeInterval(12))
        m.update(lastAnswer: nil, startedAt: t0, charging: true, at: t0.addingTimeInterval(15))
        XCTAssertFalse(m.keepAwake)
    }

    func testPowerFollowsCharging() {
        var m = StandbyMonitor()
        m.configure(settings(.power, grace: 5))
        m.update(lastAnswer: nil, startedAt: t0, charging: false, at: t0)
        m.update(lastAnswer: nil, startedAt: t0, charging: false, at: t0.addingTimeInterval(4))
        XCTAssertTrue(m.keepAwake)
        m.update(lastAnswer: nil, startedAt: t0, charging: false, at: t0.addingTimeInterval(5))
        XCTAssertFalse(m.keepAwake)
        // An agent that answers proves nothing in power mode.
        m.update(lastAnswer: t0.addingTimeInterval(6), startedAt: t0, charging: false, at: t0.addingTimeInterval(6))
        XCTAssertFalse(m.keepAwake)
        m.update(lastAnswer: nil, startedAt: t0, charging: true, at: t0.addingTimeInterval(7))
        XCTAssertTrue(m.keepAwake)
    }

    func testNewSettingStartsOverHeld() {
        var m = StandbyMonitor()
        m.configure(settings(.data, grace: 3))
        m.update(lastAnswer: nil, startedAt: t0, charging: true, at: t0.addingTimeInterval(12))
        m.update(lastAnswer: nil, startedAt: t0, charging: true, at: t0.addingTimeInterval(20))
        XCTAssertFalse(m.keepAwake)
        m.configure(settings(.data, grace: 3)) // unchanged: nothing happens
        XCTAssertFalse(m.keepAwake)
        m.configure(settings(.data, grace: 60))
        XCTAssertTrue(m.keepAwake)
        XCTAssertNil(m.lostSince)
        m.configure(settings(.off))
        XCTAssertTrue(m.keepAwake)
    }
}

final class NightModeTests: XCTestCase {
    private let settings = DisplaySettings(nightWhenUnreachable: true, unreachableNightDelayMin: 2)

    func testScheduleTurnsOnAndTapWakesFor30s() {
        var n = NightMode()
        XCTAssertTrue(n.update(.init(scheduled: true), settings: settings, at: t0))
        XCTAssertTrue(n.isOn)
        XCTAssertEqual(n.touch(at: t0.addingTimeInterval(1)), .woke)
        XCTAssertFalse(n.isOn)
        XCTAssertFalse(n.update(.init(scheduled: true), settings: settings, at: t0.addingTimeInterval(31)))
        XCTAssertFalse(n.isOn)
        XCTAssertTrue(n.update(.init(scheduled: true), settings: settings, at: t0.addingTimeInterval(31.5)))
        XCTAssertTrue(n.isOn)
    }

    func testTouchOnPanelKeepsNightAway() {
        var n = NightMode()
        XCTAssertEqual(n.touch(at: t0), .passThrough)
        n.update(.init(scheduled: true), settings: settings, at: t0.addingTimeInterval(10))
        XCTAssertFalse(n.isOn)
        n.update(.init(scheduled: true, touching: true), settings: settings, at: t0.addingTimeInterval(40))
        XCTAssertFalse(n.isOn, "not while a finger is on the panel")
        n.update(.init(scheduled: true), settings: settings, at: t0.addingTimeInterval(40))
        XCTAssertTrue(n.isOn)
    }

    func testRuleNight() {
        var n = NightMode()
        n.update(.init(ruleNight: true), settings: settings, at: t0)
        XCTAssertTrue(n.isOn)
        n.update(.init(ruleNight: false), settings: settings, at: t0.addingTimeInterval(1))
        XCTAssertFalse(n.isOn)
    }

    func testUnreachableAfterDelay() {
        var n = NightMode()
        n.update(.init(offline: true), settings: settings, at: t0)
        XCTAssertEqual(n.unreachableSince, t0)
        n.update(.init(offline: true), settings: settings, at: t0.addingTimeInterval(119))
        XCTAssertFalse(n.isOn)
        n.update(.init(offline: true), settings: settings, at: t0.addingTimeInterval(120))
        XCTAssertTrue(n.isOn)
        n.update(.init(offline: false), settings: settings, at: t0.addingTimeInterval(121))
        XCTAssertFalse(n.isOn)
        XCTAssertNil(n.unreachableSince)
        // Off in the settings: never.
        var off = NightMode()
        off.update(.init(offline: true), settings: DisplaySettings(), at: t0)
        off.update(.init(offline: true), settings: DisplaySettings(), at: t0.addingTimeInterval(3600))
        XCTAssertFalse(off.isOn)
    }

    func testNotifyWakeOnlyWithWake() {
        var n = NightMode()
        n.update(.init(scheduled: true), settings: settings, at: t0)
        n.notified(wake: false, at: t0.addingTimeInterval(1))
        XCTAssertTrue(n.isOn)
        n.notified(wake: true, at: t0.addingTimeInterval(2))
        XCTAssertFalse(n.isOn)
        n.update(.init(scheduled: true), settings: settings, at: t0.addingTimeInterval(31))
        XCTAssertFalse(n.isOn)
        n.update(.init(scheduled: true), settings: settings, at: t0.addingTimeInterval(32.5))
        XCTAssertTrue(n.isOn)
    }

    func testAOD() {
        var n = NightMode()
        n.setAOD(true, at: t0)
        XCTAssertTrue(n.isOn)
        n.update(.init(), settings: settings, at: t0.addingTimeInterval(1))
        XCTAssertTrue(n.isOn, "AOD needs no schedule")
        // A tap shows the way out for 5 s and does not wake.
        XCTAssertEqual(n.touch(at: t0.addingTimeInterval(2)), .showedAODExit)
        XCTAssertTrue(n.isOn)
        XCTAssertTrue(n.aodExitShown(at: t0.addingTimeInterval(6)))
        n.update(.init(), settings: settings, at: t0.addingTimeInterval(7.5))
        XCTAssertFalse(n.aodExitShown(at: t0.addingTimeInterval(7.5)))
        // A prompt or alarm lights it for a minute, then AOD comes back.
        n.alert(at: t0.addingTimeInterval(10))
        XCTAssertFalse(n.isOn)
        n.update(.init(), settings: settings, at: t0.addingTimeInterval(69))
        XCTAssertFalse(n.isOn)
        n.update(.init(), settings: settings, at: t0.addingTimeInterval(70.5))
        XCTAssertTrue(n.isOn)
        // Turning AOD off goes back to the pages, like a tap.
        n.setAOD(false, at: t0.addingTimeInterval(80))
        XCTAssertFalse(n.isOn)
        XCTAssertFalse(n.aod)
    }

    func testAlertWithoutNightDoesNothing() {
        var n = NightMode()
        n.alert(at: t0)
        XCTAssertEqual(n.wakeUntil, .distantPast)
    }
}

final class TorchAndBrightnessTests: XCTestCase {
    private let night = NightSettings(enabled: true, brightness: 0.05, torch: .flash, torchMinutes: 1)

    func testFlashFallsBackToScreen() {
        var t = NightTorch()
        XCTAssertEqual(t.turnOn(settings: night, nightOn: true, flashAvailable: false, at: t0), .screen)
        var u = NightTorch()
        XCTAssertEqual(u.turnOn(settings: night, nightOn: true, flashAvailable: true, at: t0), .flash)
    }

    func testOnlyOnNightScreenAndWhenEnabled() {
        var t = NightTorch()
        XCTAssertNil(t.turnOn(settings: night, nightOn: false, flashAvailable: true, at: t0))
        var off = night
        off.torch = .off
        XCTAssertNil(t.turnOn(settings: off, nightOn: true, flashAvailable: true, at: t0))
    }

    func testTurnsItselfOff() {
        var t = NightTorch()
        t.turnOn(settings: night, nightOn: true, flashAvailable: true, at: t0)
        XCTAssertFalse(t.update(nightOn: true, at: t0.addingTimeInterval(59)))
        XCTAssertTrue(t.update(nightOn: true, at: t0.addingTimeInterval(60)))
        XCTAssertNil(t.lit)
        t.turnOn(settings: night, nightOn: true, flashAvailable: true, at: t0)
        XCTAssertTrue(t.update(nightOn: false, at: t0.addingTimeInterval(1)), "never outlasts the night screen")
    }

    func testBrightnessTarget() {
        XCTAssertNil(PanelBrightness.target(nightOn: false, torch: nil, night: night))
        XCTAssertEqual(PanelBrightness.target(nightOn: true, torch: nil, night: night), 0.05)
        XCTAssertEqual(PanelBrightness.target(nightOn: true, torch: .screen, night: night), 1)
        XCTAssertEqual(PanelBrightness.target(nightOn: true, torch: .flash, night: night), 0.05)
    }
}

final class BurnInTests: XCTestCase {
    func testPixelShiftStepsEveryTwoMinutes() {
        let base = Date(timeIntervalSince1970: 1200 * 1000) // a multiple of 10 × 120 s: step 0
        XCTAssertNil(PixelShift.step(enabled: false, at: base))
        XCTAssertEqual(PixelShift.step(enabled: true, at: base), 0)
        XCTAssertEqual(PixelShift.step(enabled: true, at: base.addingTimeInterval(119)), 0)
        XCTAssertEqual(PixelShift.step(enabled: true, at: base.addingTimeInterval(120)), 1)
        XCTAssertEqual(PixelShift.step(enabled: true, at: base.addingTimeInterval(1200)), 0)
        let o = PixelShift.panelOffset(enabled: true, at: base.addingTimeInterval(240))
        XCTAssertEqual(o.x, 2)
        XCTAssertEqual(o.y, 1)
        XCTAssertTrue(PixelShift.panelSteps.allSatisfy { abs($0.x) <= 2 && abs($0.y) <= 2 })
        let n = PixelShift.nightOffset(enabled: true, shortSide: 400, at: base.addingTimeInterval(120))
        XCTAssertEqual(n.x, 16)
        XCTAssertEqual(n.y, -12)
        let none = PixelShift.panelOffset(enabled: false, at: base.addingTimeInterval(240))
        XCTAssertEqual(none.x, 0)
    }

    func testIdleDim() {
        var d = IdleDim(now: t0)
        let touch = t0
        XCTAssertFalse(d.update(minutes: 1, nightOn: false, promptShown: false, lastTouch: touch, lastPageChange: t0,
                                at: t0.addingTimeInterval(60)))
        XCTAssertTrue(d.update(minutes: 1, nightOn: false, promptShown: false, lastTouch: touch, lastPageChange: t0,
                               at: t0.addingTimeInterval(61)))
        XCTAssertTrue(d.isDimmed)
        // A notification brightens it and restarts the idle time.
        d.wake(at: t0.addingTimeInterval(70))
        XCTAssertFalse(d.isDimmed)
        d.update(minutes: 1, nightOn: false, promptShown: false, lastTouch: touch, lastPageChange: t0,
                 at: t0.addingTimeInterval(130))
        XCTAssertFalse(d.isDimmed)
        d.update(minutes: 1, nightOn: false, promptShown: false, lastTouch: touch, lastPageChange: t0,
                 at: t0.addingTimeInterval(131))
        XCTAssertTrue(d.isDimmed)
        // Never with the night screen or a prompt, never with 0 minutes; a page change counts.
        XCTAssertTrue(d.update(minutes: 1, nightOn: true, promptShown: false, lastTouch: touch, lastPageChange: t0,
                               at: t0.addingTimeInterval(200)))
        XCTAssertFalse(d.isDimmed)
        d.update(minutes: 1, nightOn: false, promptShown: true, lastTouch: touch, lastPageChange: t0, at: t0.addingTimeInterval(300))
        XCTAssertFalse(d.isDimmed)
        d.update(minutes: 0, nightOn: false, promptShown: false, lastTouch: touch, lastPageChange: t0, at: t0.addingTimeInterval(9999))
        XCTAssertFalse(d.isDimmed)
        d.update(minutes: 1, nightOn: false, promptShown: false, lastTouch: touch,
                 lastPageChange: t0.addingTimeInterval(9990), at: t0.addingTimeInterval(9999))
        XCTAssertFalse(d.isDimmed)
    }
}

final class ThemeTests: XCTestCase {
    func testHexColor() {
        XCTAssertEqual(RGBColor(hex: "#ff8000"), RGBColor(red: 1, green: 128.0 / 255, blue: 0))
        XCTAssertNil(RGBColor(hex: "ff8000"))
        XCTAssertNil(RGBColor(hex: "#ff80"))
        XCTAssertNil(RGBColor(hex: "#+f8000"))
        XCTAssertNil(RGBColor(hex: "#gg8000"))
    }

    func testThemesAndAccent() throws {
        let stock = PanelLook(config: try config("stock-0.10.19/state/config.json"))
        XCTAssertEqual(stock.theme.name, .default)
        XCTAssertEqual(stock.theme.scheme, .system)
        XCTAssertEqual(stock.accent, RGBColor(hex: "#2dd4bf"))
        XCTAssertTrue(stock.artTint)
        XCTAssertEqual(stock.widgetFill, 100)
        XCTAssertNil(stock.global)

        // Left at the default teal: the theme's own accent.
        let midnight = PanelLook(config: try config("synthetic/display/display-behavior.json"))
        XCTAssertEqual(midnight.theme.name, .midnight)
        XCTAssertEqual(midnight.accent, PanelTheme.named(.midnight).accentWhenDefault)
        // A chosen accent is kept.
        let chosen = PanelLook(config: .object(["display": .object(["theme": .string("terminal"), "accent": .string("#ff0066")])]))
        XCTAssertEqual(chosen.accent, RGBColor(hex: "#ff0066"))
        XCTAssertEqual(chosen.theme.font, .mono)
        XCTAssertTrue(chosen.theme.scanlines)
        // Unknown theme: default.
        XCTAssertEqual(PanelLook(config: .object(["display": .object(["theme": .string("neon")])])).theme.name, .default)
        for name in PanelThemeName.allCases {
            XCTAssertEqual(PanelTheme.named(name).name, name)
        }
        XCTAssertEqual(PanelThemeName.allCases.count, 9)
    }

    func testResolvePresetsAndInheritance() {
        let global: JSONValue = .object(["style": .string("cards"), "font": .string("rounded"), "radius": .number(22)])
        let page: JSONValue = .object(["style": .string("glass"), "gap": .number(14)])
        let widget: JSONValue = .object(["style": .string("flat"), "radius": .number(4), "textColor": .string("#ffd166")])

        let g = ResolvedAppearance.resolve(global)
        XCTAssertEqual(g.style, .cards)
        XCTAssertEqual(g.radius, 22)
        XCTAssertEqual(g.gap, 12)
        XCTAssertEqual(g.border, true)
        XCTAssertEqual(g.shadow, false)
        XCTAssertEqual(g.font, .rounded)

        let p = ResolvedAppearance.resolve(global, page)
        XCTAssertEqual(p.style, .glass)
        XCTAssertEqual(p.radius, 20)
        XCTAssertEqual(p.gap, 14)
        XCTAssertNil(p.border, "glass drops an inherited border")
        XCTAssertNil(p.shadow)
        XCTAssertEqual(p.font, .rounded, "a preset keeps the font")

        let w = ResolvedAppearance.resolve(global, page, widget)
        XCTAssertEqual(w.style, .flat)
        XCTAssertEqual(w.radius, 4)
        XCTAssertEqual(w.border, false)
        XCTAssertEqual(w.textColor, RGBColor(hex: "#ffd166"))

        let reset = ResolvedAppearance.resolve(global, .object(["style": .string("default")]))
        XCTAssertEqual(reset.style, .default)
        XCTAssertNil(reset.radius)
        XCTAssertNil(reset.font)
    }

    func testResolveBounds() {
        let a = ResolvedAppearance.resolve(.object([
            "radius": .number(99), "gap": .number(-4), "padding": .number(12.6), "pagePadding": .number(40),
            "fontScale": .number(300), "font": .string("comic"), "style": .string("neon"),
            "controlFill": .number(150), "border": .string("yes"), "sliderFill": .number(1e20),
        ]))
        XCTAssertEqual(a.sliderFill, 100)
        XCTAssertEqual(DisplaySettings(config: .object(["display": .object(["idleDimMin": .number(1e20)])])).idleDimMin, 1440)
        XCTAssertEqual(a.radius, 32)
        XCTAssertEqual(a.gap, 0)
        XCTAssertEqual(a.padding, 13)
        XCTAssertEqual(a.pagePadding, 32)
        XCTAssertEqual(a.fontScale, 200)
        XCTAssertNil(a.font)
        XCTAssertNil(a.style)
        XCTAssertEqual(a.controlFill, 100)
        XCTAssertNil(a.border)
        XCTAssertEqual(ResolvedAppearance.resolve(nil, .null), ResolvedAppearance())
    }

    func testPanelLookFromFixture() throws {
        let look = PanelLook(config: try config("synthetic/display/display-behavior.json"))
        let page = try XCTUnwrap(PanelLayout(config: try config("synthetic/display/display-behavior.json"))
            .pages.first { $0.id == "system" })
        XCTAssertEqual(look.page("system").gap, 14)
        XCTAssertEqual(look.page("home").gap, 12)
        let first = page.widgets[0]
        XCTAssertEqual(look.widget(first, on: "system").radius, 4)
        XCTAssertEqual(look.fill(of: first), 0.4)
        XCTAssertEqual(look.fill(of: page.widgets[1]), 1)
        XCTAssertFalse(look.shadow(look.widget(first, on: "system")))
        XCTAssertTrue(look.shadow(look.widget(page.widgets[1], on: "system")), "glass draws its own shadow")
        XCTAssertTrue(look.border(look.page("home")), "cards have a border")

        XCTAssertEqual(look.pagePhotos["home"],
                       PagePhotoBackground(source: .picture(revision: "1700000000002"), look: BackdropLook(dim: 0.2, blur: 0),
                                           cropX: 0.3, cropY: 0.5, zoom: 1.5))
        XCTAssertEqual(look.pagePhotos["music"]?.source, .photos)
        XCTAssertEqual(look.pagePhotos["music"]?.look, BackdropLook(dim: 0.55, blur: 2))
        XCTAssertNil(look.pagePhotos["ai"])
    }

    func testOwnPictureWithoutUploadKeepsWallpaper() {
        let look = PanelLook(config: .object(["pages": .array([
            .object(["id": .string("a"), "widgets": .array([]),
                     "photoBg": .object(["enabled": .bool(true), "source": .string("image")])]),
            .object(["id": .string("b"), "widgets": .array([]),
                     "photoBg": .object(["enabled": .bool(false)])]),
            .object(["id": .string("c"), "widgets": .array([]),
                     "photoBg": .object(["enabled": .bool(true), "source": .string("other")])]),
        ])]))
        XCTAssertNil(look.pagePhotos["a"])
        XCTAssertNil(look.pagePhotos["b"])
        XCTAssertEqual(look.pagePhotos["c"]?.source, .photos, "any other source reads as photos")
    }

    func testEInkAndNoShadows() {
        let eInk = PanelLook(config: .object(["display": .object(["theme": .string("neumorphism"), "eInk": .bool(true)])]))
        XCTAssertFalse(eInk.shadow(ResolvedAppearance()))
        XCTAssertTrue(eInk.border(ResolvedAppearance()), "e-ink replaces the relief with a border")
        let flat = PanelLook(config: .object(["display": .object(["theme": .string("neumorphism"), "noShadows": .bool(true)])]))
        XCTAssertFalse(flat.shadow(ResolvedAppearance()))
        var explicit = ResolvedAppearance()
        explicit.shadow = true
        XCTAssertTrue(flat.shadow(explicit), "an explicit choice wins")
    }
}

final class PhotoRotationTests: XCTestCase {
    func testDecode() throws {
        let list = try PhotoList(data: Data(#"{"ids":["a","b"],"error":null,"scanning":false}"#.utf8))
        XCTAssertEqual(list, PhotoList(ids: ["a", "b"]))
    }

    func testRotation() {
        var r = PhotoRotation()
        XCTAssertEqual(r.next(visible: false, at: t0), .none, "only on the page shown")
        XCTAssertEqual(r.next(visible: true, at: t0), .loadList)
        XCTAssertEqual(r.next(visible: true, at: t0), .none, "one request at a time")
        r.listLoaded(PhotoList(ids: ["a", "b"]), at: t0)
        XCTAssertEqual(r.next(visible: true, at: t0), .loadPicture(id: "a"))
        r.pictureLoaded(ok: true, at: t0.addingTimeInterval(1))
        XCTAssertEqual(r.next(visible: true, at: t0.addingTimeInterval(59)), .none)
        XCTAssertEqual(r.next(visible: true, at: t0.addingTimeInterval(60)), .loadPicture(id: "b"))
        r.pictureLoaded(ok: false, at: t0.addingTimeInterval(61))
        XCTAssertEqual(r.next(visible: true, at: t0.addingTimeInterval(65)), .none)
        XCTAssertEqual(r.next(visible: true, at: t0.addingTimeInterval(66)), .loadPicture(id: "a"), "a failed one: 5 s")
        r.pictureLoaded(ok: true, at: t0.addingTimeInterval(66))
        // The list is asked for again after 10 minutes.
        XCTAssertEqual(r.next(visible: true, at: t0.addingTimeInterval(601)), .loadList)
    }

    func testEmptyOrScanningListRetriesInAMinute() {
        var r = PhotoRotation()
        XCTAssertEqual(r.next(visible: true, at: t0), .loadList)
        r.listLoaded(PhotoList(ids: [], scanning: true), at: t0)
        XCTAssertEqual(r.next(visible: true, at: t0.addingTimeInterval(59)), .none)
        XCTAssertEqual(r.next(visible: true, at: t0.addingTimeInterval(60.5)), .loadList)
        r.listLoaded(nil, at: t0.addingTimeInterval(61))
        XCTAssertEqual(r.next(visible: true, at: t0.addingTimeInterval(122)), .loadList)
    }

    func testPictureRetry() {
        XCTAssertEqual(PictureRetry.delay(afterFailures: 0), 0)
        XCTAssertEqual(PictureRetry.delay(afterFailures: 1), 5)
        XCTAssertEqual(PictureRetry.delay(afterFailures: 2), 10)
        XCTAssertEqual(PictureRetry.delay(afterFailures: 7), 300)
        XCTAssertEqual(PictureRetry.delay(afterFailures: 50), 300)
    }
}
