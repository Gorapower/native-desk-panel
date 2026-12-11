import Foundation
import Observation

/// The live connection to one paired computer: its own credentials, its own pinned transport, its own event stream,
/// poll fallback and retry schedule, and health. The data it receives goes into its own `HostSession`. Nothing here
/// is shared between hosts, and nothing refers to a "current" host: every view and control is handed the connection
/// it acts on.
///
/// While running, two loops work side by side:
/// - the **stream** keeps `GET /api/stream` open and applies each frame; after it drops it reconnects (at once after
///   a stream that delivered, with backoff after failed attempts);
/// - the **poll** asks `GET /api/state?ev=<seq>` every second whenever the stream is not live (no `state` frame for
///   `RetryPolicy.streamLiveWindow`), backing off on failure, and also while a `?ev=0` replay is armed after an agent
///   restart or a catch-up is due after a reconnect, even if a new stream is live. Each tick also loads the
///   session's resources that are due.
///
/// Each request tries the USB cable first while this host's `CableLink` reports an authenticated relay (the agent
/// dialed this phone through usbmuxd), then the Wi-Fi/Tailscale addresses. When the cable comes up the stream moves
/// onto it; when it goes away the stream and the requests move back to Wi-Fi.
///
/// Reads (GET) may be tried on the next address. Commands (POST, `HostConnection+Commands.swift`) are sent once to
/// one address and never retried.
///
/// The host's phone bridge (`bridge`) runs its own stream (`GET /api/bridge/stream`) beside these loops, started and
/// stopped with them; its clipboard send is a POST sent once, like a command.
@MainActor
@Observable
public final class HostConnection: Identifiable {
    public enum StreamStatus: String, Equatable, Sendable {
        case closed
        case connecting
        case open
    }

    public nonisolated let id: HostID
    public private(set) var credentials: HostCredentials
    /// This host's live data.
    public let session: HostSession
    /// This host's phone-local state (widget timers, counters, inbox, …), never shared with another host.
    public let localStore: HostLocalStore
    /// This host's events, read for this phone and routed (inbox, page switches, toasts): see `HostEvents`.
    public let events: HostEvents
    public private(set) var health: HostHealth
    /// A short description of the last failure, for the offline banner. Never contains the token.
    public var lastError: String? { lastErrorText.map(L) }
    /// Kept untranslated, so it is shown in the language of the window that shows it.
    private var lastErrorText: LocalizedText?
    /// When the next poll is due (nil while one is running or the connection is stopped).
    public private(set) var nextAttemptAt: Date?
    public private(set) var isRunning = false
    /// The Wi-Fi/Tailscale address that answered last (unchanged by answers over the cable).
    public private(set) var activeAddress: String?
    /// How the last answer arrived: over the cable or over the network at an address.
    public private(set) var activeRoute: HostRoute?
    /// The loopback port of this host's cable relay while the agent holds an authenticated pipe; nil otherwise.
    public private(set) var cablePort: UInt16?
    public private(set) var streamStatus: StreamStatus = .closed
    /// When the open stream last delivered a `state` frame.
    public private(set) var lastStreamStateAt: Date?
    /// Whether the last completed poll since `start()` found no address replying at all (an HTTP error or refusal is a
    /// reply). Cleared by any pinned reply, from a poll or the stream.
    @ObservationIgnored public private(set) var isUnreachable = false
    /// The connection ended for good (forgotten or replaced): nothing more is written to its host's local store.
    @ObservationIgnored public private(set) var isInvalidated = false

    @ObservationIgnored public let policy: RetryPolicy
    @ObservationIgnored public let thresholds: HealthThresholds
    @ObservationIgnored let transport: any AgentTransport
    @ObservationIgnored private let cable: (any CableLink)?
    @ObservationIgnored private var cableGeneration = 0
    @ObservationIgnored private var cableStarted = false
    /// The route of the open (or opening) stream.
    @ObservationIgnored private var streamRoute: HostRoute?
    /// When the stream last tried the cable.
    @ObservationIgnored private var lastCableStreamAttemptAt: Date?
    /// Stream attempts over the cable that failed in a row (reset when one delivers or the cable changes).
    @ObservationIgnored private var cableStreamFailures = 0
    @ObservationIgnored let identity: ClientIdentity
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var loads: [HostResource: (id: Int, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private var loadCounter = 0
    @ObservationIgnored private var reloadAfterLoad: Set<HostResource> = []
    @ObservationIgnored private var lastLoadStartedAt: [HostResource: Date] = [:]
    @ObservationIgnored private var wantsFullLoad = true
    @ObservationIgnored private var preferredAddressIndex = 0
    @ObservationIgnored private var _bridge: HostBridge?
    @ObservationIgnored private var _prompts: HostApprovals?
    @ObservationIgnored private var _phone: HostPhone?
    @ObservationIgnored private var _actions: TargetedActionRunner?
    /// Stores changed credentials (the registry sets it: MACs refreshed from the computer).
    @ObservationIgnored public var saveCredentials: ((HostCredentials) -> Void)?

    public init(
        credentials: HostCredentials,
        makeTransport: TransportFactory,
        makeCableLink: CableLinkFactory? = nil,
        identity: ClientIdentity,
        policy: RetryPolicy = .standard,
        thresholds: HealthThresholds = .standard,
        history: MetricsHistory = MetricsHistory(),
        localState: any HostLocalStateBackend = InMemoryHostLocalState(),
        clipboard: (any ClipboardWriter)? = nil,
        bridgePreferences: (any BridgePreferences)? = nil,
        phoneDevice: (any PhoneDevice)? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep
    ) {
        self.id = credentials.id
        self.credentials = credentials
        self.session = HostSession(hostID: credentials.id, history: history)
        self.localStore = HostLocalStore(hostID: credentials.id, backend: localState)
        let events = HostEvents(hostID: credentials.id, deviceID: identity.deviceID, store: localStore, now: now)
        self.events = events
        session.route = { [weak events] event in events?.receive(event) }
        self.transport = makeTransport(credentials.fingerprint, AgentRequest.stateTimeout)
        self.cable = makeCableLink?(credentials.id, credentials.token)
        self.identity = identity
        self.policy = policy
        self.thresholds = thresholds
        self.now = now
        self.sleep = sleep
        self.health = HostHealth(startedAt: now())
        self._bridge = HostBridge(connection: self, clipboard: clipboard, preferences: bridgePreferences)
        self._prompts = HostApprovals(connection: self)
        self._phone = HostPhone(host: self, device: phoneDevice, now: now, sleep: sleep)
    }

    /// This host's phone extras: the battery report, its MACs and the wake button (S16).
    public var phone: HostPhone { _phone! }

    /// This host's overview actions (P2): one runner per computer, shared by every card and window that shows it, so
    /// an action still out keeps its feedback and blocks a second send when a card is drawn again.
    public var actions: TargetedActionRunner {
        if let runner = _actions { return runner }
        let runner = TargetedActionRunner(host: self, now: now)
        _actions = runner
        return runner
    }

    /// Replaces this host's record with the same computer's updated one (same pin, key and addresses) and stores it.
    func replaceCredentials(_ updated: HostCredentials) {
        guard updated.id == id else { return }
        credentials = updated
        saveCredentials?(updated)
    }

    /// This host's macOS phone bridge (clipboard both ways).
    public var bridge: HostBridge { _bridge! }

    /// This host's AI permission prompts and the answers sent to it (S8).
    public var prompts: HostApprovals { _prompts! }

    public nonisolated static let taskSleep: @Sendable (TimeInterval) async throws -> Void = { seconds in
        try await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
    }

    /// The newest state (same as `session.state`).
    public var state: AgentState? { session.state }
    /// The charted samples (same as `session.history`).
    public var history: MetricsHistory { session.history }

    public func phase(at date: Date) -> HostPhase { health.phase(at: date, thresholds: thresholds) }

    /// Whether this host answers: a state arrived within `thresholds.staleAfter` and nothing failed since. What a
    /// scene's failover asks of the computer it shows and of the others.
    public func isAnswering(at date: Date) -> Bool {
        guard !health.unauthorized, health.consecutiveFailures == 0, let last = health.lastSuccessAt else { return false }
        return date.timeIntervalSince(last) <= thresholds.staleAfter
    }

    /// Whether the computer is not silent: the last completed attempt since `start()` got a reply from it (also a
    /// refusal or an error status), or none has completed yet. Upstream counts any reply from the computer on screen as
    /// an answer, so a 403 keeps the re-pair prompt on screen, and only a completed request without one starts the
    /// failover window; a first attempt still trying its addresses does not.
    public func isResponding(at date: Date) -> Bool {
        isAnswering(at: date) || !isUnreachable
    }

    /// Replaces this host's typed and found addresses (same computer, same pin and key) and reconnects, starting
    /// from the first address.
    func updateAddresses(manual: [String], found: String?) {
        credentials.manualHosts = manual
        credentials.foundHost = found
        preferredAddressIndex = 0
        if isRunning { refreshNow() }
    }

    /// Whether the stream is open and delivered a state within `streamLiveWindow`; polling pauses meanwhile.
    public func isStreaming(at date: Date) -> Bool {
        guard streamStatus == .open, let last = lastStreamStateAt else { return false }
        return date.timeIntervalSince(last) < policy.streamLiveWindow
    }

    /// Whether the agent holds an authenticated USB pipe to this phone (requests go over the cable first).
    public var isCableConnected: Bool { cablePort != nil }

    // MARK: - Lifecycle

    /// Starts the stream and the poll fallback (the app came to the foreground, or the host was paired). The first
    /// answer then reloads the config, pushed values, approvals, quotas and work, which may have changed meanwhile.
    /// Does nothing while already running.
    public func start() {
        guard !isRunning else { return }
        startCable()
        startLoops()
    }

    private func startLoops() {
        guard !isRunning else { return }
        isRunning = true
        isUnreachable = false // failures from before a suspension do not count
        wantsFullLoad = true
        lastLoadStartedAt = [:]
        session.clearUnavailable()
        if health.lastSuccessAt == nil { health.startedAt = now() }
        pollTask = Task { [weak self] in await self?.runPolling() }
        if policy.streamEnabled {
            streamTask = Task { [weak self] in await self?.runStream() }
        }
        bridge.update()
        phone.start()
    }

    /// Stops streaming, polling and loading, and closes the cable relay (app in the background, host forgotten).
    /// Keeps the last data.
    public func stop() {
        stopCable()
        stopLoops()
    }

    private func stopLoops() {
        pollTask?.cancel()
        streamTask?.cancel()
        for load in loads.values { load.task.cancel() }
        pollTask = nil
        streamTask = nil
        loads = [:]
        reloadAfterLoad = []
        isRunning = false
        nextAttemptAt = nil
        streamStatus = .closed
        streamRoute = nil
        lastStreamStateAt = nil
        bridge.update()
        phone.stop()
    }

    /// Asks the host now instead of waiting (the "Retry now" button); reconnects the stream. Keeps the cable's pipes.
    public func refreshNow() {
        stopLoops()
        startCable()
        startLoops()
    }

    /// Ends the connection for good: the host was forgotten or replaced.
    public func invalidate() {
        isInvalidated = true
        stop()
        transport.invalidate()
    }

    // MARK: - Cable

    private func startCable() {
        guard let cable, !cableStarted else { return }
        cableStarted = true
        cableGeneration += 1
        let generation = cableGeneration
        cable.start { [weak self] port in
            Task { @MainActor [weak self] in self?.cableChanged(port, generation: generation) }
        }
    }

    private func stopCable() {
        guard let cable, cableStarted else { return }
        cableStarted = false
        cableGeneration += 1
        cable.stop()
        cablePort = nil
        if activeRoute == .cable { activeRoute = nil }
    }

    /// The cable came up or went down. The stream moves to the cable when it comes up and back to Wi-Fi when it
    /// goes down (its pipe is gone, so waiting for the read to fail would only delay that).
    private func cableChanged(_ port: UInt16?, generation: Int) {
        guard generation == cableGeneration, cableStarted, port != cablePort else { return }
        cablePort = port
        cableStreamFailures = 0
        if port == nil, activeRoute == .cable { activeRoute = nil }
        guard isRunning, policy.streamEnabled else { return }
        let onCable = streamRoute == .cable
        if (port != nil && !onCable) || (port == nil && onCable) { restartStream() }
    }

    /// The cable is up but the stream fell back to Wi-Fi (its cable attempt failed): try the cable again now and then.
    private func retryCableStreamIfDue(at date: Date) {
        guard policy.streamEnabled, cablePort != nil, streamStatus == .open, case .network = streamRoute else { return }
        if let last = lastCableStreamAttemptAt,
           date.timeIntervalSince(last) < policy.cableRetryDelay(afterFailures: cableStreamFailures) { return }
        restartStream()
    }

    private func restartStream() {
        streamTask?.cancel()
        streamStatus = .closed
        streamRoute = nil
        lastStreamStateAt = nil
        streamTask = Task { [weak self] in await self?.runStream() }
    }

    /// Where a request may go, in order: the cable while it is up, then the addresses from the one that answered last.
    struct Endpoint {
        let route: HostRoute
        let host: String
        let port: Int
        /// The index in `credentials.addresses` (nil for the cable).
        let addressIndex: Int?
    }

    func endpoints() -> [Endpoint] {
        var list: [Endpoint] = []
        if let cablePort {
            list.append(Endpoint(route: .cable, host: "127.0.0.1", port: Int(cablePort), addressIndex: nil))
        }
        let addresses = credentials.addresses
        let start = addresses.isEmpty ? 0 : preferredAddressIndex % addresses.count
        for offset in 0..<addresses.count {
            let index = (start + offset) % addresses.count
            list.append(Endpoint(route: .network(addresses[index]), host: addresses[index], port: credentials.port,
                                 addressIndex: index))
        }
        return list
    }

    // MARK: - Polling

    private func runPolling() async {
        while !Task.isCancelled {
            let delay: TimeInterval
            if !isStreaming(at: now()) || session.sequencer.needsPoll {
                delay = await pollOnce()
            } else {
                delay = policy.pollInterval // the live stream answers
            }
            guard !Task.isCancelled else { return }
            retryCableStreamIfDue(at: now())
            loadDueResources(at: now())
            nextAttemptAt = now().addingTimeInterval(delay)
            do { try await sleep(delay) } catch { return }
        }
    }

    /// Sends one `GET /api/state` (with `?ev=` for events, `?ev=0` while a replay is armed), applies the answer, and
    /// returns the delay before the next poll.
    @discardableResult
    public func pollOnce() async -> TimeInterval {
        nextAttemptAt = nil
        let ticket = session.pollTicket
        let path = ticket.ev.map { "/api/state?ev=\($0)" } ?? "/api/state"
        let result = await fetch(path)
        // A request cut short by stop()/refreshNow() says nothing about the host.
        if Task.isCancelled { return policy.pollInterval }
        let at = now()
        if case .unreachable = result {
            if !isStreaming(at: at) { isUnreachable = true } // a failed replay poll beside a live stream is not an outage
        } else {
            isUnreachable = false
        }
        switch result {
        case let .answer(200, body, endpoint):
            guard let state = try? AgentStateDecoder.decode(body) else {
                recordFailure(LT("The agent's answer could not be read."), at: at)
                break
            }
            let update = session.applyPolled(state, ticket: ticket, at: at)
            recordAnswer(endpoint, at: at, newSample: update.newSample)
            handle(update)
        case let .answer(status, _, _) where status == 401 || status == 403:
            recordRefusal(status: status, at: at)
        case let .answer(status, _, _):
            recordFailure(LT("The agent answered HTTP \(status)."), at: at)
        case let .unreachable(message):
            recordFailure(message, at: at)
        }
        if health.unauthorized { return policy.maxBackoff }
        return policy.delay(afterConsecutiveFailures: health.consecutiveFailures)
    }

    private func recordAnswer(_ endpoint: Endpoint, at time: Date, newSample: Bool) {
        isUnreachable = false
        if let index = endpoint.addressIndex {
            preferredAddressIndex = index
            activeAddress = endpoint.host
        }
        activeRoute = endpoint.route
        lastErrorText = nil
        health.lastSuccessAt = time
        health.consecutiveFailures = 0
        let wasRefused = health.unauthorized
        health.unauthorized = false
        if newSample { health.lastFreshSampleAt = time }
        if wasRefused { bridge.update() }
    }

    private func recordRefusal(status: Int, at time: Date) {
        // While a stream is live the host answers; a failed replay poll stays armed and is simply retried.
        guard !isStreaming(at: time) else { return }
        health.unauthorized = true
        health.consecutiveFailures += 1
        lastErrorText = LT("The computer refused this device's key (HTTP \(status)). Pair again from the computer's settings.")
        bridge.update()
    }

    private func recordFailure(_ message: LocalizedText, at time: Date) {
        guard !isStreaming(at: time) else { return }
        // The refusal is only known while the agent keeps answering 403; an unreachable host is offline.
        let wasRefused = health.unauthorized
        health.unauthorized = false
        if wasRefused { bridge.update() }
        health.consecutiveFailures += 1
        lastErrorText = message
        wantsFullLoad = true // what changed while it was away is loaded when it answers again
    }

    // MARK: - Stream

    private func runStream() async {
        var failures = 0
        while !Task.isCancelled {
            let delivered = await streamOnce()
            guard !Task.isCancelled else { return }
            failures = delivered ? 0 : failures + 1
            do { try await sleep(policy.streamDelay(afterConsecutiveFailures: failures)) } catch { return }
        }
    }

    /// Opens the stream on the first address that accepts it and reads it until it ends. Returns whether it
    /// delivered a state.
    private func streamOnce() async -> Bool {
        let endpoints = endpoints() // taken now: another request may move the preferred address while this one waits
        guard !endpoints.isEmpty else { return false }
        for endpoint in endpoints {
            guard !Task.isCancelled else { return false }
            guard let request = AgentRequest.stream(host: endpoint.host, port: endpoint.port, token: credentials.token,
                                                    identity: identity) else { continue }
            streamStatus = .connecting
            streamRoute = endpoint.route
            if endpoint.route == .cable { lastCableStreamAttemptAt = now() }
            let response: HTTPURLResponse
            let body: AsyncThrowingStream<Data, Error>
            do {
                (response, body) = try await transport.openStream(request)
            } catch {
                if endpoint.route == .cable, !Task.isCancelled { cableStreamFailures += 1 }
                continue // the next address; the poll reports the failure
            }
            guard !Task.isCancelled else { return false }
            isUnreachable = false // a refusal is a reply too
            guard response.statusCode == 200 else {
                streamStatus = .closed
                streamRoute = nil
                return false // refused: every address belongs to the same agent
            }
            streamStatus = .open
            session.streamOpened()
            var parser = SSEParser()
            var delivered = false
            do {
                for try await chunk in body {
                    guard !Task.isCancelled else { break }
                    for frame in parser.feed(chunk) {
                        if apply(frame, endpoint: endpoint) { delivered = true }
                    }
                }
            } catch {
                // Broken or silent too long: reconnect.
            }
            guard !Task.isCancelled else { return false }
            streamStatus = .closed
            streamRoute = nil
            lastStreamStateAt = nil
            if !delivered, endpoint.route == .cable {
                // The cable answered but its stream ended before any state: count it and try Wi-Fi now.
                cableStreamFailures += 1
                continue
            }
            return delivered
        }
        // A cancelled attempt must not reset the state of the stream that replaced it.
        guard !Task.isCancelled else { return false }
        streamStatus = .closed
        streamRoute = nil
        return false
    }

    /// Applies one frame; returns whether it was a state.
    private func apply(_ frame: SSEFrame, endpoint: Endpoint) -> Bool {
        let at = now()
        let update = session.applyStream(frame, at: at)
        // Any state frame is the stream's heartbeat, also one a little older than a poll answer shown meanwhile.
        let isState = update.received
        if isState {
            if endpoint.route == .cable { cableStreamFailures = 0 }
            lastStreamStateAt = at
            recordAnswer(endpoint, at: at, newSample: update.newSample)
        }
        handle(update)
        return isState
    }

    // MARK: - Resources

    private func handle(_ update: HostSession.Update) {
        if update.applied, wantsFullLoad {
            wantsFullLoad = false
            for resource in HostResource.allCases where resource != .work || !isStreaming(at: now()) {
                load(resource)
            }
        }
        for resource in update.loads { load(resource) }
        for resource in update.forcedLoads { load(resource, force: true) }
    }

    /// Loads the periodic resources that are due (config every 60 s, approvals 5 s, quotas 30 s, work 3 s without
    /// a stream and every `streamingWorkInterval` beside one), only while the host answers.
    private func loadDueResources(at date: Date) {
        guard isRunning, health.lastSuccessAt != nil, health.consecutiveFailures == 0, !health.unauthorized else { return }
        for (resource, var interval) in policy.refreshIntervals {
            if resource == .work, isStreaming(at: date) { interval = policy.streamingWorkInterval }
            if let last = lastLoadStartedAt[resource], date.timeIntervalSince(last) < interval { continue }
            load(resource)
        }
    }

    /// Loads one resource into the session. One load per resource at a time; `force` queues another after a running
    /// one (its answer may predate the change that asked). Unavailable resources are skipped unless forced.
    func load(_ resource: HostResource, force: Bool = false) {
        guard isRunning else { return }
        if loads[resource] != nil {
            if force { reloadAfterLoad.insert(resource) }
            return
        }
        if session.unavailable.contains(resource), !force { return }
        loadCounter += 1
        let id = loadCounter
        lastLoadStartedAt[resource] = now()
        let marker = session.loadMarker()
        let task = Task { [weak self] in
            guard let self else { return }
            let result = await self.fetch(resource.path)
            guard !Task.isCancelled, self.loads[resource]?.id == id else { return }
            self.loads[resource] = nil
            switch result {
            case let .answer(200, body, _):
                self.session.apply(resource, body: body, marker: marker)
            case let .answer(status, _, _) where [403, 404, 501].contains(status):
                self.session.markUnavailable(resource)
            default:
                break // retried when next due
            }
            if resource == .config { self.bridge.update() }
            if self.reloadAfterLoad.remove(resource) != nil { self.load(resource, force: true) }
        }
        loads[resource] = (id, task)
    }

    // MARK: - Requests

    enum FetchResult {
        case answer(status: Int, body: Data, endpoint: Endpoint)
        case unreachable(LocalizedText)
    }

    /// Sends one GET over the cable while it is up, then to the host's addresses from the one that answered last.
    /// Only for GETs: a request that may have reached the agent is never sent again unless it is a read.
    private func fetch(_ path: String) async -> FetchResult {
        let endpoints = endpoints() // taken now: another request may move the preferred address while this one waits
        guard !endpoints.isEmpty else { return .unreachable(LT("No address stored for this computer.")) }
        var lastFailure: LocalizedText = LT("No answer.")
        for endpoint in endpoints {
            if Task.isCancelled { return .unreachable(LT("The request was cancelled.")) }
            guard let request = AgentRequest.get(host: endpoint.host, port: endpoint.port, path: path,
                                                 token: credentials.token, identity: identity) else { continue }
            precondition(request.httpMethod == "GET", "only reads are retried on another address")
            let place = endpoint.route == .cable ? L("the USB cable") : endpoint.host
            do {
                let (response, body) = try await transport.send(request)
                return .answer(status: response.statusCode, body: body, endpoint: endpoint)
            } catch let error as TransportError {
                lastFailure = Self.describe(error, address: place)
            } catch {
                lastFailure = LT("No answer from \(place).")
            }
        }
        return .unreachable(lastFailure)
    }

    // MARK: - Phone bridge

    enum BridgeStreamOpen {
        case opened(AsyncThrowingStream<Data, Error>)
        case refused(Int)
        case unreachable
    }

    /// Opens `GET /api/bridge/stream` on the first route that accepts a connection (cable first, then the addresses).
    func openBridgeStream(lastEventID: String?) async -> BridgeStreamOpen {
        for endpoint in endpoints() {
            guard !Task.isCancelled else { return .unreachable }
            guard let request = AgentRequest.bridgeStream(host: endpoint.host, port: endpoint.port, token: credentials.token,
                                                          identity: identity, lastEventID: lastEventID,
                                                          idleTimeout: policy.bridge.idleTimeout) else { continue }
            do {
                let (response, body) = try await transport.openStream(request)
                guard response.statusCode == 200 else { return .refused(response.statusCode) }
                return .opened(body)
            } catch {
                continue // the next address
            }
        }
        return .unreachable
    }

    /// Sends `POST /api/bridge/clipboard` once, over the cable while it is up, else to the address that answered last.
    /// Never sent again, also not to another address: the first may have received it.
    func postBridgeClipboard(_ text: String) async -> BridgeSendResult {
        guard let endpoint = endpoints().first else { return .unreachable(L("No address stored for this computer.")) }
        let result = await BridgeClipboardSender.send(text, host: endpoint.host, port: endpoint.port, token: credentials.token,
                                                      identity: identity, transport: transport)
        if case .unreachable = result, endpoint.route == .cable {
            return .unreachable(L("Could not reach the computer over the USB cable."))
        }
        return result
    }

    /// Reloads the config now (the bridge learned that the computer's switches may have changed).
    func reloadConfigSoon() {
        load(.config, force: true)
    }

    func sleepFor(_ seconds: TimeInterval) async throws {
        try await sleep(seconds)
    }

    func currentDate() -> Date { now() }

    /// Reads one agent path that is not a session resource (a custom sound, an icon): a GET over the same routes as
    /// the session's reads. Throws `HostCommandError.refused` for another status than 200 and `.noAnswer` when no
    /// route answered.
    public func read(_ path: String) async throws -> Data {
        switch await fetch(path) {
        case let .answer(200, body, _): return body
        case let .answer(status, _, _): throw HostCommandError.refused(status: status)
        case .unreachable: throw HostCommandError.noAnswer
        }
    }

    nonisolated static func describe(_ error: TransportError, address: String) -> LocalizedText {
        switch error {
        case .certificateMismatch:
            return LT("The computer at \(address) has a different certificate than the one paired.")
        case .cannotConnect:
            return LT("Could not connect to \(address).")
        case .timedOut:
            return LT("\(address) did not answer in time.")
        case .cancelled:
            return LT("The request was cancelled.")
        case .other:
            return LT("No answer from \(address).")
        }
    }
}
