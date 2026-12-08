import Foundation
import Observation

/// The live connection to one paired computer: its own credentials, its own pinned transport, its own poll and
/// retry schedule, health and metrics history. Nothing here is shared between hosts, and nothing refers to a
/// "current" host: every view and control is handed the connection it acts on.
@MainActor
@Observable
public final class HostConnection: Identifiable {
    public nonisolated let id: HostID
    public private(set) var credentials: HostCredentials
    /// The newest decoded `/api/state` answer.
    public private(set) var state: AgentState?
    public private(set) var health: HostHealth
    public private(set) var history: MetricsHistory
    /// A short description of the last failure, for the offline banner. Never contains the token.
    public private(set) var lastError: String?
    /// When the next request is due (nil while one is running or the connection is stopped).
    public private(set) var nextAttemptAt: Date?
    public private(set) var isRunning = false
    /// The address that answered last.
    public private(set) var activeAddress: String?

    @ObservationIgnored public let policy: RetryPolicy
    @ObservationIgnored public let thresholds: HealthThresholds
    @ObservationIgnored private let transport: any AgentTransport
    @ObservationIgnored private let identity: ClientIdentity
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastSampleIdentity: String?
    @ObservationIgnored private var preferredAddressIndex = 0

    public init(
        credentials: HostCredentials,
        makeTransport: TransportFactory,
        identity: ClientIdentity,
        policy: RetryPolicy = .standard,
        thresholds: HealthThresholds = .standard,
        history: MetricsHistory = MetricsHistory(),
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep
    ) {
        self.id = credentials.id
        self.credentials = credentials
        self.transport = makeTransport(credentials.fingerprint, AgentRequest.stateTimeout)
        self.identity = identity
        self.policy = policy
        self.thresholds = thresholds
        self.history = history
        self.now = now
        self.sleep = sleep
        self.health = HostHealth(startedAt: now())
    }

    public nonisolated static let taskSleep: @Sendable (TimeInterval) async throws -> Void = { seconds in
        try await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
    }

    public func phase(at date: Date) -> HostPhase { health.phase(at: date, thresholds: thresholds) }

    // MARK: - Schedule

    /// Starts polling this host. Does nothing while already running.
    public func start() {
        guard loop == nil else { return }
        isRunning = true
        if health.lastSuccessAt == nil { health.startedAt = now() }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let delay = await self.pollOnce()
                guard !Task.isCancelled else { return }
                self.nextAttemptAt = self.now().addingTimeInterval(delay)
                do { try await self.sleep(delay) } catch { return }
            }
        }
    }

    /// Stops polling (app in the background, host forgotten). Keeps the last data.
    public func stop() {
        loop?.cancel()
        loop = nil
        isRunning = false
        nextAttemptAt = nil
    }

    /// Asks the host now instead of waiting for the scheduled request (the "Retry now" button).
    public func refreshNow() {
        stop()
        start()
    }

    /// Ends the connection for good: the host was forgotten or replaced.
    public func invalidate() {
        stop()
        transport.invalidate()
    }

    // MARK: - One request

    /// Sends one `GET /api/state`, applies the result, and returns the delay before the next request.
    @discardableResult
    public func pollOnce() async -> TimeInterval {
        nextAttemptAt = nil
        let outcome = await fetchState()
        // A request cut short by stop()/refreshNow() says nothing about the host.
        if Task.isCancelled { return policy.pollInterval }
        apply(outcome, at: now())
        if health.unauthorized { return policy.maxBackoff }
        return policy.delay(afterConsecutiveFailures: health.consecutiveFailures)
    }

    enum Outcome {
        case success(AgentState, address: String, index: Int)
        case unauthorized(status: Int)
        case failure(String)
    }

    /// Tries the host's addresses, starting with the one that answered last. A GET is safe to send to another address.
    private func fetchState() async -> Outcome {
        let addresses = credentials.hosts
        guard !addresses.isEmpty else { return .failure("No address stored for this computer.") }
        var lastFailure = "No answer."
        for offset in 0..<addresses.count {
            let index = (preferredAddressIndex + offset) % addresses.count
            let address = addresses[index]
            if Task.isCancelled { return .failure("The request was cancelled.") }
            guard let request = AgentRequest.state(host: address, port: credentials.port, token: credentials.token, identity: identity) else { continue }
            do {
                let (response, body) = try await transport.send(request)
                switch response.statusCode {
                case 200:
                    do {
                        let state = try AgentStateDecoder.decode(body)
                        return .success(state, address: address, index: index)
                    } catch {
                        return .failure("The agent's answer could not be read.")
                    }
                case 401, 403:
                    return .unauthorized(status: response.statusCode)
                default:
                    return .failure("The agent answered HTTP \(response.statusCode).")
                }
            } catch let error as TransportError {
                lastFailure = Self.describe(error, address: address)
            } catch {
                lastFailure = "No answer from \(address)."
            }
        }
        return .failure(lastFailure)
    }

    func apply(_ outcome: Outcome, at time: Date) {
        switch outcome {
        case let .success(state, address, index):
            preferredAddressIndex = index
            self.state = state
            activeAddress = address
            lastError = nil
            health.lastSuccessAt = time
            health.consecutiveFailures = 0
            health.unauthorized = false
            if let pc = state.pc {
                // Agents without `seq` get every answer counted as a new sample.
                let identity = pc.sampleIdentity
                if identity == nil || identity != lastSampleIdentity || health.lastFreshSampleAt == nil {
                    lastSampleIdentity = identity
                    health.lastFreshSampleAt = time
                    history.append(MetricPoint(date: time, snapshot: pc))
                }
            }
        case let .unauthorized(status):
            health.unauthorized = true
            health.consecutiveFailures += 1
            lastError = "The computer refused this device's key (HTTP \(status)). Pair again from the computer's settings."
        case let .failure(message):
            // The refusal is only known while the agent keeps answering 403; an unreachable host is offline.
            health.unauthorized = false
            health.consecutiveFailures += 1
            lastError = message
        }
    }

    static func describe(_ error: TransportError, address: String) -> String {
        switch error {
        case .certificateMismatch:
            return "The computer at \(address) has a different certificate than the one paired."
        case .cannotConnect:
            return "Could not connect to \(address)."
        case .timedOut:
            return "\(address) did not answer in time."
        case .cancelled:
            return "The request was cancelled."
        case .other:
            return "No answer from \(address)."
        }
    }
}
