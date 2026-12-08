import Foundation
import XCTest
@testable import DeskPanelKit

private let pinA = String(repeating: "a", count: 64)
private let pinB = String(repeating: "b", count: 64)
private let pinC = String(repeating: "c", count: 64)
private let idA = HostID(pinA)
private let idB = HostID(pinB)
private let idC = HostID(pinC)

/// The scene's computer choice and upstream's failover rules (MC-2, MC-3).
@MainActor
final class HostPickerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    private func hosts(_ a: Bool, _ b: Bool, _ c: Bool? = nil) -> [HostPicker.Status] {
        [.init(id: idA, answering: a), .init(id: idB, answering: b)] + (c.map { [.init(id: idC, answering: $0)] } ?? [])
    }

    func testFailsOverAfterThirtySecondsOfSilenceToTheFirstOtherThatAnswers() {
        let picker = HostPicker(pick: idA)
        XCTAssertNil(picker.update(hosts(true, true, true), at: at(0)))
        XCTAssertNil(picker.update(hosts(false, false, true), at: at(1)), "one failure is not enough")
        XCTAssertNil(picker.update(hosts(false, false, true), at: at(30)))
        XCTAssertEqual(picker.update(hosts(false, false, true), at: at(31)), .failedOver(from: idA, to: idC))
        XCTAssertEqual(picker.shown, idC)
        XCTAssertEqual(picker.pick, idA, "the user's pick is kept")
        XCTAssertTrue(picker.isFailedOver)
        XCTAssertEqual(picker.failedOverAt, at(31))
    }

    func testFirstOtherInPairingOrderWins() {
        let picker = HostPicker(pick: idA)
        picker.update(hosts(false, true, true), at: at(0))
        XCTAssertEqual(picker.update(hosts(false, true, true), at: at(30)), .failedOver(from: idA, to: idB))
    }

    func testAnswerWithinTheWindowStartsItOver() {
        let picker = HostPicker(pick: idA)
        picker.update(hosts(false, true), at: at(0))
        picker.update(hosts(true, true), at: at(20))
        XCTAssertNil(picker.update(hosts(false, true), at: at(25)))
        XCTAssertNil(picker.update(hosts(false, true), at: at(54)))
        XCTAssertEqual(picker.update(hosts(false, true), at: at(55)), .failedOver(from: idA, to: idB))
    }

    func testReturnsToThePickWhenItAnswersCheckedEveryFifteenSeconds() {
        let picker = HostPicker(pick: idA)
        picker.update(hosts(false, true), at: at(0))
        XCTAssertEqual(picker.update(hosts(false, true), at: at(30)), .failedOver(from: idA, to: idB))
        // B answers: the pick is checked at once, then every 15 s
        XCTAssertNil(picker.update(hosts(false, true), at: at(31)))
        XCTAssertNil(picker.update(hosts(true, true), at: at(40)), "not checked again before 15 s")
        XCTAssertNil(picker.update(hosts(true, true), at: at(45)))
        XCTAssertEqual(picker.update(hosts(true, true), at: at(46)), .returnedToPick(idA))
        XCTAssertEqual(picker.shown, idA)
        XCTAssertFalse(picker.isFailedOver)
        XCTAssertNil(picker.failedOverAt)
    }

    func testNobodyAnsweringBacksOffAndKeepsTheComputerOnScreen() {
        let picker = HostPicker(pick: idA)
        picker.update(hosts(false, false), at: at(0))
        XCTAssertNil(picker.update(hosts(false, false), at: at(30)))
        XCTAssertEqual(picker.shown, idA)
        // the next ask waits 8 s after an empty one
        XCTAssertNil(picker.update(hosts(false, true), at: at(37)))
        XCTAssertEqual(picker.update(hosts(false, true), at: at(38)), .failedOver(from: idA, to: idB))
    }

    func testARefusingComputerOnScreenIsNotSilent() {
        // A 403 keeps coming: the computer answers (upstream counts any reply), so its re-pair prompt stays on screen.
        let picker = HostPicker(pick: idA)
        let refusing: [HostPicker.Status] = [.init(id: idA, answering: false, responding: true), .init(id: idB, answering: true)]
        XCTAssertNil(picker.update(refusing, at: at(0)))
        XCTAssertNil(picker.update(refusing, at: at(60)))
        XCTAssertEqual(picker.shown, idA)
        // A refusing computer is not shown in another's place.
        let other = HostPicker(pick: idB)
        let silentB: [HostPicker.Status] = [.init(id: idA, answering: false, responding: true), .init(id: idB, answering: false)]
        other.update(silentB, at: at(0))
        XCTAssertNil(other.update(silentB, at: at(30)))
        XCTAssertEqual(other.shown, idB)
    }

    func testOnlyOnePairedComputerNeverSwitches() {
        let picker = HostPicker(pick: idA)
        XCTAssertNil(picker.update([.init(id: idA, answering: false)], at: at(0)))
        XCTAssertNil(picker.update([.init(id: idA, answering: false)], at: at(100)))
        XCTAssertEqual(picker.shown, idA)
    }

    func testAFailedOverComputerThatFailsTooFallsBackToThePickFirst() {
        let picker = HostPicker(pick: idA)
        picker.update(hosts(false, true, true), at: at(0))
        picker.update(hosts(false, true, true), at: at(30)) // shows B
        picker.update(hosts(false, false, true), at: at(31))
        XCTAssertEqual(picker.update(hosts(true, false, true), at: at(61)), .returnedToPick(idA),
                       "the pick answers again: it wins over C")
    }

    func testResumeStartsTheWindowAgain() {
        let picker = HostPicker(pick: idA)
        picker.update(hosts(false, true), at: at(0))
        picker.resumed()
        XCTAssertNil(picker.update(hosts(false, true), at: at(60)))
        XCTAssertNil(picker.update(hosts(false, true), at: at(89)))
        XCTAssertEqual(picker.update(hosts(false, true), at: at(90)), .failedOver(from: idA, to: idB))
    }

    func testChoosingAComputerMakesItThePickAndShowsIt() {
        let picker = HostPicker(pick: idA)
        picker.update(hosts(false, true), at: at(0))
        picker.update(hosts(false, true), at: at(30))
        picker.select(idB)
        XCTAssertEqual(picker.pick, idB)
        XCTAssertEqual(picker.shown, idB)
        XCTAssertFalse(picker.isFailedOver)
        picker.select(nil)
        XCTAssertNil(picker.shown)
        XCTAssertNil(picker.update(hosts(false, false), at: at(100)), "nothing shown, nothing to fail over")
    }

    func testForgettingThePickOrTheShownComputer() {
        let picker = HostPicker(pick: idA)
        picker.update(hosts(false, true, true), at: at(0))
        picker.update(hosts(false, true, true), at: at(30)) // shows B
        picker.hostsChanged([idA, idC]) // B forgotten
        XCTAssertEqual(picker.shown, idA)
        XCTAssertEqual(picker.pick, idA)

        picker.update(hosts(false, true, true), at: at(40))
        picker.update(hosts(false, true, true), at: at(70)) // shows B again
        picker.hostsChanged([idB, idC]) // the pick forgotten: the computer on screen becomes the pick
        XCTAssertEqual(picker.pick, idB)
        XCTAssertEqual(picker.shown, idB)

        picker.hostsChanged([idC])
        XCTAssertEqual(picker.pick, idC, "then the first paired computer")
        picker.hostsChanged([])
        XCTAssertNil(picker.pick)
        XCTAssertNil(picker.shown)
    }

    func testTwoScenesFailOverIndependently() {
        let one = HostPicker(pick: idA)
        let two = HostPicker(pick: idB)
        one.update(hosts(false, true), at: at(0))
        two.update(hosts(false, true), at: at(0))
        XCTAssertEqual(one.update(hosts(false, true), at: at(30)), .failedOver(from: idA, to: idB))
        XCTAssertNil(two.update(hosts(false, true), at: at(30)))
        XCTAssertEqual(one.shown, idB)
        XCTAssertEqual(two.shown, idB)
        XCTAssertEqual(two.pick, idB)
    }
}

/// The picker against real connections: health comes from each host's own polls, and the picker sends nothing.
@MainActor
final class MultiComputerRegistryTests: XCTestCase {
    private func registry(clock: TestClock, factory: FakeTransportFactory,
                          localState: any HostLocalStateBackend = InMemoryHostLocalState(),
                          store: InMemoryCredentialStore = InMemoryCredentialStore(),
                          search: AddressSearch? = nil) -> HostRegistry {
        HostRegistry(store: store, makeTransport: factory.factory, identity: .test,
                     policy: RetryPolicy(streamEnabled: false), localState: localState, addressSearch: search,
                     now: clock.closure, sleep: { _ in try await Task.sleep(nanoseconds: 3_600_000_000_000) })
    }

    func testFailoverFollowsEachHostsOwnHealthAndResendsNothing() async throws {
        let clock = TestClock()
        let down = LockedFlag()
        let factory = FakeTransportFactory { pin in
            { _ in
                if pin == pinA, down.value { throw TransportError.cannotConnect }
                return (200, stateJSON(seq: Int64(Date().timeIntervalSince1970 * 1000)))
            }
        }
        let registry = registry(clock: clock, factory: factory)
        try registry.add(credentials(name: "A", fingerprint: pinA, pairedAt: Date(timeIntervalSince1970: 1)))
        try registry.add(credentials(name: "B", fingerprint: pinB, hosts: ["192.168.1.30"], pairedAt: Date(timeIntervalSince1970: 2)))
        let a = try XCTUnwrap(registry.connection(for: idA))
        let b = try XCTUnwrap(registry.connection(for: idB))
        let picker = HostPicker(pick: idA)

        await a.pollOnce(); await b.pollOnce()
        XCTAssertNil(picker.update(in: registry, at: clock.now))

        down.set(true)
        for _ in 0..<4 {
            clock.advance(10)
            await a.pollOnce(); await b.pollOnce()
            picker.update(in: registry, at: clock.now)
        }
        XCTAssertEqual(picker.shown, idB, "A silent for 30 s: B, which answers, is shown")
        XCTAssertEqual(picker.pick, idA)

        let sentBefore = factory.transports.map(\.sentRequests.count)
        picker.update(in: registry, at: clock.now)
        _ = picker.choices(in: registry, at: clock.now)
        XCTAssertEqual(factory.transports.map(\.sentRequests.count), sentBefore, "the picker never sends a request")
        for transport in factory.transports {
            XCTAssertTrue(transport.sentRequests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") ==
                "Bearer secret-token" && $0.httpMethod == "GET" })
        }
        XCTAssertTrue(factory.transports.first { $0.pin == pinA }!.sentRequests.allSatisfy { $0.url?.host == "192.168.1.20" },
                      "A's requests only ever went to A's address")

        down.set(false)
        clock.advance(16)
        await a.pollOnce(); await b.pollOnce()
        XCTAssertEqual(picker.update(in: registry, at: clock.now), .returnedToPick(idA))

        let choices = picker.choices(in: registry, at: clock.now)
        XCTAssertEqual(choices.map(\.name), ["A", "B"])
        XCTAssertEqual(choices.map(\.isShown), [true, false])
        XCTAssertEqual(choices.map(\.isPick), [true, false])
    }

    func testARefusalIsAReplyAndOnlyNoReplyAtAllIsUnreachable() async throws {
        let clock = TestClock()
        let status = LockedStatus()
        let factory = FakeTransportFactory { pin in
            { _ in
                if pin == pinA {
                    guard let code = status.value else { throw TransportError.cannotConnect }
                    return (code, Data("{}".utf8))
                }
                return (200, stateJSON(seq: 1))
            }
        }
        let registry = registry(clock: clock, factory: factory)
        try registry.add(credentials(name: "A", fingerprint: pinA, pairedAt: Date(timeIntervalSince1970: 1)))
        try registry.add(credentials(name: "B", fingerprint: pinB, pairedAt: Date(timeIntervalSince1970: 2)))
        let a = try XCTUnwrap(registry.connection(for: idA))
        let b = try XCTUnwrap(registry.connection(for: idB))
        let picker = HostPicker(pick: idA)

        status.value = 403
        for _ in 0..<5 {
            clock.advance(10)
            await a.pollOnce(); await b.pollOnce()
            picker.update(in: registry, at: clock.now)
        }
        XCTAssertEqual(a.phase(at: clock.now), .unauthorized)
        XCTAssertTrue(a.isResponding(at: clock.now))
        XCTAssertFalse(a.isUnreachable, "the agent replied: no network search")
        XCTAssertEqual(picker.shown, idA, "a refusing computer keeps its re-pair prompt on screen")

        status.value = 500
        await a.pollOnce()
        XCTAssertFalse(a.isUnreachable)
        status.value = nil
        await a.pollOnce()
        XCTAssertTrue(a.isUnreachable)
        XCTAssertFalse(a.isResponding(at: clock.now), "the first request without a reply starts the failover window")

        // A slow attempt that is still trying its addresses is not silence; only its completion without a reply is.
        status.value = 403
        await a.pollOnce()
        XCTAssertTrue(a.isResponding(at: clock.now.addingTimeInterval(25)))
    }

    func testAFirstAttemptStillPendingIsNotSilence() throws {
        let clock = TestClock()
        let factory = FakeTransportFactory { _ in { _ in (200, stateJSON(seq: 1)) } }
        let registry = registry(clock: clock, factory: factory)
        try registry.add(credentials(name: "A", fingerprint: pinA, pairedAt: Date(timeIntervalSince1970: 1)))
        try registry.add(credentials(name: "B", fingerprint: pinB, pairedAt: Date(timeIntervalSince1970: 2)))
        let picker = HostPicker(pick: idA)
        // No poll of A has completed (sequential address timeouts can take longer than 30 s): A stays on screen.
        picker.update([.init(id: idA, answering: false, responding: registry.connection(for: idA)!.isResponding(at: clock.now)),
                       .init(id: idB, answering: true)], at: clock.now)
        clock.advance(40)
        picker.update([.init(id: idA, answering: false, responding: registry.connection(for: idA)!.isResponding(at: clock.now)),
                       .init(id: idB, answering: true)], at: clock.now)
        XCTAssertEqual(picker.shown, idA)
    }

    // MARK: Per-host phone-local state (widget state isolation)

    func testWidgetStateIsIsolatedPerHostAndGoesWithAForgottenHost() throws {
        let clock = TestClock()
        let factory = FakeTransportFactory { _ in { _ in (200, stateJSON(seq: 1)) } }
        let backend = InMemoryHostLocalState()
        let registry = registry(clock: clock, factory: factory, localState: backend)
        try registry.add(credentials(name: "A", fingerprint: pinA))
        try registry.add(credentials(name: "B", fingerprint: pinB))
        let a = try XCTUnwrap(registry.connection(for: idA)).localStore
        let b = try XCTUnwrap(registry.connection(for: idB)).localStore

        // The same page and widget id on two computers: two separate values.
        let key = "home/timer-1"
        a.set(["remaining": 300], for: key)
        b.set(["remaining": 45], for: key)
        a.set(7, for: "home/counter")
        XCTAssertEqual(a.value([String: Int].self, for: key), ["remaining": 300])
        XCTAssertEqual(b.value([String: Int].self, for: key), ["remaining": 45])
        XCTAssertNil(b.value(Int.self, for: "home/counter"), "a value set for A is not visible on B")
        XCTAssertEqual(backend.load(idA).count, 2)
        XCTAssertEqual(backend.load(idB).count, 1)

        // Pairing A again (same certificate) keeps its state.
        try registry.add(credentials(name: "A", fingerprint: pinA, token: "new-token"))
        XCTAssertEqual(registry.connection(for: idA)?.localStore.value(Int.self, for: "home/counter"), 7)

        // Forgetting A removes exactly A's state.
        try registry.remove(idA)
        XCTAssertEqual(backend.load(idA), [:])
        XCTAssertEqual(registry.connection(for: idB)?.localStore.value([String: Int].self, for: key), ["remaining": 45])

        // Pairing A after forgetting it starts empty.
        try registry.add(credentials(name: "A", fingerprint: pinA))
        XCTAssertEqual(registry.connection(for: idA)?.localStore.values, [:])
    }

    func testStateOfAHostThatIsNoLongerPairedIsDroppedOnLoad() throws {
        let backend = InMemoryHostLocalState()
        backend.save(["k": Data("1".utf8)], for: idA)
        backend.save(["k": Data("2".utf8)], for: idC)
        let store = InMemoryCredentialStore([credentials(name: "A", fingerprint: pinA)])
        let factory = FakeTransportFactory { _ in { _ in (200, stateJSON(seq: 1)) } }
        let registry = registry(clock: TestClock(), factory: factory, localState: backend, store: store)
        registry.load()
        XCTAssertEqual(backend.hosts(), [idA])
        XCTAssertEqual(registry.connection(for: idA)?.localStore["k"], Data("1".utf8))
    }

    func testUserDefaultsBackendKeepsOneRecordPerHost() throws {
        let suite = "io.github.gorapower.nativedeskpanel.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let backend = UserDefaultsHostLocalState(defaults: defaults)
        backend.save(["w": Data([1])], for: idA)
        backend.save(["w": Data([2])], for: idB)
        XCTAssertEqual(backend.load(idA), ["w": Data([1])])
        XCTAssertEqual(Set(backend.hosts()), [idA, idB])
        backend.remove(idA)
        XCTAssertEqual(backend.load(idA), [:])
        XCTAssertEqual(backend.load(idB), ["w": Data([2])])
        backend.save([:], for: idB)
        XCTAssertEqual(backend.hosts(), [])
    }

    // MARK: Addresses beyond the pairing (PT-6)

    func testTypedAddressesAreTriedFirstAndKeptWhenPairedAgain() async throws {
        let clock = TestClock()
        let factory = FakeTransportFactory { _ in
            { request in
                guard request.url?.host == "desk.local" else { throw TransportError.cannotConnect }
                return (200, stateJSON(seq: 1))
            }
        }
        let store = InMemoryCredentialStore()
        let registry = registry(clock: clock, factory: factory, store: store)
        try registry.add(credentials(name: "A", fingerprint: pinA))
        XCTAssertNil(try registry.setManualHosts("10.0.0.5, http://x", for: idA), "not an address")
        XCTAssertEqual(try registry.setManualHosts("desk.local; 10.0.0.5 desk.local", for: idA), ["desk.local", "10.0.0.5"])
        XCTAssertEqual(try store.loadAll().first?.manualHosts, ["desk.local", "10.0.0.5"])

        let a = try XCTUnwrap(registry.connection(for: idA))
        XCTAssertEqual(a.credentials.addresses, ["desk.local", "10.0.0.5", "192.168.1.20"])
        await a.pollOnce()
        XCTAssertEqual(a.activeAddress, "desk.local")
        XCTAssertEqual(factory.transports.last?.sentRequests.first?.url?.host, "desk.local")

        try registry.add(credentials(name: "A", fingerprint: pinA, hosts: ["192.168.1.21"]))
        XCTAssertEqual(registry.connection(for: idA)?.credentials.addresses, ["desk.local", "10.0.0.5", "192.168.1.21"])
        XCTAssertEqual(try registry.setManualHosts("", for: idA), [])
        XCTAssertEqual(registry.connection(for: idA)?.credentials.addresses, ["192.168.1.21"])
    }

    func testASearchStoresTheAddressWithThePinnedCertificate() async throws {
        let clock = TestClock()
        let prober = FakeProber(answering: ["192.168.50.77": pinA])
        let search = AddressSearch(prober: prober, links: { [LANLink(interface: "en0", address: "192.168.50.11", prefixLength: 24)] },
                                   now: clock.closure)
        let factory = FakeTransportFactory { _ in { _ in (200, stateJSON(seq: 1)) } }
        let store = InMemoryCredentialStore()
        let registry = registry(clock: clock, factory: factory, store: store, search: search)
        try registry.add(credentials(name: "A", fingerprint: pinA, hosts: ["192.168.1.77"]))

        let found = await registry.searchAddress(for: idA, automatic: false)
        XCTAssertEqual(found, "192.168.50.77")
        XCTAssertEqual(registry.connection(for: idA)?.credentials.addresses, ["192.168.50.77", "192.168.1.77"])
        XCTAssertEqual(try store.loadAll().first?.foundHost, "192.168.50.77")
        XCTAssertTrue(prober.asked.contains("192.168.50.77"))
        XCTAssertFalse(prober.asked.contains("192.168.50.11"), "never this device")
        XCTAssertEqual(Set(prober.pins), [pinA])

        // Off by default: an automatic search does nothing.
        let asked = prober.asked.count
        let automatic = await registry.searchAddress(for: idA, automatic: true)
        XCTAssertNil(automatic)
        XCTAssertEqual(prober.asked.count, asked)
    }

    func testAutomaticSearchFollowsTheSwitchAndTheBackOff() async throws {
        let clock = TestClock()
        let prober = FakeProber(answering: [:])
        let search = AddressSearch(prober: prober, links: { [LANLink(interface: "en0", address: "10.1.2.3", prefixLength: 24)] },
                                   searchesAutomatically: true, now: clock.closure)
        let creds = credentials(name: "A", fingerprint: pinA)
        let first = await search.search(for: creds, automatic: true)
        XCTAssertNil(first)
        XCTAssertEqual(prober.asked.count, 253)
        XCTAssertFalse(search.mayStartAutomatically())
        clock.advance(44)
        _ = await search.search(for: creds, automatic: true)
        XCTAssertEqual(prober.asked.count, 253, "45 s after the previous search")
        clock.advance(1)
        XCTAssertTrue(search.mayStartAutomatically())
        _ = await search.search(for: creds, automatic: true)
        XCTAssertEqual(prober.asked.count, 506)
        clock.advance(45)
        XCTAssertFalse(search.mayStartAutomatically(), "after two misses: 90 s")
        _ = await search.search(for: creds, automatic: false)
        XCTAssertEqual(prober.asked.count, 759, "a search the user asks for ignores the back-off")
        search.searchesAutomatically = false
        clock.advance(3600)
        XCTAssertFalse(search.mayStartAutomatically())
    }
}

/// Address rules ported from the Android panel.
final class AddressRulesTests: XCTestCase {
    func testManualHosts() {
        XCTAssertEqual(AddressRules.parseManualHosts(""), [])
        XCTAssertEqual(AddressRules.parseManualHosts(" 192.168.1.5,desk.local ;192.168.1.5\n10.0.0.2 "),
                       ["192.168.1.5", "desk.local", "10.0.0.2"])
        XCTAssertNil(AddressRules.parseManualHosts("https://desk.local"))
        XCTAssertNil(AddressRules.parseManualHosts("192.168.1.5:8766"))
        XCTAssertNil(AddressRules.parseManualHosts("fe80::1"))
        XCTAssertNil(AddressRules.parseManualHosts((1...9).map { "10.0.0.\($0)" }.joined(separator: ",")))
        XCTAssertNotNil(AddressRules.parseManualHosts((1...8).map { "10.0.0.\($0)" }.joined(separator: ",")))
    }

    func testPrivateIPv4() {
        XCTAssertTrue(AddressRules.isPrivateIPv4("10.0.0.1"))
        XCTAssertTrue(AddressRules.isPrivateIPv4("172.31.255.1"))
        XCTAssertTrue(AddressRules.isPrivateIPv4("192.168.0.1"))
        XCTAssertFalse(AddressRules.isPrivateIPv4("172.32.0.1"))
        XCTAssertFalse(AddressRules.isPrivateIPv4("100.64.0.1"), "Tailscale is not searched")
        XCTAssertFalse(AddressRules.isPrivateIPv4("8.8.8.8"))
        XCTAssertFalse(AddressRules.isPrivateIPv4("192.168.1"))
    }

    func testSearchCandidates() {
        let list = AddressRules.searchCandidates(own: "192.168.50.11", prefixLength: 24, paired: ["10.0.0.77", "100.70.1.4"])
        XCTAssertEqual(list.count, 253)
        XCTAssertEqual(Array(list.prefix(2)), ["192.168.50.4", "192.168.50.77"])
        XCTAssertFalse(list.contains("192.168.50.11"))
        XCTAssertFalse(list.contains("192.168.50.0"))
        XCTAssertFalse(list.contains("192.168.50.255"))
        XCTAssertEqual(AddressRules.searchCandidates(own: "10.1.200.9", prefixLength: 16, paired: []).count, 253,
                       "never more than the /24 around this device")
        XCTAssertEqual(AddressRules.searchCandidates(own: "10.0.0.9", prefixLength: 30, paired: []), ["10.0.0.10"])
        XCTAssertEqual(AddressRules.searchCandidates(own: "10.0.0.9", prefixLength: 31, paired: []), [])
        XCTAssertEqual(AddressRules.searchCandidates(own: "100.64.0.9", prefixLength: 24, paired: []), [])
    }

    func testBackOffWaits() {
        XCTAssertEqual((0...6).map(SearchBackOff.wait(afterMisses:)), [45, 45, 90, 180, 360, 600, 600])
        var backOff = SearchBackOff()
        let t0 = Date(timeIntervalSince1970: 0)
        XCTAssertTrue(backOff.mayStart(network: "n1", at: t0))
        backOff.started(at: t0)
        backOff.finished(network: "n1", found: false)
        backOff.finished(network: "n1", found: false)
        XCTAssertFalse(backOff.mayStart(network: "n1", at: t0.addingTimeInterval(89)))
        XCTAssertTrue(backOff.mayStart(network: "n1", at: t0.addingTimeInterval(90)))
        XCTAssertFalse(backOff.mayStart(network: "n2", at: t0.addingTimeInterval(44)), "a new network starts the misses over")
        XCTAssertEqual(backOff.misses, 0)
    }

    func testCredentialsStoredBeforeTypedAddressesStillDecode() throws {
        let old = #"{"name":"Desk","hosts":["192.168.1.20"],"port":8766,"token":"FIXTURE-TOKEN-1","fingerprint":"\#(pinA)","pairedAt":0}"#
        let decoded = try JSONDecoder().decode(HostCredentials.self, from: Data(old.utf8))
        XCTAssertEqual(decoded.manualHosts, [])
        XCTAssertNil(decoded.foundHost)
        var copy = decoded
        copy.manualHosts = ["192.168.1.20", "desk.local"]
        copy.foundHost = "192.168.1.20"
        XCTAssertEqual(copy.addresses, ["192.168.1.20", "desk.local"])
        XCTAssertEqual(try JSONDecoder().decode(HostCredentials.self, from: JSONEncoder().encode(copy)), copy)
    }
}

final class LockedStatus: @unchecked Sendable {
    private let lock = NSLock()
    private var status: Int?
    var value: Int? {
        get { lock.lock(); defer { lock.unlock() }; return status }
        set { lock.lock(); status = newValue; lock.unlock() }
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func set(_ value: Bool) { lock.lock(); flag = value; lock.unlock() }
    var value: Bool { lock.lock(); defer { lock.unlock() }; return flag }
}

/// Answers `true` for the addresses that "show" a given pin, and records what was asked.
final class FakeProber: PinProber, @unchecked Sendable {
    private let lock = NSLock()
    private let answering: [String: String]
    private var askedLog: [String] = []
    private var pinLog: [String] = []

    init(answering: [String: String]) { self.answering = answering }

    var asked: [String] { lock.lock(); defer { lock.unlock() }; return askedLog }
    var pins: [String] { lock.lock(); defer { lock.unlock() }; return pinLog }

    func answers(host: String, port: Int, pin: String) async -> Bool {
        record(host, pin)
        return answering[host] == pin
    }

    private func record(_ host: String, _ pin: String) {
        lock.lock(); askedLog.append(host); pinLog.append(pin); lock.unlock()
    }
}
