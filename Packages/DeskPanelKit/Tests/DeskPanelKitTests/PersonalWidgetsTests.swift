import Foundation
import XCTest
@testable import DeskPanelKit

// S4: personal widgets and the phone-side Note and Checklist writes (DB-13). The answers under
// Fixtures/stock-0.10.19/edits/ were recorded from an unmodified agent 0.10.19 (see docs/proof/s4/README.md).

private func json(_ text: String) -> JSONValue {
    try! JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
}

final class WidgetEditsTests: XCTestCase {
    func testPathsCarryTheVersionAndEncodeTheText() {
        XCTAssertEqual(WidgetEdits.notePath(page: "home", widget: "n1", text: "Buy milk & eggs", version: "639013622834500000"),
                       "/api/widget/home/n1/note?text=Buy%20milk%20%26%20eggs&version=639013622834500000")
        XCTAssertEqual(WidgetEdits.checklistPath(page: "a b", widget: "c/1", op: .add(text: "Stretch"), version: "7"),
                       "/api/widget/a%20b/c%2F1/checklist?op=add&version=7&text=Stretch")
        XCTAssertEqual(WidgetEdits.checklistPath(page: "p", widget: "c", op: .rename(index: 1, text: "Run", expect: "Walk"), version: "7"),
                       "/api/widget/p/c/checklist?op=rename&version=7&index=1&text=Run&expect=Walk")
        XCTAssertEqual(WidgetEdits.checklistPath(page: "p", widget: "c", op: .remove(index: 0, expect: "Walk"), version: "7"),
                       "/api/widget/p/c/checklist?op=remove&version=7&index=0&expect=Walk")
        XCTAssertTrue(WidgetEdits.canEdit(widgetID: "n1"))
        XCTAssertFalse(WidgetEdits.canEdit(widgetID: "stack:n1"), "a Smart Stack card has no place of its own")
    }

    func testRecordedAnswers() throws {
        XCTAssertEqual(WidgetEdits.result(status: 200, body: try Fixture.data("stock-0.10.19/edits/note-saved.json")),
                       .saved(version: try savedVersion("note-saved"), items: nil))
        let checklist = WidgetEdits.result(status: 200, body: try Fixture.data("stock-0.10.19/edits/checklist-saved.json"))
        guard case let .saved(_, items) = checklist else { return XCTFail("\(checklist)") }
        XCTAssertEqual(items, ["Water the plants", "Stretch", "Inbox zero", "Read 20 pages"])
        XCTAssertEqual(WidgetEdits.result(status: 409, body: try Fixture.data("stock-0.10.19/edits/note-conflict.json")), .conflict)
        XCTAssertEqual(WidgetEdits.result(status: 409, body: try Fixture.data("stock-0.10.19/edits/checklist-changed.json")), .conflict)
        XCTAssertEqual(WidgetEdits.result(status: 400, body: try Fixture.data("stock-0.10.19/edits/checklist-no-version.json")),
                       .refused("version is missing"))
        XCTAssertEqual(WidgetEdits.result(status: 404, body: Data(#"{"error":"widget not found"}"#.utf8)), .gone)
    }

    private func savedVersion(_ name: String) throws -> String {
        let value = try JSONDecoder().decode(JSONValue.self, from: Fixture.data("stock-0.10.19/edits/\(name).json"))
        return try XCTUnwrap(value["version"]?.stringValue)
    }

    @MainActor
    func testANoteIsSentOnceWithTheLoadedVersion() async throws {
        let host = FakeServiceHost()
        host.answer = { _ in (200, Data(#"{"version":"8"}"#.utf8)) }
        let result = try await WidgetEdits.saveNote(host, page: "home", widget: "n1", text: "Hi", version: "7")
        XCTAssertEqual(result, .saved(version: "8", items: nil))
        XCTAssertEqual(host.posts, ["/api/widget/home/n1/note?text=Hi&version=7"])
        let tooLong = try await WidgetEdits.saveNote(host, page: "home", widget: "n1", text: String(repeating: "x", count: 501), version: "8")
        XCTAssertEqual(tooLong, .refused("A note holds at most 500 characters."))
        XCTAssertEqual(host.posts.count, 1, "a refused text is not sent")
    }

    @MainActor
    func testAConflictIsReportedAndNotRetried() async throws {
        let host = FakeServiceHost()
        host.answer = { _ in (409, Data(#"{"error":"the settings changed"}"#.utf8)) }
        let result = try await WidgetEdits.saveNote(host, page: "home", widget: "n1", text: "Mine", version: "7")
        XCTAssertEqual(result, .conflict)
        XCTAssertEqual(host.posts.count, 1, "a 409 is not sent again over newer settings")
    }

    @MainActor
    func testALostAnswerIsNeverRetried() async throws {
        let host = FakeServiceHost()
        host.answer = { _ in throw HostCommandError.noAnswer }
        do {
            _ = try await WidgetEdits.editChecklist(host, page: "p", widget: "c", op: .add(text: "Run"), version: "7")
            XCTFail("no answer")
        } catch {
            XCTAssertEqual(error as? WidgetEditError, .unknownOutcome)
        }
        XCTAssertEqual(host.posts.count, 1, "the add may have been stored: it is not sent again")
        host.answer = { _ in throw HostCommandError.noAddress }
        do {
            _ = try await WidgetEdits.saveNote(host, page: "p", widget: "n", text: "x", version: "7")
            XCTFail("no address")
        } catch {
            XCTAssertEqual(error as? WidgetEditError, .notSent)
        }
    }

    @MainActor
    func testChecklistTextIsCheckedBeforeSending() async throws {
        let host = FakeServiceHost()
        let bad = try await WidgetEdits.editChecklist(host, page: "p", widget: "c", op: .add(text: "two\nlines"), version: "7")
        XCTAssertEqual(bad, .refused("An item cannot hold a line break."))
        let empty = try await WidgetEdits.editChecklist(host, page: "p", widget: "c", op: .rename(index: 0, text: "  ", expect: "a"), version: "7")
        XCTAssertEqual(empty, .refused("An item needs some text."))
        XCTAssertTrue(host.posts.isEmpty)
    }

    @MainActor
    func testAfterAConflictTheEditorReadsTheComputersListWithoutApplyingIt() async throws {
        let host = FakeServiceHost()
        host.readAnswer = { path in
            XCTAssertEqual(path, "/api/config")
            return (200, try Fixture.data("stock-0.10.19/edits/config-after-edits.json"))
        }
        let read = await WidgetEdits.readWidget(host, page: "s4", widget: "list")
        let (version, options) = try XCTUnwrap(read)
        XCTAssertFalse(version.isEmpty)
        XCTAssertEqual(ChecklistItems.read(options?["items"]), ["Water the plants", "Stretch", "Inbox zero", "Read 20 pages"])
        let memo = await WidgetEdits.readWidget(host, page: "s4", widget: "memo")
        XCTAssertEqual(NoteOptions.text(try XCTUnwrap(memo?.options)), "Call the plumber")
        let gone = await WidgetEdits.readWidget(host, page: "s4", widget: "gone")
        XCTAssertNotNil(gone, "the config was read")
        XCTAssertNil(gone?.options, "but has no such widget")
    }

    func testOverrideShowsTheSavedValueUntilTheConfigChanges() {
        let saved = WidgetEditOverride(base: "7", version: "8", value: "new")
        XCTAssertEqual(WidgetEditOverride.effective(saved, loaded: "old", configVersion: "7").value, "new")
        XCTAssertEqual(WidgetEditOverride.effective(saved, loaded: "old", configVersion: "7").version, "8",
                       "the next write goes over the version the agent returned")
        XCTAssertEqual(WidgetEditOverride.effective(saved, loaded: "newest", configVersion: "9").value, "newest")
        XCTAssertEqual(WidgetEditOverride<String>.effective(nil, loaded: "old", configVersion: "7").version, "7")
    }
}

final class ChecklistRulesTests: XCTestCase {
    func testItemsAreReadAsTheAgentReadsThem() {
        XCTAssertEqual(ChecklistItems.read(nil), ChecklistItems.defaults)
        XCTAssertEqual(ChecklistItems.read(json(#"[" a ", 2, true, null, ["x"], {"y":1}, ""]"#)), ["a", "2", "true"])
        XCTAssertEqual(ChecklistItems.read(.string("one\n\n two ")), ["one", "two"])
        XCTAssertEqual(ChecklistItems.read(.number(3)), ChecklistItems.defaults)
    }

    func testTicksFollowTheirItems() {
        XCTAssertEqual(ChecklistItems.remapTicks(before: ["a", "b", "c"], done: [1, 2], after: ["b", "c"]), [0, 1])
        XCTAssertEqual(ChecklistItems.remapTicks(before: ["a", "b"], done: [1], after: ["a", "B"]), [], "a tick on an item renamed elsewhere goes with its old text")
        XCTAssertEqual(ChecklistItems.remapTicks(before: ["x", "a", "x"], done: [2], after: ["a", "x", "x"]), [2],
                       "the second of two twins stays the second")
        XCTAssertEqual(ChecklistItems.remapTicks(before: ["a"], done: [5, -1], after: ["a"]), [])
    }

    func testDailyTicksAndOwnEdits() {
        let items = ["a", "b", "c"]
        var ticks = ChecklistTicks(day: "2026-12-07", done: [0], items: items)
        XCTAssertEqual(ticks.current(items: items, today: "2026-12-08", daily: true).done, [])
        XCTAssertEqual(ticks.current(items: items, today: "2026-12-08", daily: false).done, [0])
        ticks.toggle(2, items: items, today: "2026-12-07", daily: true)
        XCTAssertEqual(ticks.done, [0, 2])
        ticks.applyOwnEdit(.remove(index: 1, expect: "b"), before: items, after: ["a", "c"])
        XCTAssertEqual(ticks.done, [0, 1], "the tick below a removed row moves up")
        ticks.applyOwnEdit(.rename(index: 1, text: "C", expect: "c"), before: ["a", "c"], after: ["a", "C"])
        XCTAssertEqual(ticks.done, [0, 1], "a renamed row keeps its tick")
    }

    func testNotePrefixKeepsWholeCharactersWithinTheLimit() {
        let emoji = String(repeating: "😀", count: 300) // 600 UTF-16 units
        XCTAssertEqual(WidgetEdits.notePrefix(emoji).utf16.count, 500)
        XCTAssertEqual(WidgetEdits.notePrefix("a" + emoji).utf16.count, 499, "a character is never split")
        XCTAssertEqual(WidgetEdits.notePrefix("short"), "short")
    }

    func testNoteOptions() {
        XCTAssertEqual(NoteOptions.text(json(#"{"text":"Hi"}"#)), "Hi")
        XCTAssertEqual(NoteOptions.text(json("{}")), "")
        XCTAssertEqual(NoteOptions.color(json("{}")), "#fbbf24")
        XCTAssertEqual(NoteOptions.size(for: "short"), 15)
        XCTAssertEqual(NoteOptions.size(for: String(repeating: "x", count: 200)), 6.5)
    }
}

final class PersonalRulesTests: XCTestCase {
    func testBreathePatterns() {
        let box = BreathePattern(options: json("{}"))
        XCTAssertEqual(box.cycle, 16)
        XCTAssertEqual(box.position(elapsed: 0).phase, .inhale)
        XCTAssertEqual(box.position(elapsed: 5).phase, .hold)
        XCTAssertEqual(box.position(elapsed: 5).left, 3)
        let relax = BreathePattern(options: json(#"{"pattern":"relax"}"#))
        XCTAssertEqual(relax.position(elapsed: 12).phase, .exhale)
        XCTAssertEqual(relax.position(elapsed: 19.5).index, 0, "a new cycle")
    }

    func testQuotes() {
        let own = Quotes.list(json(#"{"quotes":["Ship it — Me","No author"]}"#))
        XCTAssertEqual(own.map(\.text), ["Ship it", "No author"])
        XCTAssertEqual(own.map(\.author), ["Me", ""])
        XCTAssertEqual(Quotes.list(json("{}")).count, 22)
        XCTAssertEqual(Quotes.minutes(json(#"{"minutes":0}"#)), 30)
        let now = Date(timeIntervalSince1970: 1800 * 5)
        XCTAssertEqual(Quotes.index(count: 3, minutes: 30, taps: 0, now: now), 2)
        XCTAssertEqual(Quotes.index(count: 3, minutes: 30, taps: 1, now: now), 0, "a tap shows the next")
    }

    func testPetMoodPriorities() {
        let options = PetOptions(options: json("{}"))
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var pet = PetBrain(options: options, born: t0)
        XCTAssertEqual(pet.mood(at: t0).mood, .idle)
        XCTAssertEqual(pet.mood(at: t0.addingTimeInterval(301)).mood, .sleepy, "asleep after five quiet minutes")

        var raw = PetRawSignals()
        raw.sessions = [("s1", "busy")]
        raw.cpu = 20
        pet.read(raw, at: t0.addingTimeInterval(302))
        XCTAssertEqual(pet.mood(at: t0.addingTimeInterval(302)).reason, "ai-busy")
        raw.cpu = 95
        pet.read(raw, at: t0.addingTimeInterval(303))
        XCTAssertEqual(pet.mood(at: t0.addingTimeInterval(303)).mood, .hot, "a hot computer wins over a busy session")
        raw.cpu = 10
        raw.sessions = [("s1", "idle")]
        pet.read(raw, at: t0.addingTimeInterval(304))
        XCTAssertEqual(pet.mood(at: t0.addingTimeInterval(305)).reason, "ai-done")
        XCTAssertEqual(pet.mood(at: t0.addingTimeInterval(313)).reason, "free", "the cheer lasts eight seconds")
        raw.prChecks = ["PENDING"]
        pet.read(raw, at: t0.addingTimeInterval(320))
        raw.prChecks = ["SUCCESS", "SUCCESS"]
        pet.read(raw, at: t0.addingTimeInterval(321))
        XCTAssertEqual(pet.mood(at: t0.addingTimeInterval(321)).reason, "ci-passed")
        raw.approvalPending = true
        pet.read(raw, at: t0.addingTimeInterval(322))
        XCTAssertEqual(pet.mood(at: t0.addingTimeInterval(322)).mood, .surprised)
        pet.poke(at: t0.addingTimeInterval(323), random: 0.6)
        XCTAssertEqual(pet.mood(at: t0.addingTimeInterval(323)).mood, .love, "a tap's face wins for a moment")
        XCTAssertEqual(pet.mood(at: t0.addingTimeInterval(325)).mood, .surprised)

        let quiet = PetOptions(options: json(#"{"reactAi":false,"cpuHigh":200,"sleepAfter":0}"#))
        XCTAssertEqual(quiet.cpuHigh, 100)
        XCTAssertEqual(quiet.sleepAfter, 60)
        XCTAssertFalse(quiet.reactAi)
    }

    func testPetReadsTheHostsState() throws {
        let state = try AgentStateDecoder.decode(AgentState.self, from: Data(
            #"{"pc":{"cpu":12,"ramUsedGb":15,"ramTotalGb":16,"gpus":[{"temp":60},{"temp":82}]}}"#.utf8))
        let work = json(#"{"sessions":[{"id":"a","status":"waiting"}],"github":{"myPrs":[{"ci":"failure"}]}}"#)
        let quotas = json(#"{"providers":[{"limits":[{"percent":40},{"percent":93}]}]}"#)
        let raw = PetRawSignals(state: state, work: work, approvalsWaiting: false, quotas: quotas, musicPlaying: false,
                                options: PetOptions(options: json("{}")))
        XCTAssertEqual(raw.cpu, 12)
        XCTAssertEqual(raw.ram!, 93.75, accuracy: 0.01)
        XCTAssertEqual(raw.gpuTemp, 82)
        XCTAssertEqual(raw.sessions?.map(\.status), ["waiting"])
        XCTAssertEqual(raw.prChecks, ["failure"])
        XCTAssertEqual(raw.quotaMax, 93)
        XCTAssertEqual(PetBrain.worstCi(["failure", "SUCCESS"]), "FAILURE")
    }
}
