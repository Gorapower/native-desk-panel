import DeskPanelKit
import Foundation
import Observation

/// What one host's panel does with that host's events: page switches through the calm queue, `back`, steps,
/// rotation, the page pause, and notification toasts with chime and vibration. Owned by the `HostPanelView` showing
/// the host, so events from one computer act only on that computer's pages. The inbox lives with the connection
/// (`connection.events.inbox`) and fills even while the host is not shown.
@MainActor
@Observable
final class PanelEventsController {
    let connection: HostConnection
    @ObservationIgnored private(set) var switcher = PageSwitcher()
    /// Automatic switching is paused on the page shown.
    private(set) var isPagePaused = false
    /// The countdown card or the waiting chip.
    private(set) var notice: PageSwitcher.Notice?
    /// The notification toast on screen.
    private(set) var toast: Toast?
    /// Shown for two seconds after the page pause is turned on or off.
    private(set) var pauseFeedback: PauseFeedback?

    struct Toast: Equatable, Identifiable {
        let id = UUID()
        let notification: PanelNotification
        let until: Date
    }

    struct PauseFeedback: Equatable {
        let id = UUID()
        let paused: Bool
    }

    /// Moves the panel asks of the view (the view owns `PanelScene`).
    enum Move {
        /// An automatic switch (rule, webhook, notification, rotation): not a touch.
        case automatic(index: Int)
        /// The idle return: home, overlays closed.
        case home
        /// A relative step from the computer: like a swipe.
        case step(index: Int)
    }

    @ObservationIgnored private var subscription: HostEventSubscription?
    @ObservationIgnored private var activations = 0
    @ObservationIgnored private var chimeWindow = ChimeWindow()
    @ObservationIgnored private let feedback = PanelFeedback()
    /// Applies a move to the view's scene; set by the view.
    @ObservationIgnored var perform: (Move) -> Void = { _ in }
    /// Closes the view's sheets and overview; set by the view.
    @ObservationIgnored var closeOverlays: () -> Void = {}
    /// Starts the view's idle time again; set by the view.
    @ObservationIgnored var resetIdle: () -> Void = {}
    /// The panel's display (night screen, dim), set by the view: notifications wake it, and sounds and vibration
    /// keep quiet while the night screen shows.
    @ObservationIgnored weak var display: PanelDisplayController?
    /// The session's state revision whose rule list was looked at last.
    @ObservationIgnored private var rulesChecked: Int?
    /// Requests that arrive together are looked at together: the queue waits this long after the first one.
    @ObservationIgnored private var batchUntil: Date?

    init(connection: HostConnection) {
        self.connection = connection
    }

    /// Starts listening to the host's events (while the panel is on screen). Counted: SwiftUI may start the panel's
    /// task again before the previous one has ended, and that one's `stop()` must not end the new listening.
    func start() {
        activations += 1
        guard subscription == nil else { return }
        subscription = connection.events.subscribe { [weak self] command in self?.handle(command) }
    }

    func stop() {
        activations = max(0, activations - 1)
        guard activations == 0 else { return }
        subscription?.cancel()
        subscription = nil
        setNotice(nil)
        toast = nil
    }

    private var layout: PanelLayout? { connection.session.layout }
    private var config: JSONValue? { connection.session.config?.config }

    func context(scene: PanelScene, overlayOpen: Bool, now: Date) -> PageSwitcher.Context? {
        guard let layout = scene.layout else { return nil }
        var context = PageSwitcher.Context(layout: layout, currentIndex: scene.pageIndex,
                                           settings: SwitchSettings(config: config))
        context.overlayOpen = overlayOpen
        context.night = display?.nightOn == true
        context.promptShown = display?.promptShown == true
        context.rulesPausedUntil = connection.state?.rulesPaused.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
        context.idleDue = scene.idleReturnDue(at: now, overlayOpen: overlayOpen)
        return context
    }

    // MARK: - Events

    @ObservationIgnored private var currentScene: (() -> PanelScene)?
    @ObservationIgnored private var overlayOpen: () -> Bool = { false }

    /// Gives the controller read access to the view's scene and overlays.
    func attach(scene: @escaping () -> PanelScene, overlayOpen: @escaping () -> Bool) {
        currentScene = scene
        self.overlayOpen = overlayOpen
    }

    private func handle(_ command: PanelCommand) {
        let now = Date()
        // The toast, chime and vibration do not need the pages (they may still be loading).
        if case let .notify(notification) = command { notify(notification, at: now) }
        guard let scene = currentScene?(), let layout = scene.layout,
              let context = context(scene: scene, overlayOpen: overlayOpen(), now: now) else { return }
        let wasEmpty = switcher.queue.isEmpty
        defer {
            // The first request in an empty queue opens the window; the ones that follow within it join it.
            if wasEmpty, !switcher.queue.isEmpty { batchUntil = now.addingTimeInterval(0.25) }
        }
        switch command {
        case let .notify(notification):
            if let request = notification.pageRequest {
                switcher.request(request, layout: layout, context: context, at: now)
            }
        case let .goto(request):
            switcher.request(request, layout: layout, context: context, at: now)
        case let .back(rule):
            switcher.back(rule: rule, at: now)
        case let .step(step):
            // Like a swipe or an arrow key: no queue, and it stops at the first and last page.
            guard layout.pages.count > 1 else { return }
            let target = min(max(0, scene.pageIndex + (step == .next ? 1 : -1)), layout.pages.count - 1)
            if target != scene.pageIndex { perform(.step(index: target)) }
        case .refresh, .reload, .other:
            break // the session already asked for its data again
        }
        // Requests that arrive together are looked at together: the next tick (within 250 ms) pumps the queue.
    }

    private func notify(_ notification: PanelNotification, at now: Date) {
        toast = Toast(notification: notification, until: now.addingTimeInterval(notification.seconds))
        let settings = FeedbackSettings(config: config)
        // The chime is decided before the night screen wakes: it keeps quiet at night, and one kept quiet does not
        // open the window for the next.
        if settings.chimes(notification), display?.nightOn != true, chimeWindow.take(at: now) {
            feedback.chime(settings: settings, connection: connection)
        }
        display?.notified(notification, at: now)
        if notification.vibrate, settings.vibrate, display?.nightOn != true { feedback.vibrate(notification.vibration) }
    }

    func dismissToast() {
        toast = nil
    }

    // MARK: - The panel

    /// A real touch on the panel.
    func touched(at now: Date = Date()) {
        switcher.touched(at: now)
    }

    /// The scene shows another page (by any means).
    func pageShown(_ pageID: String?, at now: Date = Date()) {
        switcher.pageShown(pageID, at: now)
        syncPause()
    }

    private func syncPause() {
        if isPagePaused != switcher.isPagePaused { isPagePaused = switcher.isPagePaused }
    }

    func togglePagePause() {
        guard let scene = currentScene?(), let context = context(scene: scene, overlayOpen: false, now: Date()) else { return }
        let before = switcher.isPagePaused
        let after = switcher.setPagePaused(!before, context: context)
        guard after != before else { return }
        syncPause()
        feedback.tap()
        let shown = PauseFeedback(paused: after)
        pauseFeedback = shown
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if pauseFeedback == shown { pauseFeedback = nil }
        }
    }

    /// Stay on the countdown card, or dismiss on the waiting chip.
    func stay(_ request: PageSwitcher.Request) {
        feedback.tap()
        switcher.dismiss(request.id)
        // Staying when nobody seemed around counts as being around: the idle time starts again.
        if request.kind == .home { resetIdle() }
        tick(at: Date())
    }

    /// Go now.
    func go(_ request: PageSwitcher.Request) {
        feedback.tap()
        guard let scene = currentScene?(), let context = context(scene: scene, overlayOpen: overlayOpen(), now: Date()) else { return }
        apply(switcher.perform(request.id, context, at: Date()), layout: scene.layout)
    }

    /// Runs a few times a second while the panel is on screen.
    func tick(at now: Date) {
        if let toast, toast.until <= now { self.toast = nil }
        guard let scene = currentScene?(), let layout = scene.layout,
              let context = context(scene: scene, overlayOpen: overlayOpen(), now: now) else {
            setNotice(nil)
            return
        }
        // Only a new state says which rules are active: a list held from before a rule started proves nothing.
        if let state = connection.state, connection.session.stateRevision != rulesChecked {
            rulesChecked = connection.session.stateRevision
            switcher.activeRules(state.rules, at: now)
        }
        if let until = context.rulesPausedUntil, until > now { switcher.dropRuleRequests() }
        if switcher.idleReturnAllowed(context, at: now) {
            if context.currentID == context.homeID {
                closeOverlays() // only a sheet to close
                perform(.home)
            } else if switcher.rotationArmed(context, at: now) {
                closeOverlays() // rotation keeps its own page
            } else {
                switcher.requestHome(at: now)
            }
        }
        if switcher.queue.isEmpty { batchUntil = nil }
        if let until = batchUntil {
            guard now >= until else { return }
            batchUntil = nil
        }
        let step = switcher.pump(context, at: now)
        if step.buzz, display?.nightOn != true {
            feedback.vibrateIfAllowed(.countdown, settings: FeedbackSettings(config: config))
        }
        apply(step, layout: layout)
        setNotice(step.notice)
        syncPause()
        if step.move == nil, step.notice == nil, let id = switcher.rotate(context, at: now),
           let index = layout.pages.firstIndex(where: { $0.id == id }) {
            perform(.automatic(index: index))
        }
    }

    private func apply(_ step: PageSwitcher.Step, layout: PanelLayout?) {
        if step.closeOverlays { closeOverlays() }
        guard let move = step.move, let layout else { return }
        if move.kind == .home {
            perform(.home)
        } else if let index = layout.pages.firstIndex(where: { $0.id == move.pageID }) {
            perform(.automatic(index: index))
        }
        if step.notice == nil { setNotice(nil) }
    }

    private func setNotice(_ value: PageSwitcher.Notice?) {
        if notice != value { notice = value }
    }
}
