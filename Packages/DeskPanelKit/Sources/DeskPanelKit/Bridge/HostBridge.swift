import Foundation
import Observation

/// A copy that arrived from the computer: when, and how many characters (not the text).
public struct BridgeReceipt: Equatable, Sendable {
    public var at: Date
    public var characters: Int
}

/// Where the bridge puts text copied on the computer. The app passes the system pasteboard; tests pass a fake.
@MainActor
public protocol ClipboardWriter: AnyObject {
    func setString(_ text: String)
}

/// Remembers this phone's own bridge switch for each computer (not a secret: a Boolean per `HostID`).
public protocol BridgePreferences: AnyObject, Sendable {
    func receiveEnabled(for host: HostID) -> Bool?
    func setReceiveEnabled(_ enabled: Bool, for host: HostID)
}

/// `UserDefaults`-backed preferences (the app passes its App Group suite).
public final class UserDefaultsBridgePreferences: BridgePreferences, @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    private func key(_ host: HostID) -> String { "bridge.receive.\(host.rawValue)" }

    public func receiveEnabled(for host: HostID) -> Bool? {
        defaults.object(forKey: key(host)) as? Bool
    }

    public func setReceiveEnabled(_ enabled: Bool, for host: HostID) {
        defaults.set(enabled, forKey: key(host))
    }
}

/// The macOS phone bridge of one paired computer: follows that host's `GET /api/bridge/stream` and puts each copied
/// text on this device's clipboard while the app is in front, and sends this device's clipboard to that computer.
///
/// Owned by the host's `HostConnection` and started and stopped with it, so it runs only while the app is in front
/// (iOS suspends the app in the background; that part is EX-7). The last event id is kept across stops, so copies
/// made on the computer in the last two minutes are replayed when the app returns (`A/BridgeStream.cs`). Nothing
/// here is shared between hosts: each computer's event ids, status and switch are its own.
@MainActor
@Observable
public final class HostBridge {
    public enum SendState: Equatable, Sendable {
        case idle
        case sending
        case finished(BridgeSendResult, at: Date)
    }

    public nonisolated let hostID: HostID
    public private(set) var receiveStatus: BridgeReceiveStatus = .paused
    /// This phone's switch for this computer: whether text copied there lands on this device's clipboard.
    public private(set) var receiveEnabled: Bool
    /// When text from this computer last landed on the clipboard, and how long it was (the text itself is not kept).
    public private(set) var lastReceived: BridgeReceipt?
    public private(set) var receivedCount = 0
    public private(set) var sendState: SendState = .idle

    @ObservationIgnored unowned let connection: HostConnection
    @ObservationIgnored private let clipboard: (any ClipboardWriter)?
    @ObservationIgnored private let preferences: (any BridgePreferences)?
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var streamGeneration = 0
    /// The last `id:` received from this host, sent back as `Last-Event-ID`. Ids number one agent's events only.
    @ObservationIgnored private(set) var lastEventID: String?
    /// The settings the running stream was started under; a change restarts a stream that is waiting out a refusal.
    @ObservationIgnored private var startedUnder: BridgeSettings??

    init(connection: HostConnection, clipboard: (any ClipboardWriter)?, preferences: (any BridgePreferences)?) {
        self.hostID = connection.id
        self.connection = connection
        self.clipboard = clipboard
        self.preferences = preferences
        self.receiveEnabled = preferences?.receiveEnabled(for: connection.id) ?? false
    }

    /// The bridge switches this computer reports, once its config is loaded.
    public var settings: BridgeSettings? { BridgeSettings(config: connection.session.config?.config) }

    /// Whether the computer says it has a bridge (`supported`), or nil while unknown.
    public var isSupported: Bool? {
        guard connection.session.config != nil || connection.session.unavailable.contains(.config) else { return nil }
        guard let settings else { return nil }
        return settings.supported
    }

    public func setReceiveEnabled(_ enabled: Bool) {
        guard enabled != receiveEnabled else { return }
        receiveEnabled = enabled
        preferences?.setReceiveEnabled(enabled, for: hostID)
        update()
    }

    // MARK: - Receiving

    /// Starts, stops or restarts the stream to match the connection, this phone's switch and the host's config.
    /// Called when the connection starts or stops, when its config is applied, and when the switch changes.
    func update() {
        guard connection.isRunning else { return stopStream(.paused) }
        // The host refuses this device's key (the stock agent answers 403 to every request): nothing to ask.
        if connection.health.unauthorized { return stopStream(.pairAgain) }
        let settings = self.settings
        // A computer without a bridge says so whatever this phone's switch is.
        if settings?.supported == false { return stopStream(.notSupported) }
        guard receiveEnabled else { return stopStream(.phoneOff) }
        guard connection.session.config != nil || connection.session.unavailable.contains(.config) else {
            // The config (with the bridge switches) arrives within a second of connecting; ask then.
            return stopStream(.waiting)
        }
        if settings?.clipboard == false { return stopStream(.macOff) }
        if streamTask != nil {
            // A stream waiting out a refusal is asked again at once when the switches change.
            let refused = [.macOff, .notSupported].contains(receiveStatus)
            guard refused, startedUnder != .some(settings) else { return }
            stopStream(.waiting)
        }
        startedUnder = .some(settings)
        streamGeneration += 1
        let generation = streamGeneration
        receiveStatus = .waiting
        streamTask = Task { [weak self] in await self?.runStream(generation: generation) }
    }

    private func stopStream(_ status: BridgeReceiveStatus) {
        streamTask?.cancel()
        streamTask = nil
        streamGeneration += 1
        startedUnder = nil
        receiveStatus = status
    }

    private func runStream(generation: Int) async {
        let timing = connection.policy.bridge
        var failures = 0
        while !Task.isCancelled, generation == streamGeneration {
            let outcome = await streamOnce(generation: generation)
            guard !Task.isCancelled, generation == streamGeneration else { return }
            var refused = false
            switch outcome {
            case .opened:
                failures = 0
                receiveStatus = .waiting
            case let .refused(status):
                failures += 1
                refused = true
                switch status {
                case 401: receiveStatus = .pairAgain
                // The stock agent answers a key it no longer accepts with 403 too; the host's own polls tell them apart.
                case 403: receiveStatus = connection.health.unauthorized ? .pairAgain : .macOff
                case 404, 405, 501: receiveStatus = .notSupported
                default:
                    refused = false
                    receiveStatus = .waiting
                }
            case .unreachable:
                failures += 1
                receiveStatus = .waiting
            }
            let delay = timing.delay(opened: outcome == .opened, refused: refused, failures: failures)
            do { try await connection.sleepFor(delay) } catch { return }
        }
    }

    enum StreamOutcome: Equatable {
        case opened
        case refused(Int)
        case unreachable
    }

    private func streamOnce(generation: Int) async -> StreamOutcome {
        let opened = await connection.openBridgeStream(lastEventID: lastEventID)
        guard !Task.isCancelled, generation == streamGeneration else { return .unreachable }
        switch opened {
        case let .refused(status):
            return .refused(status)
        case .unreachable:
            return .unreachable
        case let .opened(body):
            receiveStatus = .connected
            var parser = SSEParser()
            do {
                for try await chunk in body {
                    guard !Task.isCancelled, generation == streamGeneration else { break }
                    for frame in parser.feed(chunk) { deliver(frame) }
                }
            } catch {
                // Broken, or silent past the idle timeout (the agent pings every 15 s): reconnect.
            }
            return .opened
        }
    }

    /// Applies one frame of the bridge stream: a clipboard event lands on the clipboard. Only while the stream is
    /// wanted (app in front, this phone's switch on).
    func deliver(_ frame: SSEFrame) {
        guard connection.isRunning, receiveEnabled else { return }
        if let id = frame.id, BridgeClipboardEvent.isValidEventID(id) { lastEventID = id }
        guard let event = BridgeClipboardEvent.parse(frame) else { return }
        clipboard?.setString(event.text)
        receivedCount += 1
        lastReceived = BridgeReceipt(at: connection.currentDate(), characters: event.text.count)
    }

    // MARK: - Sending

    /// Sends `text` to this computer's clipboard (from the `PasteButton`). One request, never retried; a second
    /// send while one is out is ignored.
    @discardableResult
    public func send(_ text: String) async -> BridgeSendResult {
        if sendState == .sending { return .unknown }
        if let refusal = BridgeText.refusal(text) {
            sendState = .finished(refusal, at: connection.currentDate())
            return refusal
        }
        sendState = .sending
        let result = await connection.postBridgeClipboard(text)
        sendState = .finished(result, at: connection.currentDate())
        switch result {
        case .macOff, .notSupported, .pairAgain:
            connection.reloadConfigSoon() // the switches on the computer may have changed
        default:
            break
        }
        return result
    }
}
