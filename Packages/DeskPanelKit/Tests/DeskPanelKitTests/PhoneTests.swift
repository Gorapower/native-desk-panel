@testable import DeskPanelKit
import XCTest

// S16: Wake-on-LAN, the battery report and reminders, haptics and dictation.

// MARK: - Doubles

@MainActor
final class FakePhoneHost: PhoneHost {
    var credentials: HostCredentials
    var online = true
    var commands: [String] = []
    var commandStatus = 200
    var macsAnswer: (Int, String) = (200, #"{"macs":[]}"#)
    var reads: [String] = []
    var stored: [[String]] = []

    init(_ credentials: HostCredentials) { self.credentials = credentials }

    func isAnswering(at date: Date) -> Bool { online }

    func sendCommand(_ path: String) async throws -> Data {
        commands.append(path)
        guard commandStatus == 200 else { throw HostCommandError.refused(status: commandStatus) }
        return Data()
    }

    func serviceRead(_ path: String, timeout: TimeInterval) async throws -> (status: Int, body: Data) {
        reads.append(path)
        return (macsAnswer.0, Data(macsAnswer.1.utf8))
    }

    func storeMACs(_ macs: [String]) {
        stored.append(macs)
        credentials.macs = macs
    }
}

@MainActor
final class FakePhoneDevice: PhoneDevice {
    var reading: BatteryReading? = BatteryReading(level: 57, plugged: true)
    var links: [LANLink] = [LANLink(interface: "en0", address: "192.168.1.40", prefixLength: 24)]
    /// Destinations that fail, with the errno.
    var failing: [WakeDestination.Kind: Int32] = [:]
    var sent: [(WakeDestination, [UInt8])] = []

    func battery() -> BatteryReading? { reading }
    func lanLinks() -> [LANLink] { links }

    func sendWake(_ packet: [UInt8], to destination: WakeDestination) -> WakeSendError? {
        if let code = failing[destination.kind] { return WakeSendError(call: "sendto", code: code) }
        sent.append((destination, packet))
        return nil
    }
}

@MainActor
final class FakeHaptics: HapticHardware {
    let supportsHaptics: Bool
    var ticks = 0
    var patterns: [VibrationPattern] = []

    init(supportsHaptics: Bool) { self.supportsHaptics = supportsHaptics }
    func playTick() { ticks += 1 }
    func play(_ pattern: VibrationPattern) { patterns.append(pattern) }
}

/// A recognizer the test drives: it records what was asked and the test sends the events.
@MainActor
final class ScriptedRecognizer: SpeechRecognizing {
    var isAvailable = true
    var startResult = true
    var started: [(language: String?, onDevice: Bool)] = []
    var stops = 0
    var cancels = 0
    private var events: (@MainActor (SpeechEvent) -> Void)?

    func start(language: String?, onDevice: Bool, events: @escaping @MainActor (SpeechEvent) -> Void) -> Bool {
        started.append((language, onDevice))
        self.events = events
        return startResult
    }

    func stop() { stops += 1 }
    func cancel() { cancels += 1 }
    func emit(_ event: SpeechEvent) { events?(event) }
}

@MainActor
final class RecordingSender: DictationSender {
    var paths: [String] = []
    var answer: (Int, String) = (200, #"{"ok":true}"#)
    var throwing: Error?
    var delay: UInt64 = 0

    func sendCommandAnswer(_ path: String, timeout: TimeInterval) async throws -> (status: Int, body: Data) {
        paths.append(path)
        if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
        if let throwing { throw throwing }
        return (answer.0, Data(answer.1.utf8))
    }
}

// MARK: - Wake-on-LAN

final class WakeOnLanTests: XCTestCase {
    func testMagicPacketIsSixFFThenTheMACSixteenTimes() {
        let mac: [UInt8] = [0x02, 0x00, 0x00, 0x00, 0x00, 0x01]
        let packet = WakePacket.build(mac)
        XCTAssertEqual(packet.count, 102)
        XCTAssertEqual(Array(packet.prefix(6)), [UInt8](repeating: 0xFF, count: 6))
        for i in 0..<16 { XCTAssertEqual(Array(packet[(6 + i * 6)..<(12 + i * 6)]), mac) }
        XCTAssertEqual(WakePacket.port, 9)
    }

    func testParsesTheThreeMACFormsAndRefusesTheRest() {
        let expected: [UInt8] = [0xAA, 0xBB, 0xCC, 0x0D, 0xEE, 0xFF]
        XCTAssertEqual(WakePacket.parseMAC("AA:BB:CC:0D:EE:FF"), expected)
        XCTAssertEqual(WakePacket.parseMAC(" aa-bb-cc-0d-ee-ff "), expected)
        XCTAssertEqual(WakePacket.parseMAC("AABBCC0DEEFF"), expected)
        for bad in ["", "AA:BB:CC:DD:EE", "AA:BB:CC:DD:EE:FF:00", "GG:BB:CC:DD:EE:FF", "00:00:00:00:00:00",
                    "FF:FF:FF:FF:FF:FF", "AA:BB:CC:DD:EE:F", "ＡA:BB:CC:DD:EE:FF"] {
            XCTAssertNil(WakePacket.parseMAC(bad), bad)
        }
        XCTAssertEqual(WakePacket.format(expected), "AA:BB:CC:0D:EE:FF")
    }

    func testReportedMACsAreCleanedDedupedAndCappedAtFour() {
        XCTAssertEqual(WakePacket.macs(from: ["aa-bb-cc-dd-ee-01", "AA:BB:CC:DD:EE:01", "junk", "00:00:00:00:00:00",
                                              "AA:BB:CC:DD:EE:02", "AA:BB:CC:DD:EE:03", "AA:BB:CC:DD:EE:04",
                                              "AA:BB:CC:DD:EE:05"]),
                       ["AA:BB:CC:DD:EE:01", "AA:BB:CC:DD:EE:02", "AA:BB:CC:DD:EE:03", "AA:BB:CC:DD:EE:04"])
        // nothing usable is no new information: the stored list stays
        XCTAssertNil(WakePacket.macs(from: [String]?.none))
        XCTAssertNil(WakePacket.macs(from: []))
        XCTAssertNil(WakePacket.macs(from: ["junk"]))
    }

    func testStockClaimCarriesTheMACIntoTheCredentials() throws {
        let answer = try JSONDecoder().decode(ClaimAnswer.self, from: Fixture.data("stock-0.10.19/pair-claim-200.json"))
        let link = PairLink(computerName: "fixture-linux-pc", fingerprint: Fixture.stockFingerprint, port: 18766,
                            hosts: ["192.168.1.20"], code: "s4KNrhfi6PTg4qsgtYeXtw")
        let credentials = try answer.credentials(for: link)
        XCTAssertEqual(credentials.macs, ["02:00:00:00:00:01"])
    }

    func testStockWakeMACsAnswerAndChargeStatus() throws {
        let macs = try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("stock-0.10.19/phone/wake-macs.json"))
        XCTAssertEqual(WakePacket.macs(from: macs), ["02:00:00:00:00:01"])
        let charge = try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("stock-0.10.19/phone/charge-after-report.json"))
        XCTAssertEqual(charge["phone"]?["level"]?.doubleValue, 63)
        XCTAssertEqual(charge["phone"]?["plugged"]?.boolValue, true)
    }

    func testCredentialsStoredBeforeMACsDecodeWithNone() throws {
        let old = #"{"name":"Desk","hosts":["192.168.1.20"],"port":18766,"token":"FIXTURE-TOKEN-x","fingerprint":"ab","pairedAt":0}"#
        let decoded = try JSONDecoder().decode(HostCredentials.self, from: Data(old.utf8))
        XCTAssertEqual(decoded.macs, [])
        var withMACs = decoded
        withMACs.macs = ["02:00:00:00:00:01"]
        let again = try JSONDecoder().decode(HostCredentials.self, from: JSONEncoder().encode(withMACs))
        XCTAssertEqual(again.macs, ["02:00:00:00:00:01"])
    }

    func testOnlyTheComputersOwnNetworksAreUsed() {
        let home = LANLink(interface: "en0", address: "192.168.1.40", prefixLength: 24)
        let cafe = LANLink(interface: "en1", address: "10.0.5.7", prefixLength: 24)
        XCTAssertEqual(WakePlan.linksOnOwnNetwork(verified: ["192.168.1.20", "100.101.102.103", "desk.local"],
                                                  links: [home, cafe]), [home])
        XCTAssertEqual(WakePlan.linksOnOwnNetwork(verified: ["192.168.2.20"], links: [home, cafe]), [])
        // a /22 holds 192.168.2.20 too
        let wide = LANLink(interface: "en0", address: "192.168.1.40", prefixLength: 22)
        XCTAssertEqual(WakePlan.linksOnOwnNetwork(verified: ["192.168.2.20"], links: [wide]), [wide])
    }

    func testSubnetBroadcastAddresses() {
        XCTAssertEqual(WakePlan.subnetBroadcast(LANLink(interface: "en0", address: "192.168.1.40", prefixLength: 24)), "192.168.1.255")
        XCTAssertEqual(WakePlan.subnetBroadcast(LANLink(interface: "en0", address: "10.1.2.3", prefixLength: 22)), "10.1.3.255")
        XCTAssertEqual(WakePlan.subnetBroadcast(LANLink(interface: "en0", address: "172.16.0.9", prefixLength: 16)), "172.16.255.255")
        XCTAssertNil(WakePlan.subnetBroadcast(LANLink(interface: "en0", address: "10.0.0.1", prefixLength: 31)))
    }

    func testDestinationsAreBroadcastsThenTheComputersOwnAddress() {
        let home = LANLink(interface: "en0", address: "192.168.1.40", prefixLength: 24)
        let list = WakePlan.destinations(verified: ["192.168.1.20", "100.64.0.9"], links: [home])
        XCTAssertEqual(list.map(\.address), ["255.255.255.255", "192.168.1.255", "192.168.1.20"])
        XCTAssertEqual(list.map(\.kind), [.limitedBroadcast, .subnetBroadcast, .unicast])
        XCTAssertTrue(list.allSatisfy { $0.link == home })
    }

    func testBurstSendsThreeRoundsAndOneFailureNeverSkipsTheRest() async {
        let home = LANLink(interface: "en0", address: "192.168.1.40", prefixLength: 24)
        let destinations = WakePlan.destinations(verified: ["192.168.1.20"], links: [home])
        let macs = [[UInt8]([2, 0, 0, 0, 0, 1]), [UInt8]([2, 0, 0, 0, 0, 2])]
        var sent: [(WakeDestination, [UInt8])] = []
        var pauses = 0
        // as iOS answers broadcasts without the multicast entitlement: EHOSTUNREACH
        let outcome = await WakeBurst.run(macs: macs, destinations: destinations, send: { destination, packet in
            if destination.isBroadcast { return WakeSendError(call: "sendto", code: 65) }
            sent.append((destination, packet))
            return nil
        }, pause: { pauses += 1 })
        XCTAssertEqual(pauses, 2)
        XCTAssertEqual(sent.count, 3 * 2) // 3 rounds × 2 MACs to the one unicast address
        XCTAssertEqual(Set(sent.map { Array($0.1[6..<12]) }), Set(macs))
        XCTAssertEqual(outcome.sent[.unicast], 6)
        XCTAssertEqual(outcome.broadcasts, 0)
        XCTAssertTrue(outcome.broadcastBlocked)
        XCTAssertEqual(outcome.failures[.subnetBroadcast], [WakeSendError(call: "sendto", code: 65)])
    }

    func testBurstWithBroadcastsAllowedIsNotBlocked() async {
        let home = LANLink(interface: "en0", address: "192.168.1.40", prefixLength: 24)
        let destinations = WakePlan.destinations(verified: ["192.168.1.20"], links: [home])
        let outcome = await WakeBurst.run(macs: [[2, 0, 0, 0, 0, 1]], destinations: destinations,
                                          send: { _, _ in nil }, pause: {})
        XCTAssertEqual(outcome.total, 9)
        XCTAssertEqual(outcome.broadcasts, 6)
        XCTAssertFalse(outcome.broadcastBlocked)
    }

    func testCancelledPauseEndsTheBurstQuietly() async {
        let home = LANLink(interface: "en0", address: "192.168.1.40", prefixLength: 24)
        let destinations = WakePlan.destinations(verified: ["192.168.1.20"], links: [home])
        let outcome = await WakeBurst.run(macs: [[2, 0, 0, 0, 0, 1]], destinations: destinations,
                                          send: { _, _ in nil }, pause: { throw CancellationError() })
        XCTAssertEqual(outcome.total, 3) // the first round only
    }

    func testWakeButtonCooldownAndThreeMinuteWindow() {
        let start = Date(timeIntervalSince1970: 1000)
        var attempt = WakeAttempt()
        XCTAssertTrue(attempt.canSend(at: start))
        attempt.started(at: start)
        XCTAssertFalse(attempt.canSend(at: start.addingTimeInterval(9.9)))
        XCTAssertTrue(attempt.canSend(at: start.addingTimeInterval(10)))
        XCTAssertTrue(attempt.isWaking(at: start.addingTimeInterval(179)))
        XCTAssertFalse(attempt.failed(at: start.addingTimeInterval(179)))
        XCTAssertTrue(attempt.failed(at: start.addingTimeInterval(180)))
        attempt.reset()
        XCTAssertFalse(attempt.failed(at: start.addingTimeInterval(500)))
    }
}

// MARK: - Per host: battery report, MACs, wake

@MainActor
final class HostPhoneTests: XCTestCase {
    private func make(_ creds: HostCredentials = credentials(), device: FakePhoneDevice? = nil,
                      clock: TestClock = TestClock()) -> (HostPhone, FakePhoneHost, FakePhoneDevice, TestClock) {
        let device = device ?? FakePhoneDevice()
        let host = FakePhoneHost(creds)
        let phone = HostPhone(host: host, device: device, now: clock.closure, sleep: { _ in })
        return (phone, host, device, clock)
    }

    func testBatteryReportFiveSecondsAfterStartThenEveryThirty() async {
        let (phone, host, _, clock) = make()
        phone.restartScheduleForTest(at: clock.now)
        var seconds: [Int] = []
        for second in 0...95 {
            let before = host.commands.count
            phone.tick(at: clock.now.addingTimeInterval(TimeInterval(second)))
            await Task.yield(); await Task.yield()
            await waitUntil("report \(second)") { !phone.isReportingForTest }
            if host.commands.count > before { seconds.append(second) }
        }
        XCTAssertEqual(seconds, [5, 35, 65, 95])
        XCTAssertEqual(host.commands.first, "/api/phone/battery?level=57&plugged=true")
        XCTAssertEqual(phone.lastReport?.path, "/api/phone/battery?level=57&plugged=true")
    }

    func testNoReportWhileOfflineOrWithoutALevel() async {
        let (phone, host, device, clock) = make()
        phone.restartScheduleForTest(at: clock.now)
        host.online = false
        phone.tick(at: clock.now.addingTimeInterval(5))
        host.online = true
        device.reading = nil // the Simulator, or monitoring off
        phone.tick(at: clock.now.addingTimeInterval(35))
        await Task.yield()
        XCTAssertEqual(host.commands.filter { $0.hasPrefix("/api/phone/battery") }, [])
        device.reading = BatteryReading(level: 81, plugged: false)
        phone.tick(at: clock.now.addingTimeInterval(65))
        await waitUntil("report") { !host.commands.isEmpty }
        XCTAssertEqual(host.commands, ["/api/phone/battery?level=81&plugged=false"])
    }

    func testAReportDueWhileConnectingGoesOutOnceTheHostAnswers() async {
        let (phone, host, _, clock) = make()
        phone.restartScheduleForTest(at: clock.now)
        phone.setViewport(PanelViewport(width: 402, height: 724)) // the panel appears before the host answers
        host.online = false
        phone.tick(at: clock.now.addingTimeInterval(1))
        phone.tick(at: clock.now.addingTimeInterval(4))
        host.online = true
        phone.tick(at: clock.now.addingTimeInterval(6))
        await waitUntil("report once answering") { host.commands.count == 1 }
        XCTAssertEqual(host.commands, ["/api/phone/battery?level=57&plugged=true&viewWidth=402&viewHeight=724"])
    }

    func testPanelSizeBringsTheReportForwardAndRidesAlong() async {
        let (phone, host, _, clock) = make()
        phone.restartScheduleForTest(at: clock.now)
        phone.tick(at: clock.now.addingTimeInterval(5))
        await waitUntil("first report") { host.commands.count == 1 && !phone.isReportingForTest }
        clock.advance(10)
        phone.setViewport(PanelViewport(width: 852, height: 393))
        phone.tick(at: clock.now.addingTimeInterval(0.3))
        await waitUntil("resize report") { host.commands.count == 2 }
        XCTAssertEqual(host.commands.last, "/api/phone/battery?level=57&plugged=true&viewWidth=852&viewHeight=393")
    }

    func testBatteryPathPayload() {
        XCTAssertEqual(BatteryReport.path(BatteryReading(level: 100, plugged: false), viewport: nil),
                       "/api/phone/battery?level=100&plugged=false")
        XCTAssertNil(BatteryReading(fraction: -1, plugged: false))
        XCTAssertEqual(BatteryReading(fraction: 0.565, plugged: true), BatteryReading(level: 57, plugged: true))
        XCTAssertEqual(BatteryReading(level: 140, plugged: true).level, 100)
    }

    func testMACsRefreshAtMostOnceAMinuteAndOnlyWhenChanged() async {
        let (phone, host, _, clock) = make()
        host.macsAnswer = (200, #"{"macs":["aa-bb-cc-dd-ee-01","junk"]}"#)
        phone.tick(at: clock.now)
        await waitUntil("stored") { host.stored.count == 1 }
        XCTAssertEqual(host.credentials.macs, ["AA:BB:CC:DD:EE:01"])
        phone.tick(at: clock.now.addingTimeInterval(30))
        await Task.yield()
        XCTAssertEqual(host.reads.count, 1)
        phone.tick(at: clock.now.addingTimeInterval(60))
        await waitUntil("second read") { host.reads.count == 2 }
        await Task.yield(); await Task.yield()
        XCTAssertEqual(host.stored.count, 1) // same list: nothing stored
        host.macsAnswer = (200, #"{"macs":[]}"#) // an adapter briefly not eligible: keep the list
        phone.tick(at: clock.now.addingTimeInterval(120))
        await waitUntil("third read") { host.reads.count == 3 }
        await Task.yield(); await Task.yield()
        XCTAssertEqual(host.credentials.macs, ["AA:BB:CC:DD:EE:01"])
        XCTAssertEqual(host.reads, Array(repeating: "/api/wake/macs", count: 3))
    }

    func testWakeSendsThisHostsMACsOnlyToItsVerifiedNetwork() async throws {
        var creds = credentials(hosts: ["192.168.1.20"])
        creds.macs = ["02:00:00:00:00:01"]
        creds.manualHosts = ["10.0.5.20"] // typed: never trusted for a wake
        let device = FakePhoneDevice()
        device.links = [LANLink(interface: "en0", address: "192.168.1.40", prefixLength: 24),
                        LANLink(interface: "en1", address: "10.0.5.7", prefixLength: 24)]
        let (phone, host, _, clock) = make(creds, device: device)
        host.online = false
        XCTAssertTrue(phone.canWake(at: clock.now))
        let sent = await phone.sendWake()
        let outcome = try XCTUnwrap(sent)
        XCTAssertEqual(outcome.total, 9)
        XCTAssertTrue(device.sent.allSatisfy { $0.0.link.interface == "en0" })
        XCTAssertEqual(Set(device.sent.map(\.0.address)), ["255.255.255.255", "192.168.1.255", "192.168.1.20"])
        XCTAssertTrue(device.sent.allSatisfy { $0.1 == WakePacket.build([2, 0, 0, 0, 0, 1]) })
        // cooling down
        let cooling = await phone.sendWake()
        XCTAssertNil(cooling)
        clock.advance(10)
        let again = await phone.sendWake()
        XCTAssertNotNil(again)
        // the computer answers: the button resets
        host.online = true
        phone.tick(at: clock.now)
        XCTAssertNil(phone.wake.startedAt)
    }

    func testTwoHostsEachWakeTheirOwnComputer() async throws {
        let device = FakePhoneDevice()
        var a = credentials(name: "A", fingerprint: String(repeating: "a", count: 64), hosts: ["192.168.1.20"])
        a.macs = ["02:00:00:00:00:0A"]
        var b = credentials(name: "B", fingerprint: String(repeating: "b", count: 64), hosts: ["192.168.1.30"])
        b.macs = ["02:00:00:00:00:0B"]
        let hostA = FakePhoneHost(a), hostB = FakePhoneHost(b)
        let phoneA = HostPhone(host: hostA, device: device, sleep: { _ in })
        _ = HostPhone(host: hostB, device: device, sleep: { _ in })
        let woke = await phoneA.sendWake()
        XCTAssertNotNil(woke)
        XCTAssertTrue(device.sent.allSatisfy { Array($0.1[6..<12]) == [2, 0, 0, 0, 0, 0x0A] })
        XCTAssertFalse(device.sent.contains { $0.0.address == "192.168.1.30" })
    }

    func testNoWakeWithoutMACsOrOffTheComputersNetwork() async {
        let device = FakePhoneDevice()
        let (phone, _, _, clock) = make(credentials(), device: device)
        XCTAssertFalse(phone.canWake(at: clock.now))
        let none = await phone.sendWake()
        XCTAssertNil(none)
        var creds = credentials(hosts: ["192.168.9.20"])
        creds.macs = ["02:00:00:00:00:01"]
        let (away, _, _, _) = make(creds, device: device)
        XCTAssertFalse(away.canWake(at: clock.now))
        let offNetwork = await away.sendWake()
        XCTAssertNil(offNetwork)
        XCTAssertTrue(device.sent.isEmpty)
    }

    func testRegistryKeepsMACsWhenPairedAgainWithout() throws {
        var creds = credentials()
        creds.macs = ["02:00:00:00:00:01"]
        let store = InMemoryCredentialStore([creds])
        let factory = FakeTransportFactory { _ in { _ in throw TransportError.cannotConnect } }
        let registry = HostRegistry(store: store, makeTransport: factory.factory, identity: .test)
        registry.load()
        try registry.add(credentials())
        XCTAssertEqual(registry.connections.first?.credentials.macs, ["02:00:00:00:00:01"])
        XCTAssertEqual(try store.loadAll().first?.macs, ["02:00:00:00:00:01"])
        // a refreshed list is stored in the host's own item
        registry.connections.first?.storeMACs(["02:00:00:00:00:02"])
        XCTAssertEqual(try store.loadAll().first?.macs, ["02:00:00:00:00:02"])
    }
}

// MARK: - Battery care and reminders

final class BatteryCareTests: XCTestCase {
    func testChargeSettingsFromStockConfigAndDefaults() throws {
        let config = try AgentStateDecoder.decode(AgentConfig.self, from: Fixture.data("stock-0.10.19/state/config.json"))
        XCTAssertEqual(ChargeSettings(config.config["charge"]), ChargeSettings(enabled: false, reminders: false, min: 50, max: 80))
        XCTAssertEqual(ChargeSettings(nil), ChargeSettings())
        let phone = try AgentStateDecoder.decode(AgentConfig.self, from: Fixture.data("synthetic/config/phone.json"))
        XCTAssertEqual(ChargeSettings(phone.config["charge"]), ChargeSettings(enabled: true, min: 40, max: 80))
    }

    func testTonesAndCareLine() {
        let on = ChargeSettings(enabled: true, min: 40, max: 80)
        XCTAssertEqual(BatteryTone.dial(BatteryReading(level: 15, plugged: false)), .low)
        XCTAssertEqual(BatteryTone.dial(BatteryReading(level: 35, plugged: false)), .warning)
        XCTAssertEqual(BatteryTone.dial(BatteryReading(level: 35, plugged: true)), .charging)
        XCTAssertEqual(BatteryTone.dial(BatteryReading(level: 75, plugged: false)), .fair)
        XCTAssertEqual(BatteryTone.care(BatteryReading(level: 85, plugged: true), settings: on), .over)
        XCTAssertEqual(BatteryTone.care(BatteryReading(level: 85, plugged: true), settings: ChargeSettings()), .charging)
        XCTAssertEqual(ChargeCareText.line(BatteryReading(level: 80, plugged: true), settings: on), "Charges up to 80% · power off soon")
        XCTAssertEqual(ChargeCareText.line(BatteryReading(level: 60, plugged: true), settings: on), "Charges up to 80%")
        XCTAssertEqual(ChargeCareText.line(BatteryReading(level: 60, plugged: false), settings: on), "Charges again at 40%")
        XCTAssertEqual(ChargeCareText.line(BatteryReading(level: 60, plugged: false), settings: ChargeSettings()), "Battery care is off")
    }

    private let reminders = ChargeSettings(enabled: false, reminders: true, min: 30, max: 80)
    private let t0 = Date(timeIntervalSince1970: 10_000)

    func testUnplugAtTheTopOfTheBandOnTheComputersCable() {
        var r = BatteryReminder()
        r.update(reminders, route: .usb, battery: BatteryReading(level: 70, plugged: true), now: t0, canPresent: true)
        XCTAssertNil(r.card)
        XCTAssertTrue(r.stored.usb)
        r.update(reminders, route: .usb, battery: BatteryReading(level: 80, plugged: true), now: t0, canPresent: true)
        XCTAssertEqual(r.card?.kind, .unplug)
        XCTAssertEqual(r.card?.message, "Unplug the phone · 80%")
        // a reading that dips below keeps the same prompt
        r.update(reminders, route: .usb, battery: BatteryReading(level: 79, plugged: true), now: t0, canPresent: true)
        XCTAssertEqual(r.card?.kind, .unplug)
        // unplugged: the card goes; at the bottom of the band, plug in
        r.update(reminders, route: .usb, battery: BatteryReading(level: 79, plugged: false), now: t0, canPresent: true)
        XCTAssertNil(r.card)
        r.update(reminders, route: .wifi, battery: BatteryReading(level: 30, plugged: false), now: t0, canPresent: true)
        XCTAssertEqual(r.card?.kind, .plug)
    }

    func testNoRemindersOverWiFiOnlyOrWithTheGuardOn() {
        var r = BatteryReminder()
        r.update(reminders, route: .wifi, battery: BatteryReading(level: 95, plugged: true), now: t0, canPresent: true)
        XCTAssertNil(r.card)
        var guarded = BatteryReminder()
        var on = reminders
        on.enabled = true
        guarded.update(on, route: .usb, battery: BatteryReading(level: 95, plugged: true), now: t0, canPresent: true)
        XCTAssertNil(guarded.card)
        XCTAssertEqual(guarded.stored, BatteryReminder.Stored())
    }

    func testSnoozeMuteAndHiddenBehindTheNightScreen() {
        var r = BatteryReminder()
        r.update(reminders, route: .usb, battery: BatteryReading(level: 85, plugged: true), now: t0, canPresent: false)
        XCTAssertNil(r.card)
        r.update(reminders, route: .usb, battery: BatteryReading(level: 85, plugged: true), now: t0, canPresent: true)
        XCTAssertNotNil(r.card)
        r.snooze(at: t0)
        r.update(reminders, route: .usb, battery: BatteryReading(level: 86, plugged: true), now: t0.addingTimeInterval(899), canPresent: true)
        XCTAssertNil(r.card)
        r.update(reminders, route: .usb, battery: BatteryReading(level: 86, plugged: true), now: t0.addingTimeInterval(900), canPresent: true)
        XCTAssertNotNil(r.card)
        r.mute()
        r.update(reminders, route: .usb, battery: BatteryReading(level: 86, plugged: true), now: t0.addingTimeInterval(2000), canPresent: true)
        XCTAssertNil(r.card)
        // muted until the next cable session
        r.update(reminders, route: .usb, battery: BatteryReading(level: 40, plugged: false), now: t0.addingTimeInterval(2010), canPresent: true)
        r.update(reminders, route: .usb, battery: BatteryReading(level: 85, plugged: true), now: t0.addingTimeInterval(2020), canPresent: true)
        XCTAssertNotNil(r.card)
    }

    func testAutoDismissAfterThreeSecondsAndStateSurvivesEncoding() throws {
        var settings = reminders
        settings.reminderAutoDismiss = true
        var r = BatteryReminder()
        r.update(settings, route: .usb, battery: BatteryReading(level: 85, plugged: true), now: t0, canPresent: true)
        XCTAssertEqual(r.autoDismissAt, t0.addingTimeInterval(3))
        r.expire(at: t0.addingTimeInterval(2.9))
        XCTAssertNotNil(r.card)
        r.expire(at: t0.addingTimeInterval(3))
        XCTAssertNil(r.card)
        let restored = BatteryReminder(stored: try JSONDecoder().decode(BatteryReminder.Stored.self,
                                                                         from: JSONEncoder().encode(r.stored)))
        var again = restored
        again.update(settings, route: .usb, battery: BatteryReading(level: 85, plugged: true), now: t0.addingTimeInterval(20), canPresent: true)
        XCTAssertNil(again.card) // dismissed stays dismissed for this event
        // new limits start a new event
        settings.max = 84
        again.update(settings, route: .usb, battery: BatteryReading(level: 85, plugged: true), now: t0.addingTimeInterval(30), canPresent: true)
        XCTAssertNotNil(again.card)
    }
}

// MARK: - Haptics

@MainActor
final class PhoneHapticsTests: XCTestCase {
    func testIPadHasNoHapticsSoEveryCallIsANoOp() {
        let iPad = FakeHaptics(supportsHaptics: false)
        let haptics = PhoneHaptics(hardware: iPad)
        haptics.tap()
        haptics.buzz(.notify)
        haptics.buzz("0,70,110,70")
        XCTAssertFalse(haptics.isAvailable)
        XCTAssertEqual(iPad.ticks, 0)
        XCTAssertEqual(iPad.patterns, [])
    }

    func testIPhonePlaysTicksAndPatternsButNotAtNightOrWithVibrationOff() {
        let iPhone = FakeHaptics(supportsHaptics: true)
        let haptics = PhoneHaptics(hardware: iPhone)
        haptics.tap()
        haptics.buzz("0,90,90,90,90,160")
        haptics.buzz(.notify, night: true)
        haptics.buzz(.notify, vibrate: false)
        haptics.buzz("nonsense")
        XCTAssertEqual(iPhone.ticks, 1)
        XCTAssertEqual(iPhone.patterns, [.notifyError])
    }
}

// MARK: - Dictation

@MainActor
final class DictationTests: XCTestCase {
    func testOptionsDecode() {
        let o = DictationOptions(.object(["control": .bool(true), "enter": .bool(true), "keys": .bool(true),
                                          "language": .string(" de-DE "), "offline": .bool(true)]))
        XCTAssertEqual(o, DictationOptions(control: true, enter: true, keys: true, language: "de-DE", offline: true))
        XCTAssertEqual(DictationOptions(.object(["language": .string("")])), DictationOptions())
        XCTAssertEqual(DictationOptions(.null), DictationOptions())
    }

    func testRequestPaths() {
        XCTAssertEqual(DictationRequest.text(widget: "phone/dictate", "Hello, world & you?"),
                       "/api/dictate?widget=phone%2Fdictate&text=Hello%2C%20world%20%26%20you%3F")
        XCTAssertEqual(DictationRequest.key(widget: "p/w", .left, modifiers: [.shift, .ctrl]),
                       "/api/dictate?widget=p%2Fw&key=left&mods=ctrl,shift")
        XCTAssertEqual(DictationRequest.key(widget: "p/w", .enter, modifiers: []), "/api/dictate?widget=p%2Fw&key=enter")
        XCTAssertNil(DictationRequest.text(widget: "p/w", String(repeating: "a", count: 1001)))
        XCTAssertNotNil(DictationRequest.text(widget: "p/w", String(repeating: "ü", count: 1000))) // 6 000 encoded: fits
        // 600 characters, but 14 400 encoded: the agent's request line would not take it whole
        XCTAssertNil(DictationRequest.text(widget: "p/w", String(repeating: "👍🏽", count: 600)))
        XCTAssertEqual(Set(DictationKey.allCases.map(\.rawValue)),
                       ["enter", "backspace", "esc", "tab", "up", "down", "right", "left"])
        XCTAssertEqual(DictationModifier.allCases.map(\.rawValue), ["ctrl", "alt", "shift"])
    }

    func testSpeechIsSentOnceToTheWidgetsHost() async {
        let sender = RecordingSender(), recognizer = ScriptedRecognizer()
        let model = DictationModel(options: DictationOptions(control: true, language: "en-US", offline: true),
                                   widget: "phone/dictate", host: sender, recognizer: recognizer)
        XCTAssertEqual(model.note, .tap)
        model.toggleMicrophone()
        XCTAssertTrue(model.listening)
        XCTAssertEqual(recognizer.started.first?.language, "en-US")
        XCTAssertEqual(recognizer.started.first?.onDevice, true)
        recognizer.emit(.ready)
        recognizer.emit(.partial("hello"))
        XCTAssertEqual(model.heard, "hello")
        XCTAssertEqual(model.note, .listening)
        // the button again: stop, and the final text follows
        model.toggleMicrophone()
        XCTAssertEqual(recognizer.stops, 1)
        recognizer.emit(.final("hello there"))
        XCTAssertFalse(model.listening)
        _ = await model.spoken?.value
        XCTAssertEqual(sender.paths, ["/api/dictate?widget=phone%2Fdictate&text=hello%20there"])
        XCTAssertEqual(model.note, .sent)
        // a late event of the finished session changes nothing
        recognizer.emit(.final("again"))
        await Task.yield()
        XCTAssertEqual(sender.paths.count, 1)
    }

    func testRefusalShowsTheAgentsReasonAndNothingIsRetried() async {
        let sender = RecordingSender(), recognizer = ScriptedRecognizer()
        sender.answer = (409, #"{"error":"the app in front runs as administrator, so Windows doesn't let the agent type into it"}"#)
        let model = DictationModel(options: DictationOptions(control: true), widget: "p/w", host: sender, recognizer: recognizer)
        let ok = await model.send("hi")
        XCTAssertFalse(ok)
        XCTAssertEqual(model.note, .refused("the app in front runs as administrator, so Windows doesn't let the agent type into it"))
        sender.throwing = HostCommandError.noAnswer
        _ = await model.send("hi")
        XCTAssertEqual(sender.paths.count, 2)
        XCTAssertEqual(model.note, .refused("No answer from the computer. The text may still have been typed."))
    }

    func testTypingOffSendsNothing() async {
        let sender = RecordingSender()
        let model = DictationModel(options: DictationOptions(control: false, keys: true), widget: "p/w", host: sender,
                                   recognizer: ScriptedRecognizer())
        XCTAssertEqual(model.note, .controlOff)
        let typed = await model.sendField("hello")
        XCTAssertFalse(typed)
        await model.press(.enter)
        XCTAssertEqual(sender.paths, [])
        XCTAssertEqual(model.note, .controlOff)
    }

    func testMicrophoneClosesWhenTheWidgetLeavesTheScreen() {
        let recognizer = ScriptedRecognizer()
        let model = DictationModel(options: DictationOptions(control: true), widget: "p/w", host: RecordingSender(),
                                   recognizer: recognizer)
        model.toggleMicrophone()
        model.setVisible(false)
        XCTAssertEqual(recognizer.cancels, 1)
        XCTAssertFalse(model.listening)
        // the cancelled session's events are ignored; an off-screen widget does not start listening
        recognizer.emit(.final("late"))
        XCTAssertEqual(model.heard, "")
        model.toggleMicrophone()
        XCTAssertEqual(recognizer.started.count, 1)
    }

    func testRecognizerFailuresAndNoSpeech() {
        let recognizer = ScriptedRecognizer()
        let model = DictationModel(options: DictationOptions(control: true), widget: "p/w", host: RecordingSender(),
                                   recognizer: recognizer)
        model.toggleMicrophone()
        recognizer.emit(.failed(.permissionBlocked))
        XCTAssertEqual(model.note, .failed(.permissionBlocked))
        XCTAssertFalse(model.listening)
        model.toggleMicrophone()
        recognizer.emit(.final("  "))
        XCTAssertEqual(model.note, .noSpeech)
        recognizer.isAvailable = false
        model.toggleMicrophone()
        XCTAssertEqual(model.note, .unavailable)
        let none = DictationModel(options: DictationOptions(control: true), widget: "p/w", host: RecordingSender(), recognizer: nil)
        XCTAssertEqual(none.note, .unavailable)
        XCTAssertFalse(none.hasMicrophone)
    }

    func testNewOptionsKeepTheQueueAndCloseTheMicrophone() async {
        let sender = RecordingSender(), recognizer = ScriptedRecognizer()
        sender.delay = 50_000_000
        let model = DictationModel(options: DictationOptions(control: true, keys: true), widget: "p/w", host: sender,
                                   recognizer: recognizer)
        model.toggleMicrophone()
        async let text: Bool = model.sendField("draft")
        await waitUntil("sending") { model.sending }
        model.update(options: DictationOptions(control: true, enter: true, keys: true))
        XCTAssertEqual(recognizer.cancels, 1)
        XCTAssertFalse(model.listening)
        let again = await model.sendField("draft") // still sending: not typed twice
        XCTAssertFalse(again)
        async let key: Void = model.press(.enter)
        _ = await (text, key)
        XCTAssertEqual(sender.paths, ["/api/dictate?widget=p%2Fw&text=draft", "/api/dictate?widget=p%2Fw&key=enter"])
        model.update(options: DictationOptions(control: false, keys: true))
        XCTAssertEqual(model.note, .controlOff)
    }

    func testAnAnswerUnderOldOptionsKeepsTheNewNote() async {
        let sender = RecordingSender()
        sender.delay = 50_000_000
        let model = DictationModel(options: DictationOptions(control: true, keys: true), widget: "p/w", host: sender,
                                   recognizer: nil)
        async let typed: Bool = model.sendField("draft")
        await waitUntil("sending") { model.sending }
        model.update(options: DictationOptions(control: false, keys: true)) // typing switched off meanwhile
        _ = await typed
        XCTAssertEqual(model.note, .controlOff)
    }

    func testAQueuedRefusalUnderOldOptionsKeepsTheNewNote() async {
        let sender = RecordingSender()
        sender.delay = 50_000_000
        sender.answer = (403, #"{"error":"typing is off"}"#)
        let model = DictationModel(options: DictationOptions(control: true, keys: true), widget: "p/w", host: sender,
                                   recognizer: nil)
        async let typed: Bool = model.sendField("draft")
        await waitUntil("sending") { model.sending }
        model.toggle(.shift)
        async let key: Void = model.press(.enter) // waits in the queue behind the text
        await waitUntil("key queued") { model.held.isEmpty } // press took the modifier: it is past its checks
        model.update(options: DictationOptions(control: false, keys: true))
        _ = await (typed, key)
        XCTAssertEqual(sender.paths, ["/api/dictate?widget=p%2Fw&text=draft", "/api/dictate?widget=p%2Fw&key=enter&mods=shift"])
        XCTAssertEqual(model.note, .controlOff)
    }

    func testKeysGoOutInOrderWithModifiersReleased() async {
        let sender = RecordingSender()
        sender.delay = 50_000_000
        let model = DictationModel(options: DictationOptions(control: true, keys: true), widget: "p/w", host: sender,
                                   recognizer: nil)
        XCTAssertNil(model.note)
        model.toggle(.shift)
        model.toggle(.ctrl)
        async let text: Bool = model.sendField("draft")
        async let key: Void = model.press(.left)
        _ = await (text, key)
        XCTAssertEqual(sender.paths, ["/api/dictate?widget=p%2Fw&text=draft", "/api/dictate?widget=p%2Fw&key=left&mods=ctrl,shift"])
        XCTAssertEqual(model.held, [])
        await model.press(.backspace)
        XCTAssertEqual(sender.paths.last, "/api/dictate?widget=p%2Fw&key=backspace")
    }
}

extension HostPhone {
    /// As `start()` does, without the once-a-second loop: the test ticks by hand.
    func restartScheduleForTest(at date: Date) {
        nextReportAt = date.addingTimeInterval(BatteryReport.firstDelay)
    }

    var isReportingForTest: Bool { reporting }
}
