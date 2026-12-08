import Foundation
import XCTest
@testable import DeskPanelKit

// S4: time widgets. Rules reproduced from the stock panel (widgets/basic.js, widgets/time.js, prayer-times.js).

private func json(_ text: String) -> JSONValue {
    try! JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
}

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private func date(_ text: String) -> Date {
    let f = ISO8601DateFormatter()
    return f.date(from: text)!
}

final class ClockRulesTests: XCTestCase {
    func testHourCycleFollowsDisplayHour12() {
        XCTAssertEqual(HourCycle(config: json(#"{"display":{"hour12":true}}"#)), .h12)
        XCTAssertEqual(HourCycle(config: json(#"{"display":{"hour12":"true"}}"#)), .h12)
        XCTAssertEqual(HourCycle(config: json(#"{"display":{"hour12":"auto"}}"#)), .phone)
        XCTAssertEqual(HourCycle(config: json(#"{"display":{"hour12":false}}"#)), .h24)
        XCTAssertEqual(HourCycle(config: json(#"{"display":{}}"#)), .h24, "24 h is the default")
        XCTAssertEqual(HourCycle(config: nil), .h24)
        XCTAssertTrue(HourCycle.phone.uses12Hours(phone: true))
        XCTAssertFalse(HourCycle.phone.uses12Hours(phone: false))
        XCTAssertFalse(ClockSettings(config: json(#"{"display":{"showSeconds":false}}"#)).showSeconds)
        XCTAssertTrue(ClockSettings(config: json(#"{}"#)).showSeconds)
    }

    func testClockFaceAndShortTimes() {
        let t = date("2026-12-08T14:05:09Z")
        let en = Locale(identifier: "en_US")
        let face24 = ClockFace(t, twelveHour: false, calendar: utc, locale: en)
        XCTAssertEqual([face24.hour, face24.minute, face24.second, face24.period], ["14", "05", "09", ""])
        let face12 = ClockFace(t, twelveHour: true, calendar: utc, locale: en)
        XCTAssertEqual([face12.hour, face12.period], ["2", "PM"])
        XCTAssertEqual(ClockFace.short(hour: 0, minute: 7, twelveHour: true, locale: en), "12:07 AM")
        XCTAssertEqual(ClockFace.short(hour: 9, minute: 7, twelveHour: false), "09:07")
    }

    func testWorldZonesParseNamesAndCompareDays() {
        let zones = WorldZone.list(json(#"{"zones":["Home=Europe/Tallinn","America/New_York","Nowhere/Land"]}"#))
        XCTAssertEqual(zones.map(\.name), ["Home", "New York", "Land"])
        XCTAssertNil(zones[2].zone, "an unknown zone is shown as such")
        XCTAssertEqual(WorldZone.list(json("{}")).count, 5, "the default zones")
        let now = date("2026-12-08T23:30:00Z")
        let tokyo = WorldZone.parse("Asia/Tokyo").reading(at: now, local: TimeZone(identifier: "UTC")!)!
        XCTAssertEqual(tokyo.hour, 8)
        XCTAssertEqual(tokyo.day, 1)
        XCTAssertEqual(WorldZone.dayText(day: tokyo.day, offsetHours: tokyo.offsetHours), "Tomorrow, +9h")
        XCTAssertEqual(WorldZone.dayText(day: 0, offsetHours: 0), "Today")
        XCTAssertEqual(WorldZone.dayText(day: -1, offsetHours: -5.5), "Yesterday, −5.5h")
    }

    func testWeekStartAndMonthGrid() {
        XCTAssertEqual(WeekStart(nil).firstDay(), 1)
        XCTAssertEqual(WeekStart("sunday").firstDay(), 0)
        XCTAssertEqual(WeekStart("auto").firstDay(locale: Locale(identifier: "en_US")), 0)
        XCTAssertEqual(WeekStart("auto").firstDay(locale: Locale(identifier: "de_DE")), 1)

        // December 2026 starts on a Tuesday.
        let today = date("2026-12-08T10:00:00Z")
        let monday = MonthGrid(today: today, firstDay: 1, calendar: utc)
        XCTAssertEqual(monday.weekdays, [1, 2, 3, 4, 5, 6, 0])
        XCTAssertEqual(monday.days.first, MonthGrid.Day(number: 30, inMonth: false, isToday: false, isWeekend: false))
        XCTAssertEqual(monday.days[1].number, 1)
        XCTAssertTrue(monday.days.first { $0.inMonth && $0.number == 8 }!.isToday)
        XCTAssertEqual(monday.days.count % 7, 0)
        XCTAssertEqual(monday.weekNumber, 50, "ISO week")
        let sunday = MonthGrid(today: today, firstDay: 0, calendar: utc)
        XCTAssertEqual(sunday.days.prefix(2).map(\.number), [29, 30])
        let next = MonthGrid(today: today, offset: 1, firstDay: 1, calendar: utc)
        XCTAssertEqual([next.year, next.month], [2027, 1])
        XCTAssertFalse(next.days.contains { $0.isToday }, "today is only marked in its own month")
        XCTAssertEqual(MonthGrid.weekNumber(date("2027-01-01T10:00:00Z"), firstDay: 1, calendar: utc), 53)
    }

    func testTimeProgress() {
        // Tuesday 8 December 2026, 12:00: half the day, a day and a half into the week (Monday start).
        let p = TimeProgress(now: date("2026-12-08T12:00:00Z"), firstDay: 1, calendar: utc)
        XCTAssertEqual(p.day, 0.5, accuracy: 0.0001)
        XCTAssertEqual(p.week, 1.5 / 7, accuracy: 0.0001)
        XCTAssertEqual(p.month, 7.5 / 31, accuracy: 0.0001)
        XCTAssertEqual(p.year, (341 + 0.5) / 365, accuracy: 0.0001)
    }

    func testCountdownTargetAndText() {
        let target = Countdown.target("2027-01-01 00:00", calendar: utc)!
        XCTAssertEqual(target, date("2027-01-01T00:00:00Z"))
        XCTAssertEqual(Countdown.target("2027-01-01", calendar: utc), target)
        XCTAssertEqual(Countdown.target("2027-01-01T09:05:30", calendar: utc), date("2027-01-01T09:05:30Z"))
        XCTAssertNil(Countdown.target("2027-04-31", calendar: utc), "no 31 April")
        XCTAssertNil(Countdown.target("2027-01-01 24:00", calendar: utc))
        XCTAssertNil(Countdown.target("soon", calendar: utc))
        let now = date("2026-12-08T12:00:00Z")
        XCTAssertEqual(Countdown.text(to: target, now: now).text, "23d 12h")
        XCTAssertEqual(Countdown.text(to: now.addingTimeInterval(3 * 3600 + 5 * 60), now: now).text, "3h 05m")
        XCTAssertEqual(Countdown.text(to: now.addingTimeInterval(249), now: now).text, "4:09")
        let past = Countdown.text(to: now.addingTimeInterval(-90), now: now)
        XCTAssertEqual(past.text, "+1:30")
        XCTAssertTrue(past.past)
    }

    func testTimeInWords() {
        XCTAssertEqual(TimeInWords(hour: 10, minute: 15).words, ["quarter", "past", "ten"])
        XCTAssertEqual(TimeInWords(hour: 10, minute: 15).lead, "it's")
        XCTAssertEqual(TimeInWords(hour: 10, minute: 16).lead, "it's just after")
        XCTAssertEqual(TimeInWords(hour: 10, minute: 43).words, ["quarter", "to", "eleven"])
        XCTAssertEqual(TimeInWords(hour: 10, minute: 43).lead, "it's almost")
        XCTAssertEqual(TimeInWords(hour: 23, minute: 58).words, ["midnight"])
        XCTAssertEqual(TimeInWords(hour: 12, minute: 1).words, ["noon"])
        XCTAssertEqual(TimeInWords(hour: 15, minute: 0).words, ["three", "o'clock"])
        XCTAssertEqual(TimeInWords(hour: 15, minute: 35).words, ["twenty-five", "to", "four"])
    }

    func testPrayerTimesMatchTheStockCalculation() {
        // Mecca, 1 June 2026, Umm al-Qura (stock panel: computePrayerTimes with tz +3).
        var riyadh = Calendar(identifier: .gregorian)
        riyadh.timeZone = TimeZone(identifier: "Asia/Riyadh")!
        let options = PrayerTimes.Options(options: json(#"{"method":"makkah"}"#))
        let day = PrayerTimes.compute(date: date("2026-06-01T09:00:00Z"), latitude: 21.4225, longitude: 39.8262,
                                      options: options, calendar: riyadh)
        func hm(_ p: PrayerTimes.Prayer) -> String {
            let c = riyadh.dateComponents([.hour, .minute], from: day.times[p]!)
            return String(format: "%02d:%02d", c.hour!, c.minute!)
        }
        XCTAssertFalse(day.estimated)
        XCTAssertEqual(hm(.fajr), "04:11")
        XCTAssertEqual(hm(.sunrise), "05:38")
        XCTAssertEqual(hm(.dhuhr), "12:19")
        XCTAssertEqual(hm(.asr), "15:35")
        XCTAssertEqual(hm(.maghrib), "18:59")
        XCTAssertEqual(hm(.isha), "20:29", "90 minutes after Maghrib outside Ramadan")
        let next = PrayerTimes.next(after: date("2026-06-01T18:00:00Z"), latitude: 21.4225, longitude: 39.8262,
                                    options: options, calendar: riyadh)!
        XCTAssertEqual(next.prayer, .fajr, "after Isha: tomorrow's Fajr")
        XCTAssertTrue(next.onLaterDay)
        XCTAssertEqual(PrayerTimes.countdown(3723), "01:02:03")
    }

    func testPrayerLocation() {
        let own = PrayerTimes.location(options: json(#"{"lat":"41.01","lon":28.97}"#), weather: json(#"{"lat":1,"lon":2,"city":"X"}"#))
        XCTAssertEqual(own.latitude, 41.01)
        XCTAssertEqual(own.label, "41.01, 28.97")
        XCTAssertTrue(PrayerTimes.location(options: json(#"{"lat":"95","lon":"1"}"#), weather: nil).invalid)
        let weather = PrayerTimes.location(options: json(#"{"lat":""}"#), weather: json(#"{"lat":59.4,"lon":24.7,"city":"Tallinn"}"#))
        XCTAssertEqual(weather.label, "Tallinn")
        XCTAssertFalse(PrayerTimes.location(options: json("{}"), weather: nil).isSet)
    }
}

final class TimerRulesTests: XCTestCase {
    func testQuickTimerPresetsStartPauseAndEndOnce() {
        XCTAssertEqual(QuickTimer.presets(json("{}")), [1, 3, 5, 10, 15, 25])
        XCTAssertEqual(QuickTimer.presets(json(#"{"presets":"2\n0\nx\n0.5"}"#)), [2, 0.5])
        let t0 = date("2026-12-08T12:00:00Z")
        var timer = QuickTimer()
        timer.start(minutes: 1, at: t0)
        XCTAssertEqual(timer.remaining(at: t0.addingTimeInterval(20)), 40)
        timer.toggle(at: t0.addingTimeInterval(20))
        XCTAssertFalse(timer.isRunning)
        XCTAssertFalse(timer.tick(at: t0.addingTimeInterval(500)), "a paused timer does not end")
        timer.toggle(at: t0.addingTimeInterval(100))
        XCTAssertFalse(timer.tick(at: t0.addingTimeInterval(139)))
        XCTAssertTrue(timer.tick(at: t0.addingTimeInterval(140)))
        XCTAssertFalse(timer.isSet, "cleared after the alarm")
        XCTAssertFalse(timer.tick(at: t0.addingTimeInterval(141)), "the alarm goes once")
        XCTAssertEqual(formatTimer(59.2), "01:00")
        XCTAssertEqual(formatTimer(3725), "1:02:05")
    }

    func testStopwatchLapsAndFormat() {
        let t0 = date("2026-12-08T12:00:00Z")
        var sw = Stopwatch()
        sw.toggle(at: t0)
        sw.lapOrReset(at: t0.addingTimeInterval(62.37))
        sw.toggle(at: t0.addingTimeInterval(70))
        XCTAssertEqual(sw.laps.count, 1)
        XCTAssertEqual(sw.laps[0], 62.37, accuracy: 0.001)
        XCTAssertEqual(sw.elapsed(at: t0.addingTimeInterval(1000)), 70, accuracy: 0.001)
        XCTAssertEqual(Stopwatch.format(62.37), "1:02.37")
        XCTAssertEqual(Stopwatch.format(3723.4, tenths: true), "1:02:03.4")
        sw.lapOrReset(at: t0)
        XCTAssertEqual(sw, Stopwatch())
    }

    func testCounterStartsFromZeroEachDay() {
        var c = DailyCounter(n: 3, day: "2026-12-07")
        XCTAssertEqual(c.current(today: "2026-12-08", daily: true).n, 0)
        XCTAssertEqual(c.current(today: "2026-12-08", daily: false).n, 3)
        c.add(2, today: "2026-12-08", daily: true)
        XCTAssertEqual(c.n, 2)
        XCTAssertEqual(DailyCounter.step(json(#"{"step":"5"}"#)), 5)
        XCTAssertEqual(DailyCounter.step(json(#"{"step":0}"#)), 1)
        XCTAssertEqual(DailyCounter.format(2), "2")
    }

    func testWaterIntakeRemindersAndNewDay() {
        let settings = WaterIntake.Settings(options: json(#"{"goalMl":"1000","reminderMinutes":30}"#))
        XCTAssertEqual(settings.goal, 1000)
        XCTAssertEqual(WaterIntake.Settings(options: json("{}")).goal, 2000)
        let t0 = date("2026-12-08T09:00:00Z")
        var w = WaterIntake.fresh(nil, settings: settings, now: t0, calendar: utc)
        XCTAssertFalse(w.tick(settings: settings, now: t0.addingTimeInterval(1799), calendar: utc))
        XCTAssertTrue(w.tick(settings: settings, now: t0.addingTimeInterval(1800), calendar: utc))
        XCTAssertFalse(w.tick(settings: settings, now: t0.addingTimeInterval(1801), calendar: utc), "the next one is 30 min later")
        w.add(1000, settings: settings, now: t0.addingTimeInterval(1900), calendar: utc)
        XCTAssertFalse(w.tick(settings: settings, now: t0.addingTimeInterval(9000), calendar: utc), "no reminder once the goal is met")
        let tomorrow = WaterIntake.fresh(w, settings: settings, now: t0.addingTimeInterval(86400), calendar: utc)
        XCTAssertEqual(tomorrow.total, 0)
    }

    func testPomodoroPlanParsing() {
        let parsed = PomodoroPlan.parse("25 focus, 5 break; focus 50 min\n15 long")
        XCTAssertEqual(parsed.steps?.map(\.kind), [.focus, .break, .focus, .long])
        XCTAssertEqual(parsed.steps?.map(\.length), [1500, 300, 3000, 900])
        XCTAssertEqual(PomodoroPlan.parse("f 1, b 1, l 2").steps?.map(\.kind), [.focus, .break, .long])
        XCTAssertEqual(PomodoroPlan.parse("25 focus, lunch").bad, "lunch")
        XCTAssertNil(PomodoroPlan.parse("").steps)
        let plan = PomodoroPlan(options: json(#"{"focus":50,"break":10,"longEvery":2,"longBreak":20}"#))
        XCTAssertEqual(plan.steps.map(\.kind), [.focus, .break, .focus, .long])
        XCTAssertEqual(plan.steps.map(\.length), [3000, 600, 3000, 1200])
        XCTAssertEqual(PomodoroPlan(options: json("{}")).steps.map(\.length), [1500, 300])
        XCTAssertEqual(PomodoroPlan(options: json(#"{"sequence":"oops"}"#)).bad, "oops")
    }

    func testPomodoroRunsStepsRoundsAndRestart() {
        let plan = PomodoroPlan(options: json(#"{"sequence":"1 focus, 1 break","rounds":2}"#))
        let t0 = date("2026-12-08T09:00:00Z")
        var p = Pomodoro.load(nil, plan: plan, now: t0, calendar: utc)
        XCTAssertEqual(p.label(plan: plan), "Focus")
        p.toggle(plan: plan, at: t0)
        XCTAssertNil(p.tick(plan: plan, at: t0.addingTimeInterval(59), calendar: utc))
        let first = p.tick(plan: plan, at: t0.addingTimeInterval(60), calendar: utc)!
        XCTAssertEqual(first.message, "Time for a break")
        XCTAssertEqual(first.focusMinutes, 1)
        XCTAssertEqual(p.count, 1)
        XCTAssertTrue(p.isRunning, "the break starts on its own")
        XCTAssertEqual(p.tick(plan: plan, at: t0.addingTimeInterval(120), calendar: utc)?.message, "Back to focus")
        _ = p.tick(plan: plan, at: t0.addingTimeInterval(180), calendar: utc)
        let last = p.tick(plan: plan, at: t0.addingTimeInterval(240), calendar: utc)!
        XCTAssertTrue(last.finished)
        XCTAssertEqual(last.message, "Sequence finished, well done")
        XCTAssertFalse(p.isRunning, "the timer stops after the last round")
        XCTAssertEqual(p.count, 2)

        p.skip(plan: plan, at: t0)
        XCTAssertEqual(p.step, 1)
        XCTAssertFalse(p.isRunning)
        p.restart(plan: plan)
        XCTAssertEqual(p.step, 0, "↺ on a step that has not started goes back to the start")

        let tap = PomodoroPlan(options: json(#"{"tapToStart":true}"#))
        var q = Pomodoro.load(nil, plan: tap, now: t0, calendar: utc)
        q.toggle(plan: tap, at: t0)
        _ = q.tick(plan: tap, at: t0.addingTimeInterval(1500), calendar: utc)
        XCTAssertFalse(q.isRunning, "with tap-to-start the next step waits for ▶")

        let changed = Pomodoro.load(p, plan: PomodoroPlan(options: json(#"{"focus":30}"#)), now: t0, calendar: utc)
        XCTAssertEqual(changed.left, 1800, "a new sequence starts from the beginning")
        let nextDay = Pomodoro.load(p, plan: plan, now: t0.addingTimeInterval(86400), calendar: utc)
        XCTAssertEqual(nextDay.count, 0)
    }

    func testFocusHistoryKeepsAWeek() {
        let now = date("2026-12-08T15:00:00Z")
        var h = FocusHistory(minutes: ["2026-11-01": 99])
        h.add(minutes: 25, endedAt: now, now: now, calendar: utc)
        h.add(minutes: 25, endedAt: now.addingTimeInterval(-86400), now: now, calendar: utc)
        h.add(minutes: 25, endedAt: now.addingTimeInterval(-10 * 86400), now: now, calendar: utc)
        XCTAssertNil(h.minutes["2026-11-01"], "older days are dropped")
        XCTAssertEqual(h.values(now: now, live: 10.4, calendar: utc), [0, 0, 0, 0, 0, 25, 35])
    }
}

/// Timers live in the host's `HostLocalStore`: they survive a relaunch and two computers never share one.
final class TimerPersistenceTests: XCTestCase {
    private let hostA = HostID(String(repeating: "a", count: 64))
    private let hostB = HostID(String(repeating: "b", count: 64))

    private func layout(_ widgets: String) -> PanelLayout {
        PanelLayout(config: json(#"{"pages":[{"id":"time","title":"Time","widgets":[\#(widgets)]}]}"#))
    }

    @MainActor
    func testTimersSurviveARelaunchAndRingOnce() async throws {
        let suite = "ndp-s4-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let page = layout(#"{"id":"t1","type":"timer","options":{"label":"Tea","sound":true}},"#
            + #"{"id":"p1","type":"pomodoro","options":{"focus":1}},{"id":"fh","type":"focushistory"}"#)
        let t0 = date("2026-12-08T12:00:00Z")
        do {
            // First run of the app: start a 3-minute timer and a Pomodoro.
            let store = HostLocalStore(hostID: hostA, backend: UserDefaultsHostLocalState(defaults: defaults))
            let timerKey = WidgetKey(hostID: hostA, pageID: "time", widgetID: "t1")
            var timer = QuickTimer()
            timer.start(minutes: 3, at: t0)
            store.set(timer, for: TimeStoreKey.timer(timerKey))
            let pomodoroKey = WidgetKey(hostID: hostA, pageID: "time", widgetID: "p1")
            let plan = PomodoroPlan(options: json(#"{"focus":1}"#))
            var pomodoro = Pomodoro.load(nil, plan: plan, now: t0, calendar: utc)
            pomodoro.toggle(plan: plan, at: t0)
            store.set(pomodoro, for: TimeStoreKey.pomodoro(pomodoroKey))
            XCTAssertTrue(TimeAlarms.tick(layout: page, store: store, at: t0.addingTimeInterval(30), calendar: utc).isEmpty)
        }
        // The app is closed and opened again 2 minutes later: a new store reads the same record.
        let store = HostLocalStore(hostID: hostA, backend: UserDefaultsHostLocalState(defaults: defaults))
        let key = WidgetKey(hostID: hostA, pageID: "time", widgetID: "t1")
        let restored = try XCTUnwrap(store.value(QuickTimer.self, for: TimeStoreKey.timer(key)))
        XCTAssertEqual(restored.remaining(at: t0.addingTimeInterval(120)), 60, accuracy: 0.001)
        XCTAssertTrue(restored.isRunning, "still running after the relaunch")

        let pomodoroAlerts = TimeAlarms.tick(layout: page, store: store, at: t0.addingTimeInterval(120), calendar: utc)
        XCTAssertEqual(pomodoroAlerts.map(\.text), ["Time for a break"], "the focus step ended while the app was closed")
        XCTAssertEqual(store.value(FocusHistory.self, for: TimeStoreKey.focusHistory)?.minutes["2026-12-08"], 1)

        let alerts = TimeAlarms.tick(layout: page, store: store, at: t0.addingTimeInterval(181), calendar: utc)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts.first?.kind, .timer)
        XCTAssertEqual(alerts.first?.title, "⏳ Tea")
        XCTAssertEqual(alerts.first?.sound, true)
        XCTAssertTrue(TimeAlarms.tick(layout: page, store: store, at: t0.addingTimeInterval(182), calendar: utc).filter { $0.kind == .timer }.isEmpty,
                      "the alarm rings once")
    }

    @MainActor
    func testTwoComputersNeverShareATimer() async {
        let backend = InMemoryHostLocalState()
        let storeA = HostLocalStore(hostID: hostA, backend: backend)
        let storeB = HostLocalStore(hostID: hostB, backend: backend)
        // Both computers have a timer with the same page and widget ids.
        let page = layout(#"{"id":"t1","type":"timer"}"#)
        let keyA = WidgetKey(hostID: hostA, pageID: "time", widgetID: "t1")
        let keyB = WidgetKey(hostID: hostB, pageID: "time", widgetID: "t1")
        XCTAssertEqual(TimeStoreKey.timer(keyA), TimeStoreKey.timer(keyB), "the key within a host's store is the same…")
        let t0 = date("2026-12-08T12:00:00Z")
        var timer = QuickTimer()
        timer.start(minutes: 1, at: t0)
        storeA.set(timer, for: TimeStoreKey.timer(keyA))
        XCTAssertNil(storeB.value(QuickTimer.self, for: TimeStoreKey.timer(keyB)), "…but each host has its own store")
        XCTAssertEqual(TimeAlarms.tick(layout: page, store: storeA, at: t0.addingTimeInterval(61)).count, 1)
        XCTAssertTrue(TimeAlarms.tick(layout: page, store: storeB, at: t0.addingTimeInterval(61)).isEmpty)
        var counter = DailyCounter(day: "2026-12-08")
        counter.add(4, today: "2026-12-08", daily: true)
        storeB.set(counter, for: TimeStoreKey.counter(keyB))
        XCTAssertNil(storeA.value(DailyCounter.self, for: TimeStoreKey.counter(keyA)))
        storeA.removeAll()
        XCTAssertEqual(storeB.value(DailyCounter.self, for: TimeStoreKey.counter(keyB))?.n, 4, "forgetting one host keeps the other's")
    }

    @MainActor
    func testStackCardsAndWaterRemindersRunOffScreen() async {
        let store = HostLocalStore(hostID: hostA, backend: InMemoryHostLocalState())
        let page = layout(#"{"id":"s","type":"stack","options":{"widgets":[{"id":"c1","type":"timer"},{"id":"c2","type":"clock"}]}},"#
            + #"{"id":"w","type":"water-intake","options":{"reminderMinutes":1}}"#)
        let found = TimeAlarms.widgets(in: page, hostID: hostA, types: ["timer"])
        XCTAssertEqual(found.map(\.key.agentReference), ["time/s:c1"])
        let t0 = date("2026-12-08T12:00:00Z")
        XCTAssertTrue(TimeAlarms.tick(layout: page, store: store, at: t0, calendar: utc).isEmpty, "the first reading starts the reminders")
        XCTAssertEqual(TimeAlarms.tick(layout: page, store: store, at: t0.addingTimeInterval(60), calendar: utc).map(\.kind), [.water])
    }
}
