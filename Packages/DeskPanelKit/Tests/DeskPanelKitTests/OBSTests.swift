import Foundation
import XCTest
@testable import DeskPanelKit

// S10 OBS. Fixtures/synthetic/obs/ are written from the agent 0.10.19 records (ObsMonitor.cs, ObsMonitor.Controls.cs)
// and the obs-websocket shapes it passes through: no OBS Studio was connected to produce them.

final class OBSTests: XCTestCase {
    func testStatusDecodes() throws {
        let status = try JSONDecoder().decode(ObsStatus.self, from: Fixture.data("synthetic/obs/obs-status.json"))
        XCTAssertTrue(status.enabled)
        XCTAssertTrue(status.control)
        XCTAssertTrue(status.snapshot.connected)
        XCTAssertTrue(status.snapshot.streaming)
        XCTAssertEqual(status.snapshot.streamMs, 754_000)
        XCTAssertEqual(status.snapshot.scene, "Desk")
        XCTAssertEqual(status.snapshot.scenes.count, 4)
        XCTAssertEqual(status.snapshot.micMuted, false)
        XCTAssertNil(ObsRules.unavailable(status))

        let off = try JSONDecoder().decode(ObsStatus.self, from: Fixture.data("synthetic/obs/obs-status-disabled.json"))
        XCTAssertEqual(ObsRules.unavailable(off), "Turn on OBS in the computer's settings (General › OBS).")
        let error = try JSONDecoder().decode(ObsStatus.self, from: Fixture.data("synthetic/obs/obs-status-error.json"))
        XCTAssertEqual(ObsRules.unavailable(error), "OBS is not running or its WebSocket server is off")
        XCTAssertNil(error.snapshot.micMuted, "no mic input: no mic button")
    }

    func testDeckDecodes() throws {
        let deck = try JSONDecoder().decode(ObsDeck.self, from: Fixture.data("synthetic/obs/controls-obs.json"))
        XCTAssertTrue(deck.connected)
        XCTAssertEqual(deck.inputs.map(\.id), ["Mic/Aux", "Desktop Audio", "Music", "Webcam"])
        XCTAssertEqual(deck.inputs[0].volume, 85)
        XCTAssertNil(deck.inputs[3].volume, "an input without audio has no fader")
        XCTAssertNil(deck.inputs[3].muted)
        XCTAssertEqual(deck.sources, [ObsSource(id: 1, name: "Webcam", enabled: true), ObsSource(id: 2, name: "Display capture", enabled: true),
                                      ObsSource(id: 3, name: "Overlay", enabled: false)])
        XCTAssertEqual(deck.transitions, ["Fade", "Cut", "Stinger"])
        XCTAssertEqual(deck.transition, "Fade")
        XCTAssertEqual(deck.duration, 300)
        XCTAssertTrue(deck.replayAvailable)
        XCTAssertEqual(deck.replayActive, false)
        XCTAssertFalse(deck.cameraAvailable)
        XCTAssertNil(deck.cameraActive)
        XCTAssertNil(ObsRules.unavailable(deck))

        let off = try JSONDecoder().decode(ObsDeck.self, from: Fixture.data("synthetic/obs/controls-obs-disconnected.json"))
        XCTAssertEqual(ObsRules.unavailable(off), "OBS is not running or its WebSocket server is off")
        let loading = try JSONDecoder().decode(ObsDeck.self, from: Fixture.data("synthetic/obs/controls-obs-loading.json"))
        XCTAssertTrue(loading.loading)
        XCTAssertEqual(ObsRules.unavailable(loading), "Discovering OBS controls; waiting for OBS")
    }

    func testCommandPaths() {
        XCTAssertEqual(ObsCommand.toggleRecord.path, "/api/obs/record")
        XCTAssertEqual(ObsCommand.toggleRecordPause.path, "/api/obs/pause")
        XCTAssertEqual(ObsCommand.toggleStream.path, "/api/obs/stream")
        XCTAssertEqual(ObsCommand.toggleMic.path, "/api/obs/mic")
        XCTAssertEqual(ObsCommand.scene("Screen share").path, "/api/obs/scene?scene=Screen%20share")
        XCTAssertFalse(ObsCommand.scene("x").isDeck)
        XCTAssertEqual(ObsCommand.deckVolume(input: "Mic/Aux", percent: 140).path, "/api/controls/obs/volume?id=Mic%2FAux&value=100")
        XCTAssertEqual(ObsCommand.deckMute(input: "Mic/Aux", muted: true).path, "/api/controls/obs/mute?id=Mic%2FAux&enabled=true")
        XCTAssertEqual(ObsCommand.deckSource(id: 3, visible: true).path, "/api/controls/obs/source?id=3&enabled=true")
        XCTAssertEqual(ObsCommand.deckScene("BRB").path, "/api/controls/obs/scene?id=BRB")
        XCTAssertEqual(ObsCommand.deckTransition("Fade").path, "/api/controls/obs/transition?id=Fade")
        XCTAssertEqual(ObsCommand.deckDuration(ms: 20).path, "/api/controls/obs/duration?value=50")
        XCTAssertEqual(ObsCommand.deckSaveReplay.path, "/api/controls/obs/save-replay")
        XCTAssertEqual(ObsCommand.deckCamera.path, "/api/controls/obs/camera")
        XCTAssertTrue(ObsCommand.deckRecord.isDeck)
        XCTAssertEqual(ObsRules.durationStep(333), 350)
        XCTAssertEqual(ObsRules.durationStep(99_999), 10_000)
    }

    func testTimersCountOnFromTheLastAnswer() {
        XCTAssertEqual(ObsRules.elapsed(ms: 61_000, running: true, receivedAt: 10, now: 12.5), 63_500)
        XCTAssertEqual(ObsRules.elapsed(ms: 61_000, running: true, paused: true, receivedAt: 10, now: 12.5), 61_000)
        XCTAssertEqual(ObsRules.elapsed(ms: 61_000, running: false, receivedAt: 10, now: 12.5), 61_000)
        XCTAssertEqual(ObsRules.clock(61_234), "1:01")
        XCTAssertEqual(ObsRules.clock(3_754_000), "1:02:34")
        XCTAssertEqual(ObsRules.clock(-5), "0:00")
    }

    @MainActor
    func testLegacyRefusalShowsTheAgentsReasonAndDeckRefusalToo() async throws {
        let host = FakeServiceHost()
        let client = ServiceClient(host: host)
        host.answer = { path in
            path.hasPrefix("/api/obs/")
                ? (400, try Fixture.data("synthetic/obs/obs-refused-400.json"))
                : (200, try Fixture.data("synthetic/obs/controls-obs-refused.json"))
        }
        do {
            try await client.action(ObsCommand.scene("Camera").path)
            XCTFail("refused")
        } catch let error as ServiceError {
            XCTAssertEqual(error.message, "controlling OBS is turned off in the widget's settings")
        }
        do {
            try await client.deckAction(ObsCommand.deckScene("Camera").path)
            XCTFail("refused")
        } catch let error as ServiceError {
            XCTAssertEqual(error.message, "Enable OBS control in the widget's desktop settings")
        }
        XCTAssertEqual(host.posts, ["/api/obs/scene?scene=Camera", "/api/controls/obs/scene?id=Camera"])
    }
}
