import Foundation
import Observation

/// One Trackpad widget's line to the computer whose page it is on. While started it keeps a WebSocket open to that
/// host's `/api/trackpad` (on the host's pinned TLS, over the cable while it is up) and sends each message on it, in
/// order; while the socket is not open, each message goes as `POST /api/trackpad` with a JSON body instead, sent once.
/// A 403 (the computer has no trackpad widget with control on) shows as `controlOff`. `stop()` (the pad left the
/// screen, or the app went to the background) closes the socket.
///
/// Like the stock web panel: a socket that closes is opened again after 2 s; a refused one after 10 s. Consecutive
/// moves (and scrolls) waiting behind a slow request are merged into one, so the pointer does not lag behind.
@MainActor
@Observable
public final class TrackpadLink {
    public enum Status: Equatable, Sendable {
        /// Not started.
        case idle
        /// Opening the socket; messages go by POST meanwhile.
        case connecting
        /// The socket is open.
        case socket
        /// The socket could not be opened; messages go by POST.
        case posting
        /// The agent refused (403): no trackpad widget with control on, on an enabled page, on the computer.
        case controlOff
        /// A POST got no answer.
        case unreachable
    }

    public private(set) var status: Status = .idle
    /// Messages sent over the socket and by POST since this link was made.
    public private(set) var sentOverSocket = 0
    public private(set) var sentByPost = 0

    public struct Timing: Sendable {
        public var reconnect: TimeInterval
        public var refusedRetry: TimeInterval
        public var keepAlive: TimeInterval

        public init(reconnect: TimeInterval = 2, refusedRetry: TimeInterval = 10, keepAlive: TimeInterval = 15) {
            self.reconnect = reconnect
            self.refusedRetry = refusedRetry
            self.keepAlive = keepAlive
        }

        public static let standard = Timing()
    }

    @ObservationIgnored private weak var host: (any TrackpadHost)?
    @ObservationIgnored private let timing: Timing
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private var running = false
    @ObservationIgnored private var socket: (any AgentWebSocket)?
    @ObservationIgnored private var connectTask: Task<Void, Never>?
    @ObservationIgnored private var senderTask: Task<Void, Never>?
    @ObservationIgnored private var pending: [TrackpadMessage] = []
    @ObservationIgnored private var generation = 0

    public init(host: any TrackpadHost, timing: Timing = .standard,
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep) {
        self.host = host
        self.timing = timing
        self.sleep = sleep
    }

    /// Whether the pad may send: started and not refused.
    public var isStarted: Bool { running }

    /// Opens the socket (the pad came on screen with the app in front). Does nothing while started.
    public func start() {
        guard !running else { return }
        running = true
        generation += 1
        closeSocket() // a socket still draining from before goes; what is left of its queue goes by POST
        if status == .idle || status == .unreachable { status = .connecting }
        let current = self.generation
        connectTask = Task { [weak self] in await self?.connectLoop(current) }
    }

    /// Closes the socket at once and drops queued input except a button release, which is still sent by POST
    /// behind a request in flight (the agent also releases a held button when its socket closes, but a `mousedown`
    /// sent by POST may land after that). Nothing else is sent until `start()`.
    public func stop() {
        guard running else { return }
        running = false
        generation += 1
        connectTask?.cancel()
        connectTask = nil
        pending.removeAll { $0 != .mouseUp }
        closeSocket()
        if status != .controlOff { status = .idle }
    }

    /// Queues one message for the computer. Ignored while stopped.
    public func send(_ message: TrackpadMessage) {
        guard running else { return }
        enqueue(message)
        if senderTask == nil {
            senderTask = Task { [weak self] in await self?.drain() }
        }
    }

    /// Queues several messages, in order.
    public func send(_ messages: [TrackpadMessage]) {
        for message in messages { send(message) }
    }

    // MARK: - Queue

    private func enqueue(_ message: TrackpadMessage) {
        if let last = pending.last {
            switch (last, message) {
            case let (.move(ax, ay), .move(bx, by)) where abs(ax + bx) <= 500 && abs(ay + by) <= 500:
                pending[pending.count - 1] = .move(dx: ax + bx, dy: ay + by)
                return
            case let (.scroll(ax, ay), .scroll(bx, by)) where abs(ax + bx) <= 1000 && abs(ay + by) <= 1000:
                pending[pending.count - 1] = .scroll(dx: ax + bx, dy: ay + by)
                return
            default:
                break
            }
        }
        pending.append(message)
    }

    private func drain() async {
        while !pending.isEmpty {
            let message = pending.removeFirst()
            if let socket {
                do {
                    try await socket.send(message.json)
                    sentOverSocket += 1
                } catch {
                    // Not sent again: a click must not land twice. The socket is opened again.
                    dropSocket(socket)
                }
            } else {
                await post(message)
            }
        }
        senderTask = nil
        if !running { closeSocket() }
    }

    private func post(_ message: TrackpadMessage) async {
        guard let host else { return }
        do {
            try await host.postTrackpad(message.data)
            sentByPost += 1
            if running, socket == nil, status != .connecting { status = .posting }
        } catch HostCommandError.refused(status: 403) {
            status = .controlOff
        } catch {
            if running, socket == nil { status = .unreachable }
        }
    }

    // MARK: - Socket

    private func connectLoop(_ generation: Int) async {
        while running, self.generation == generation, !Task.isCancelled {
            guard let host else { return }
            var delay = timing.reconnect
            do {
                let opened = try await host.openTrackpadSocket()
                guard running, self.generation == generation else {
                    opened.close()
                    return
                }
                socket = opened
                status = .socket
                let keepAlive = Task { [every = timing.keepAlive, pause = self.sleep] in
                    while !Task.isCancelled {
                        do { try await pause(every) } catch { return }
                        do { try await opened.ping() } catch {
                            opened.close()
                            return
                        }
                    }
                }
                await opened.waitForClose()
                keepAlive.cancel()
                if socket === opened { socket = nil }
                guard running, self.generation == generation else { return }
                status = .connecting
            } catch WebSocketOpenError.refused(status: 403) {
                guard running, self.generation == generation, !Task.isCancelled else { return }
                status = .controlOff
                delay = timing.refusedRetry
            } catch {
                guard running, self.generation == generation, !Task.isCancelled else { return }
                status = .posting // also after a refusal: the pad takes touches again and a POST checks again
            }
            do { try await self.sleep(delay) } catch { return }
        }
    }

    private func dropSocket(_ broken: any AgentWebSocket) {
        broken.close()
        if socket === broken { socket = nil }
    }

    private func closeSocket() {
        socket?.close()
        socket = nil
    }
}
