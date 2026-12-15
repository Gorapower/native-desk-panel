import Foundation
import Observation

/// One computer's panel events, read and routed: the dispatch surface every feature that reacts to events uses.
///
/// One per `HostConnection` (`connection.events`), never shared: an event from one computer reaches only the
/// subscribers of that computer's connection and only its inbox.
///
/// - Every event `HostSession` delivers (once, in order; see `EventSequencer`) is read into a `PanelCommand` for this
///   phone's device id. A `goto` naming other phones is dropped here.
/// - A `notify` is added to `inbox` (the last 30, kept in the host's `HostLocalStore`) whether or not the host is on
///   screen. One of the computer's own desktop notifications (`source: "computer"`) is listed for this session only
///   and never written to the store.
/// - Then each subscriber gets the command, in subscription order. The panel showing this host subscribes for page
///   switches, toasts, chimes and vibration; the display slice (S13) subscribes for `notify.wake`.
///
/// To react to events: `let subscription = connection.events.subscribe { command in … }` and keep `subscription`
/// for as long as you listen (dropping it or calling `cancel()` ends it). `refresh` and `reload` are passed on too,
/// after the session has already asked for its resources again.
@MainActor
@Observable
public final class HostEvents {
    public nonisolated let hostID: HostID
    /// This host's notifications on this phone, newest first.
    public private(set) var inbox: NotificationInbox

    @ObservationIgnored private let deviceID: String
    @ObservationIgnored private let store: HostLocalStore
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var subscribers: [(id: Int, handler: @MainActor (PanelCommand) -> Void)] = []
    @ObservationIgnored private var nextSubscriber = 0

    public init(hostID: HostID, deviceID: String, store: HostLocalStore, now: @escaping @Sendable () -> Date = { Date() }) {
        self.hostID = hostID
        self.deviceID = deviceID
        self.store = store
        self.now = now
        inbox = store.value(NotificationInbox.self, for: NotificationInbox.storeKey) ?? NotificationInbox()
    }

    /// Calls `handler` with each command from now on, until the returned subscription is cancelled or released.
    public func subscribe(_ handler: @escaping @MainActor (PanelCommand) -> Void) -> HostEventSubscription {
        nextSubscriber += 1
        let id = nextSubscriber
        subscribers.append((id, handler))
        return HostEventSubscription { [weak self] in
            Task { @MainActor in self?.unsubscribe(id) }
        } cancelNow: { [weak self] in
            self?.unsubscribe(id)
        }
    }

    public var subscriberCount: Int { subscribers.count }

    private func unsubscribe(_ id: Int) {
        subscribers.removeAll { $0.id == id }
    }

    public func clearInbox() {
        inbox.clear()
        store.set(inbox, for: NotificationInbox.storeKey)
    }

    /// Routes one delivered event (called by the host's session).
    func receive(_ event: PanelEvent) {
        guard let command = PanelCommand(event, deviceID: deviceID) else { return }
        if case let .notify(notification) = command {
            inbox.add(notification, at: now())
            // the computer's own notifications are never stored on the phone; adding one leaves the stored list as is
            if !notification.fromComputer { store.set(inbox, for: NotificationInbox.storeKey) }
        }
        for subscriber in subscribers { subscriber.handler(command) }
    }
}

/// Keeps a `HostEvents` subscription alive; cancelled by `cancel()` or when released.
@MainActor
public final class HostEventSubscription {
    private let cancelLater: @Sendable () -> Void
    private let cancelNow: @MainActor () -> Void
    private var cancelled = false

    init(cancelLater: @escaping @Sendable () -> Void, cancelNow: @escaping @MainActor () -> Void) {
        self.cancelLater = cancelLater
        self.cancelNow = cancelNow
    }

    public func cancel() {
        guard !cancelled else { return }
        cancelled = true
        cancelNow()
    }

    deinit {
        cancelLater()
    }
}
