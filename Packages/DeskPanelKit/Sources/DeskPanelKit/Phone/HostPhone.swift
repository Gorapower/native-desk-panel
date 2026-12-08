// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (reportBattery every 30 s, the wake
// button's 10 s cooldown and 3 minute window) and `AgentLink.kt` (refreshMacs at most once a minute per computer, wake).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation
import Observation

/// The phone itself, as the app reads and drives it: its battery, its own networks and a UDP send. The app's
/// implementation uses `UIDevice` and BSD sockets; tests use a scripted one.
@MainActor
public protocol PhoneDevice: AnyObject {
    /// Nil while iOS does not know the level (battery monitoring off, the Simulator).
    func battery() -> BatteryReading?
    /// This phone's private IPv4 networks on Wi-Fi or Ethernet.
    func lanLinks() -> [LANLink]
    /// Sends one datagram to UDP port 9 of `destination`, on its link only.
    func sendWake(_ packet: [UInt8], to destination: WakeDestination) -> WakeSendError?
}

/// The host a `HostPhone` reports to and wakes.
@MainActor
public protocol PhoneHost: AnyObject {
    var credentials: HostCredentials { get }
    func isAnswering(at date: Date) -> Bool
    /// A POST sent once.
    func sendCommand(_ path: String) async throws -> Data
    /// A GET that may be tried on the next address.
    func serviceRead(_ path: String, timeout: TimeInterval) async throws -> (status: Int, body: Data)
    /// Stores the MAC addresses the computer reported (Keychain).
    func storeMACs(_ macs: [String])
}

/// One host's phone extras (S16): the battery report its charge guard follows (PH-2, PH-11), the MAC addresses kept
/// fresh for Wake-on-LAN, and the wake button's state (MC-5). Owned by that host's `HostConnection`; nothing here is
/// shared with another host.
@MainActor
@Observable
public final class HostPhone {
    public static let macRefreshInterval: TimeInterval = 60
    public static let linksRefreshInterval: TimeInterval = 5

    /// The last battery report this host received, and when.
    public private(set) var lastReport: SentReport?

    public struct SentReport: Equatable, Sendable {
        public var path: String
        public var at: Date
    }
    public private(set) var wake = WakeAttempt()

    @ObservationIgnored private weak var host: (any PhoneHost)?
    @ObservationIgnored public let device: (any PhoneDevice)?
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored var nextReportAt: Date?
    @ObservationIgnored var reporting = false
    @ObservationIgnored private var lastMACRefresh: Date?
    @ObservationIgnored private var links: (at: Date, list: [LANLink])?
    @ObservationIgnored public private(set) var viewport: PanelViewport?

    public init(host: any PhoneHost, device: (any PhoneDevice)?,
                now: @escaping @Sendable () -> Date = { Date() },
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep) {
        self.host = host
        self.device = device
        self.now = now
        self.sleep = sleep
    }

    // MARK: - Lifecycle

    /// Starts the once-a-second check (the host connection started).
    public func start() {
        guard task == nil else { return }
        nextReportAt = now().addingTimeInterval(BatteryReport.firstDelay)
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.tick(at: self.now())
                do { try await self.sleep(1) } catch { return }
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
        nextReportAt = nil
    }

    /// The panel showing this host changed size: reported with the next battery report, which comes soon.
    public func setViewport(_ viewport: PanelViewport?) {
        guard viewport != self.viewport else { return }
        self.viewport = viewport
        let soon = now().addingTimeInterval(BatteryReport.resizeDelay)
        if let next = nextReportAt, next > soon { nextReportAt = soon }
    }

    /// Reports the battery when due, refreshes the MACs, and ends a wake once the computer answers again.
    public func tick(at date: Date) {
        guard let host else { return }
        let online = host.isAnswering(at: date)
        if online, wake.startedAt != nil { wake.reset() }
        // a report due while the host does not answer stays due, so it goes out as soon as the host answers
        if online, let next = nextReportAt, date >= next {
            nextReportAt = date.addingTimeInterval(BatteryReport.interval)
            report()
        }
        if online, lastMACRefresh.map({ date.timeIntervalSince($0) >= Self.macRefreshInterval }) ?? true {
            lastMACRefresh = date
            Task { await self.refreshMACs() }
        }
    }

    // MARK: - Battery

    /// Sends one battery report (never retried: the next one comes in 30 s).
    func report() {
        guard !reporting, let host, let reading = device?.battery() else { return }
        let path = BatteryReport.path(reading, viewport: viewport)
        reporting = true
        Task {
            defer { self.reporting = false }
            if (try? await host.sendCommand(path)) != nil { self.lastReport = SentReport(path: path, at: self.now()) }
        }
    }

    // MARK: - Wake-on-LAN

    /// `GET /api/wake/macs`; a changed usable list replaces the stored one.
    func refreshMACs() async {
        guard let host, let answer = try? await host.serviceRead("/api/wake/macs", timeout: 4), answer.status == 200,
              let answer = try? AgentStateDecoder.decode(JSONValue.self, from: answer.body),
              let macs = WakePacket.macs(from: answer), macs != host.credentials.macs else { return }
        host.storeMACs(macs)
    }

    /// The computer's addresses a wake may trust: paired, or found by its certificate; never typed ones.
    private var verifiedAddresses: [String] {
        guard let credentials = host?.credentials else { return [] }
        return credentials.hosts + [credentials.foundHost].compactMap { $0 }
    }

    private func currentLinks(at date: Date, fresh: Bool = false) -> [LANLink] {
        if !fresh, let links, date.timeIntervalSince(links.at) < Self.linksRefreshInterval { return links.list }
        let list = device?.lanLinks() ?? []
        links = (date, list)
        return list
    }

    public func destinations(at date: Date, fresh: Bool = false) -> [WakeDestination] {
        WakePlan.destinations(verified: verifiedAddresses, links: currentLinks(at: date, fresh: fresh))
    }

    /// The computer's MACs are known and the phone is on one of its networks (checked at most every 5 s).
    public func canWake(at date: Date) -> Bool {
        guard device != nil, let macs = host?.credentials.macs, !macs.isEmpty else { return false }
        return !destinations(at: date).isEmpty
    }

    /// Sends one burst for this host. Nil when nothing could be sent (no MAC, not on its network, still cooling down).
    @discardableResult
    public func sendWake() async -> WakeOutcome? {
        let date = now()
        guard wake.canSend(at: date), let device, let host else { return nil }
        let macs = host.credentials.macs.compactMap(WakePacket.parseMAC)
        // the phone's networks as they are now, not as the button last saw them (it may have roamed since)
        let destinations = destinations(at: date, fresh: true)
        guard !macs.isEmpty, !destinations.isEmpty else { return nil }
        wake.started(at: date)
        let sleep = self.sleep
        let outcome = await WakeBurst.run(macs: macs, destinations: destinations,
                                          send: { device.sendWake($1, to: $0) },
                                          pause: { try await sleep(0.1) })
        if wake.startedAt == date { wake.finished(outcome) }
        return outcome
    }
}

extension HostConnection: PhoneHost {
    public func storeMACs(_ macs: [String]) {
        guard !isInvalidated else { return }
        var updated = credentials
        updated.macs = macs
        replaceCredentials(updated)
    }
}
