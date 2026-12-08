// Adapted from PhoneBox (https://github.com/ersinkoc/phonebox), ios/PhoneBox/PhoneBox/USB/USBLink.swift
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: split into one shared loopback listener (`USBRelay`) and one link per paired host (`USBHostLink`), so
// each host's `HostConnection` owns its own pipes and proxy port; a pipe joins the host whose token answered the
// nonce. The proxy listens on an ephemeral loopback port per host. Idle pipes are watched, so a dialer that goes
// away (cable unplugged, agent stopped) takes the link down at once instead of on the next request.

#if canImport(Network)
import Foundation
import Network

/// The phone's end of the PhoneBox USB cable relay.
///
/// iOS has no `adb reverse`: usbmuxd only opens connections *from the computer into the phone*. So the app listens
/// on `127.0.0.1:8765` and each paired agent that sees this iPhone on its cable dials in through usbmuxd:
///
/// 1. For every connection the relay sends a fresh nonce (`USBHandshake`). The answer, `HMAC-SHA256(token, nonce)`,
///    tells which paired host dialed: the pipe joins that host's `USBHostLink`. A connection that answers with no
///    paired host's key is closed, so another process that finds the loopback port cannot receive a request (and
///    its Bearer token).
/// 2. Each host's link listens on its own ephemeral loopback port. A request sent there takes one idle pipe, the
///    link writes `GO`, and the agent joins the pipe to its own Wi-Fi HTTPS listener. TLS runs end to end between
///    this app and the agent, with the host's own certificate pin and token; the cable only moves ciphertext.
///
/// The relay is shared because the port is, but it holds no host state of its own: pipes, sessions and the
/// connected flag all belong to the host's link, which belongs to that host's `HostConnection`. The listener runs
/// only while at least one link is started (the app is in front).
public final class USBRelay: @unchecked Sendable {
    /// The device port the desktop agent dials through usbmuxd (`IosUsbBridge.PhonePort`).
    public static let devicePort: UInt16 = 8765

    let queue = DispatchQueue(label: "io.github.gorapower.nativedeskpanel.usb")
    private let requestedPort: UInt16
    private let handshakeTimeout: TimeInterval
    private var listener: NWListener?
    private var listenerRetry: DispatchWorkItem?
    private var boundPort: UInt16?
    private var links: [ObjectIdentifier: USBHostLink] = [:]
    private var handshakes: [ObjectIdentifier: NWConnection] = [:]

    /// `port` 0 picks a free port (tests); the app uses `devicePort`.
    public init(port: UInt16 = USBRelay.devicePort, handshakeTimeout: TimeInterval = 5) {
        self.requestedPort = port
        self.handshakeTimeout = handshakeTimeout
    }

    /// Makes one host's link. Pass this to `HostRegistry`.
    public var linkFactory: CableLinkFactory {
        { [self] _, token in USBHostLink(relay: self, token: token) }
    }

    /// The port the listener is bound to, once it is ready (nil while stopped).
    public var listeningPort: UInt16? { queue.sync { boundPort } }

    // MARK: - Links (on `queue`)

    func attach(_ link: USBHostLink) {
        dispatchPrecondition(condition: .onQueue(queue))
        links[ObjectIdentifier(link)] = link
        syncListener()
    }

    func detach(_ link: USBHostLink) {
        dispatchPrecondition(condition: .onQueue(queue))
        links.removeValue(forKey: ObjectIdentifier(link))
        syncListener()
    }

    // MARK: - Listener

    private func syncListener() {
        guard !links.isEmpty else {
            listenerRetry?.cancel()
            listenerRetry = nil
            listener?.cancel()
            listener = nil
            boundPort = nil
            for connection in handshakes.values { connection.cancel() }
            handshakes.removeAll()
            return
        }
        guard listener == nil, listenerRetry == nil else { return }
        guard let listener = try? NWListener(using: Self.loopbackParameters(port: requestedPort)) else {
            retryListener()
            return
        }
        listener.newConnectionHandler = { [weak self, weak listener] connection in
            guard let self, let listener, self.listener === listener else {
                connection.cancel()
                return
            }
            self.acceptPipe(connection)
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, self.listener === listener else { return }
            switch state {
            case .ready:
                self.boundPort = listener.port?.rawValue
            case .failed:
                // Usually the port is taken (another app or Simulator owns 8765); try again shortly.
                self.listener = nil
                self.boundPort = nil
                listener.cancel()
                self.retryListener()
            default:
                break
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    private func retryListener() {
        guard !links.isEmpty, listenerRetry == nil else { return }
        let retry = DispatchWorkItem { [weak self] in
            self?.listenerRetry = nil
            self?.syncListener()
        }
        listenerRetry = retry
        queue.asyncAfter(deadline: .now() + 2, execute: retry)
    }

    /// TCP bound to `127.0.0.1` only: never reachable from the network.
    static func loopbackParameters(port: UInt16) -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host("127.0.0.1"),
                                                     port: NWEndpoint.Port(rawValue: port) ?? .any)
        return parameters
    }

    // MARK: - Handshake (the computer dials in)

    private func acceptPipe(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        handshakes[key] = connection
        let nonce = USBHandshake.makeNonce()
        let timeout = DispatchWorkItem { [weak connection] in connection?.cancel() }
        queue.asyncAfter(deadline: .now() + handshakeTimeout, execute: timeout)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                timeout.cancel()
                self?.handshakes.removeValue(forKey: key)
            default:
                break
            }
        }
        connection.start(queue: queue)
        connection.send(content: Data((USBHandshake.challenge(nonce: nonce) + "\n").utf8),
                        completion: .contentProcessed { error in if error != nil { connection.cancel() } })
        Self.readLine(connection) { [weak self] line in
            timeout.cancel()
            guard let self, self.handshakes.removeValue(forKey: key) != nil else {
                connection.cancel()
                return
            }
            let candidates = self.links.values.map { (id: ObjectIdentifier($0), token: $0.token) }
            guard let line,
                  let match = USBHandshake.match(authLine: line, nonce: nonce, candidates: candidates),
                  let link = self.links[match] else {
                connection.cancel()
                return
            }
            link.adopt(connection)
        }
    }

    /// Reads one newline-terminated control line a byte at a time, so no TLS byte that follows is swallowed.
    static func readLine(_ connection: NWConnection, into data: Data = Data(), completion: @escaping (String?) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { chunk, _, isComplete, error in
            var data = data
            if let chunk, !chunk.isEmpty {
                if chunk.last == 0x0A {
                    var line = String(decoding: data, as: UTF8.self)
                    if line.hasSuffix("\r") { line.removeLast() }
                    completion(line)
                    return
                }
                data.append(chunk)
                if data.count > USBHandshake.maxLineLength {
                    completion(nil)
                    return
                }
            }
            if isComplete || error != nil {
                completion(nil)
                return
            }
            readLine(connection, into: data, completion: completion)
        }
    }
}

/// One paired host's end of the cable: its authenticated pipes, the requests running on them, and the loopback port
/// its `HostConnection` sends to. Created by `USBRelay.linkFactory`; all work runs on the relay's queue.
final class USBHostLink: CableLink, @unchecked Sendable {
    let token: String
    private let relay: USBRelay
    private var queue: DispatchQueue { relay.queue }
    private var running = false
    private var onChange: (@Sendable (UInt16?) -> Void)?
    private var proxy: NWListener?
    private var proxyPort: UInt16?
    private var proxyRetry: DispatchWorkItem?
    private var idle: [Pipe] = []
    private var sessions: [ObjectIdentifier: Session] = [:]
    private var published: UInt16?
    /// Bumped by `stop()`, so a request still waiting for a pipe from before never takes one after a restart.
    private var epoch = 0

    /// How long a request waits for a pipe when every pipe is busy (the agent dials a new one within seconds).
    static let pipeWait: TimeInterval = 3

    init(relay: USBRelay, token: String) {
        self.relay = relay
        self.token = token
    }

    func start(onChange: @escaping @Sendable (UInt16?) -> Void) {
        queue.async { [self] in
            guard !running, !token.isEmpty else { return }
            running = true
            self.onChange = onChange
            published = nil
            startProxy()
            relay.attach(self)
        }
    }

    func stop() {
        queue.async { [self] in
            guard running else { return }
            running = false
            epoch += 1
            onChange = nil
            relay.detach(self)
            proxyRetry?.cancel()
            proxyRetry = nil
            proxy?.cancel()
            proxy = nil
            proxyPort = nil
            for pipe in idle { pipe.connection.cancel() }
            idle.removeAll()
            for session in sessions.values { session.end() }
            sessions.removeAll()
            published = nil
        }
    }

    // MARK: - Pipes

    /// A pipe that answered this host's nonce.
    func adopt(_ connection: NWConnection) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard running else {
            connection.cancel()
            return
        }
        let pipe = Pipe(connection: connection)
        idle.append(pipe)
        connection.stateUpdateHandler = { [weak self, weak pipe] state in
            switch state {
            case .failed, .cancelled:
                if let self, let pipe { self.pipeEnded(pipe) }
            default:
                break
            }
        }
        receive(on: pipe)
        publish()
    }

    /// Exactly one receive is outstanding on a pipe at all times. While the pipe is idle the agent sends nothing, so
    /// an end or an error means the cable or the agent went away, and any byte is a protocol error: either drops the
    /// pipe. Once a request owns the pipe, its bytes go to that request.
    private func receive(on pipe: Pipe) {
        pipe.connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self, weak pipe] data, _, isComplete, error in
            guard let self, let pipe, !pipe.ended else { return }
            guard let session = pipe.session else {
                if (data?.isEmpty ?? true), !isComplete, error == nil {
                    self.receive(on: pipe)
                } else {
                    pipe.connection.cancel()
                }
                return
            }
            guard !session.ended else { return }
            if let data, !data.isEmpty {
                session.local.send(content: data, completion: .contentProcessed { [weak self] sendError in
                    guard let self, !session.ended else { return }
                    if sendError != nil || isComplete || error != nil {
                        self.close(session)
                    } else {
                        self.receive(on: pipe)
                    }
                })
            } else if isComplete || error != nil {
                close(session)
            } else {
                receive(on: pipe)
            }
        }
    }

    private func pipeEnded(_ pipe: Pipe) {
        guard !pipe.ended else { return }
        pipe.ended = true
        idle.removeAll { $0 === pipe }
        if let session = pipe.session {
            close(session)
        } else {
            publish()
        }
    }

    // MARK: - Proxy (this host's HostConnection connects here)

    private func startProxy() {
        guard running, proxy == nil else { return }
        guard let listener = try? NWListener(using: USBRelay.loopbackParameters(port: 0)) else {
            retryProxy()
            return
        }
        listener.newConnectionHandler = { [weak self, weak listener] connection in
            guard let self, let listener, self.proxy === listener, self.running else {
                connection.cancel()
                return
            }
            connection.start(queue: self.queue)
            self.waitForPipe(connection, epoch: self.epoch, deadline: Date().addingTimeInterval(Self.pipeWait))
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, self.proxy === listener else { return }
            switch state {
            case .ready:
                self.proxyPort = listener.port?.rawValue
                self.publish()
            case .failed:
                self.proxy = nil
                self.proxyPort = nil
                listener.cancel()
                self.publish()
                self.retryProxy()
            default:
                break
            }
        }
        proxy = listener
        listener.start(queue: queue)
    }

    private func retryProxy() {
        guard running, proxyRetry == nil else { return }
        let retry = DispatchWorkItem { [weak self] in
            self?.proxyRetry = nil
            self?.startProxy()
        }
        proxyRetry = retry
        queue.asyncAfter(deadline: .now() + 1, execute: retry)
    }

    private func waitForPipe(_ local: NWConnection, epoch: Int, deadline: Date) {
        guard running, epoch == self.epoch else {
            local.cancel()
            return
        }
        if let pipe = idle.popLast() {
            serve(local, on: pipe)
            return
        }
        guard Date() < deadline else {
            local.cancel()
            return
        }
        queue.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.waitForPipe(local, epoch: epoch, deadline: deadline)
        }
    }

    private func serve(_ local: NWConnection, on pipe: Pipe) {
        let session = Session(pipe: pipe, local: local)
        sessions[ObjectIdentifier(session)] = session
        pipe.session = session
        local.stateUpdateHandler = { [weak self, weak session] state in
            switch state {
            case .failed, .cancelled:
                if let self, let session { self.close(session) }
            default:
                break
            }
        }
        pipe.connection.send(content: Data((USBHandshake.go + "\n").utf8), completion: .contentProcessed { [weak self] error in
            if error != nil { self?.close(session) }
        })
        pumpLocal(session)
        // The pipe's bytes arrive through its outstanding receive (see `receive(on:)`).
    }

    private func pumpLocal(_ session: Session) {
        session.local.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, !session.ended else { return }
            if let data, !data.isEmpty {
                session.pipe.connection.send(content: data, completion: .contentProcessed { [weak self] sendError in
                    guard let self, !session.ended else { return }
                    if sendError != nil || isComplete || error != nil {
                        self.close(session)
                    } else {
                        self.pumpLocal(session)
                    }
                })
            } else if isComplete || error != nil {
                self.close(session)
            } else {
                self.pumpLocal(session)
            }
        }
    }

    private func close(_ session: Session) {
        guard sessions.removeValue(forKey: ObjectIdentifier(session)) != nil else { return }
        session.end()
        publish()
    }

    // MARK: - State

    /// Up while the proxy listens and an authenticated pipe exists (idle or carrying a request).
    private func publish() {
        let value = running && (!idle.isEmpty || !sessions.isEmpty) ? proxyPort : nil
        guard value != published else { return }
        published = value
        onChange?(value)
    }

    private final class Pipe {
        let connection: NWConnection
        /// Weak: the session owns its pipe, and the link's `sessions` keeps the session while it runs.
        weak var session: Session?
        var ended = false

        init(connection: NWConnection) { self.connection = connection }
    }

    private final class Session {
        let pipe: Pipe
        let local: NWConnection
        private(set) var ended = false

        init(pipe: Pipe, local: NWConnection) {
            self.pipe = pipe
            self.local = local
        }

        func end() {
            guard !ended else { return }
            ended = true
            pipe.ended = true
            pipe.connection.cancel()
            local.cancel()
        }
    }
}
#endif
