// Adapted from PhoneBox (https://github.com/ersinkoc/phonebox), android/app/src/main/assets/www/main.js
// (calm page switching: requestPage, requestBack, idleDue, perform, dismiss, nextRequest, waitReason, pump; automatic
// rotation: rotationPages, rotationDue, rotationArmed, rotationTick; page pause: setPagePaused; applyState's rule list).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: a value type driven by explicit time and a `Context` instead of globals and timers; pages are kept by id
// rather than by index, so a new layout cannot point a waiting request at another page; it returns what to show and
// where to go, and the panel view does the moving.
import Foundation

/// The page-switch settings of a host's `config.display` (Settings › Display › Page switching on the computer).
public struct SwitchSettings: Equatable, Sendable {
    /// `switchCountdownSec`: the countdown before an automatic switch (default 3 s).
    public var countdown: Double
    /// `touchGraceSec`: no automatic switch this long after the last touch (default 20 s).
    public var touchGrace: Double
    /// `minDwellSec`: at least this long between automatic switches (default 15 s).
    public var minDwell: Double
    /// `holdMaxMin`: a rule holds its page at most this long, in minutes (default 30, 0 = no limit).
    public var holdMaxMinutes: Double
    /// `rotationEnabled`: step through pages on its own.
    public var rotationEnabled: Bool
    /// `rotationSec`, 5 s to an hour (default 15).
    public var rotationSeconds: Double
    /// `rotationPages`: the pages to step through, in order; nil or empty = every page.
    public var rotationPages: [String]?

    public init(countdown: Double = 3, touchGrace: Double = 20, minDwell: Double = 15, holdMaxMinutes: Double = 30,
                rotationEnabled: Bool = false, rotationSeconds: Double = 15, rotationPages: [String]? = nil) {
        self.countdown = countdown
        self.touchGrace = touchGrace
        self.minDwell = minDwell
        self.holdMaxMinutes = holdMaxMinutes
        self.rotationEnabled = rotationEnabled
        self.rotationSeconds = min(3600, max(5, rotationSeconds))
        self.rotationPages = rotationPages
    }

    /// Reads the `config` object of `GET /api/config`.
    public init(config: JSONValue?) {
        let d = config?["display"] ?? .null
        let rotation = d["rotationSec"]?.lenientDouble ?? 0
        self.init(countdown: d["switchCountdownSec"]?.lenientDouble ?? 3,
                  touchGrace: d["touchGraceSec"]?.lenientDouble ?? 20,
                  minDwell: d["minDwellSec"]?.lenientDouble ?? 15,
                  holdMaxMinutes: d["holdMaxMin"]?.lenientDouble ?? 30,
                  rotationEnabled: d["rotationEnabled"]?.boolValue == true,
                  rotationSeconds: rotation > 0 ? rotation : 15,
                  rotationPages: d["rotationPages"]?.arrayValue?.compactMap(\.stringValue))
    }

    var holdMax: TimeInterval { holdMaxMinutes * 60 }
}

/// Calm page switching for one panel (one host's pages in one window), automatic rotation and the page pause.
///
/// Rules, webhooks, notifications and the idle return *ask* for a page instead of jumping to it:
/// - A request waits while the panel is in use (an open sheet or overview, a touch within `touchGraceSec`), while
///   the last automatic switch is recent (`minDwellSec`), while the page is paused, and behind a permission prompt.
///   A macro's `page:` step (`now`) skips the touch grace and the dwell and goes first.
/// - Then it counts down on screen ("Switching to AI in 3…", `switchCountdownSec` or the request's own `countdown`)
///   with **Stay** (drop it) and **Go now**.
/// - Requests that arrive together are merged: the highest priority goes first, then the oldest; a rule's request
///   replaces its earlier one; a rule that ends (`back`) before its turn is dropped.
/// - A rule with `hold` keeps its page while it is active: no idle return, no rotation and no lower-priority rule
///   takes it over, for at most `holdMaxMin`. Its `back` returns to the page it came from, unless the user moved on.
///   A `back` missed while offline is caught from `state.rules` (the active rule ids).
///
/// Rotation steps through the chosen pages every `rotationSec` without queueing: a step that cannot happen now is
/// skipped. The page pause (one tap on the panel) stops rotation, the idle return and rule switches on the page shown;
/// moving to another page ends it.
///
/// Pure and synchronous: the panel calls `pump(_:at:)` a few times a second with its `Context`, shows the returned
/// notice, and moves to the returned page.
public struct PageSwitcher: Sendable {
    public enum Kind: String, Equatable, Sendable {
        case goto
        case back
        case home
    }

    public struct Request: Equatable, Sendable, Identifiable {
        public let id: Int
        public var kind: Kind
        public var rule: String?
        public var name: String?
        public var detail: String
        /// The page to show (for `home`, filled in when it goes).
        public var pageID: String
        public var hold: Bool
        public var priority: Int
        public var countdown: Double?
        public var now: Bool
        public var at: Date
    }

    /// A rule holding its page.
    public struct Hold: Equatable, Sendable {
        public var rule: String
        public var name: String?
        public var pageID: String
        /// The page it came from (where its `back` returns).
        public var fromID: String
        public var at: Date
        public var priority: Int
    }

    public enum WaitReason: Equatable, Sendable {
        /// Behind a permission prompt.
        case prompt
        /// The page is paused.
        case paused
        /// The panel is in use (a touch within the grace time, or an open sheet).
        case busy
        /// The last automatic switch was recent: goes in this many seconds.
        case dwell(seconds: Int)
    }

    /// What the panel shows about the next request.
    public enum Notice: Equatable, Sendable {
        /// The next request has to wait; a small chip with Go and dismiss.
        case waiting(Request, reason: WaitReason, more: Int)
        /// It is counting down; the card with Stay and Go now.
        case countdown(Request, until: Date, total: Double, more: Int)
    }

    /// Where an automatic switch goes.
    public struct Move: Equatable, Sendable {
        public var pageID: String
        public var kind: Kind
    }

    /// The result of one `pump`.
    public struct Step: Equatable, Sendable {
        public var notice: Notice?
        /// Go to this page now.
        public var move: Move?
        /// The idle return went: close any sheet and overview (also when already home).
        public var closeOverlays = false
        /// A countdown started: a short buzz.
        public var buzz = false
    }

    /// The panel's situation, given at each call.
    public struct Context: Equatable, Sendable {
        public var pageIDs: [String]
        public var currentID: String?
        public var homeID: String?
        public var settings: SwitchSettings
        /// A sheet or the overview is open.
        public var overlayOpen: Bool
        /// A permission prompt is on screen (S8).
        public var promptShown: Bool
        /// The night screen is on (S13): switches go without a countdown, rotation stops.
        public var night: Bool
        /// The computer's rules are paused until then.
        public var rulesPausedUntil: Date?
        /// The idle return is due by the page's idle time (`PanelScene.idleReturnDue`).
        public var idleDue: Bool

        public init(pageIDs: [String], currentID: String?, homeID: String?, settings: SwitchSettings = SwitchSettings(),
                    overlayOpen: Bool = false, promptShown: Bool = false, night: Bool = false,
                    rulesPausedUntil: Date? = nil, idleDue: Bool = false) {
            self.pageIDs = pageIDs
            self.currentID = currentID
            self.homeID = homeID
            self.settings = settings
            self.overlayOpen = overlayOpen
            self.promptShown = promptShown
            self.night = night
            self.rulesPausedUntil = rulesPausedUntil
            self.idleDue = idleDue
        }

        public init(layout: PanelLayout, currentIndex: Int, settings: SwitchSettings) {
            let ids = layout.pages.map(\.id)
            self.init(pageIDs: ids, currentID: ids.indices.contains(currentIndex) ? ids[currentIndex] : nil,
                      homeID: ids.indices.contains(layout.homeIndex) ? ids[layout.homeIndex] : nil, settings: settings)
        }

        func rulesPaused(at now: Date) -> Bool { rulesPausedUntil.map { $0 > now } ?? false }
    }

    /// The `state.rules` grace: a hold younger than this is not undone by a rule list that lacks it (the list may
    /// predate the rule).
    public static let ruleListGrace: TimeInterval = 8

    public private(set) var queue: [Request] = []
    public private(set) var hold: Hold?
    public private(set) var isPagePaused = false
    public private(set) var pausedPageID: String?
    /// The last real touch (rules wait `touchGraceSec` after it).
    public private(set) var lastUserTouch: Date = .distantPast
    /// The last automatic switch by a rule, webhook or notification (for `minDwellSec`).
    public private(set) var lastAutoSwitch: Date = .distantPast
    private var countdown: (requestID: Int, until: Date, total: Double)?
    private var rotationAt: Date
    private var nextID = 1

    public init(now: Date = Date()) {
        rotationAt = now
    }

    // MARK: - Requests

    /// A `goto` (or a notification's page) asks for a page. Ignored when the page does not exist.
    public mutating func request(_ request: PageRequest, layout: PanelLayout, context: Context, at now: Date) {
        guard let index = layout.index(ofPage: request.page) else { return }
        let pageID = layout.pages[index].id
        if let rule = request.rule {
            // The rule ended and came back before its "back" ran: just stay.
            let hadBack = queue.contains { $0.kind == .back && $0.rule == rule }
            queue.removeAll { $0.rule == rule }
            if hadBack, var hold, hold.rule == rule, context.currentID == hold.pageID {
                hold.at = now
                self.hold = hold
                return
            }
        }
        append(kind: .goto, rule: request.rule, name: request.name, detail: request.detail, pageID: pageID,
               hold: request.hold, priority: request.priority, countdown: request.countdown, now: request.now, at: now)
    }

    /// A rule ended (`back`): undo its held switch, or drop its request if it has not gone yet.
    public mutating func back(rule: String, at now: Date) {
        if let queued = queue.firstIndex(where: { $0.kind == .goto && $0.rule == rule }) {
            queue.remove(at: queued)
            return
        }
        guard let hold, hold.rule == rule, !queue.contains(where: { $0.kind == .back && $0.rule == rule }) else { return }
        append(kind: .back, rule: rule, name: hold.name, detail: "", pageID: hold.fromID, hold: false,
               priority: hold.priority, countdown: nil, now: false, at: now)
    }

    /// The idle return asks for the home page (the panel calls this when `idleDue` and the page is not home).
    public mutating func requestHome(at now: Date) {
        guard !queue.contains(where: { $0.kind == .home }) else { return }
        append(kind: .home, rule: nil, name: nil, detail: "", pageID: "", hold: false, priority: -1, countdown: nil,
               now: false, at: now)
    }

    /// The computer's list of active rules (`state.rules`): a held rule missing from it has ended, even if its
    /// `back` was missed.
    public mutating func activeRules(_ rules: [String]?, at now: Date) {
        guard let hold, let rules, !rules.contains(hold.rule), now.timeIntervalSince(hold.at) > Self.ruleListGrace else { return }
        back(rule: hold.rule, at: now)
    }

    /// Rules were paused from this panel: their waiting requests are dropped.
    public mutating func dropRuleRequests() {
        queue.removeAll { $0.kind == .goto && $0.rule != nil }
        if let countdown, !queue.contains(where: { $0.id == countdown.requestID }) { self.countdown = nil }
    }

    private mutating func append(kind: Kind, rule: String?, name: String?, detail: String, pageID: String, hold: Bool,
                                 priority: Int, countdown: Double?, now: Bool, at: Date) {
        queue.append(Request(id: nextID, kind: kind, rule: rule, name: name, detail: detail, pageID: pageID,
                             hold: hold && rule != nil, priority: priority, countdown: countdown, now: now, at: at))
        nextID += 1
    }

    // MARK: - The panel

    /// A real touch on the panel.
    public mutating func touched(at now: Date) {
        lastUserTouch = now
    }

    /// The panel now shows `pageID` (by any means). Rotation counts from here; leaving a paused page ends the pause.
    public mutating func pageShown(_ pageID: String?, at now: Date) {
        if isPagePaused, pageID != pausedPageID {
            isPagePaused = false
            pausedPageID = nil
        }
        rotationAt = now
    }

    /// Pauses (or resumes) automatic switching on the page shown. Needs at least two pages. Returns the new state.
    @discardableResult
    public mutating func setPagePaused(_ paused: Bool, context: Context) -> Bool {
        let value = paused && context.pageIDs.count >= 2
        guard value != isPagePaused else { return isPagePaused }
        isPagePaused = value
        pausedPageID = value ? context.currentID : nil
        if value { queue.removeAll { $0.kind == .home } }
        return isPagePaused
    }

    /// A rule holds the page shown (within `holdMaxMin`): no idle return, no rotation.
    public func holdsPage(_ context: Context, at now: Date) -> Bool {
        guard let hold, context.currentID == hold.pageID else { return false }
        let max = context.settings.holdMax
        return max <= 0 || now.timeIntervalSince(hold.at) < max
    }

    /// Whether the idle return may go: due by idle time, the page not paused and not held.
    public func idleReturnAllowed(_ context: Context, at now: Date) -> Bool {
        context.idleDue && !isPagePaused && !holdsPage(context, at: now)
    }

    /// Looks at the queue: what to show, and whether to move now.
    public mutating func pump(_ context: Context, at now: Date) -> Step {
        guard let request = nextRequest(context, at: now) else {
            countdown = nil
            return Step()
        }
        let more = queue.count - 1
        if let reason = waitReason(request, context, at: now) {
            countdown = nil
            return Step(notice: .waiting(request, reason: reason, more: more))
        }
        let seconds = context.night ? 0 : request.countdown ?? context.settings.countdown
        var step = Step()
        if countdown?.requestID != request.id {
            if seconds <= 0 { return perform(request.id, context, at: now) }
            countdown = (request.id, now.addingTimeInterval(seconds), seconds)
            step.buzz = true
        }
        if let countdown, now >= countdown.until {
            var done = perform(request.id, context, at: now)
            done.buzz = step.buzz
            return done
        }
        if let countdown {
            step.notice = .countdown(request, until: countdown.until, total: countdown.total, more: more)
        }
        return step
    }

    /// Goes now (the Go button, or the countdown ran out). Returns where to move.
    public mutating func perform(_ requestID: Int, _ context: Context, at now: Date) -> Step {
        guard let request = queue.first(where: { $0.id == requestID }) else { return Step() }
        queue.removeAll { $0.id == requestID }
        countdown = nil
        var step = Step()
        switch request.kind {
        case .goto:
            // A rule taking over another rule's page inherits where that one came from.
            let from = hold.flatMap { context.currentID == $0.pageID ? $0.fromID : nil } ?? context.currentID ?? request.pageID
            queue.removeAll { $0.kind == .back } // whatever was going back is replaced by this
            if request.hold, let rule = request.rule {
                hold = Hold(rule: rule, name: request.name, pageID: request.pageID, fromID: from, at: now,
                            priority: request.priority)
            } else if let hold, request.pageID != hold.pageID {
                self.hold = nil
            }
            if request.pageID != context.currentID { step.move = Move(pageID: request.pageID, kind: .goto) }
        case .back:
            let held = hold
            hold = nil
            if let held, context.currentID == held.pageID, held.fromID != held.pageID,
               context.pageIDs.contains(held.fromID) {
                step.move = Move(pageID: held.fromID, kind: .back)
            }
        case .home:
            hold = nil
            step.closeOverlays = true
            if let home = context.homeID, home != context.currentID { step.move = Move(pageID: home, kind: .home) }
        }
        if request.kind != .home { lastAutoSwitch = now }
        return step
    }

    /// Drops a request (Stay, or the chip's dismiss). Staying after a rule ended ends its hold.
    public mutating func dismiss(_ requestID: Int) {
        guard let request = queue.first(where: { $0.id == requestID }) else { return }
        queue.removeAll { $0.id == requestID }
        if request.kind == .back, hold?.rule == request.rule { hold = nil }
        countdown = nil
    }

    private mutating func nextRequest(_ context: Context, at now: Date) -> Request? {
        let here = hold.flatMap { context.currentID == $0.pageID ? $0 : nil }
        // The rule ended after the user moved on: its hold is over.
        if let hold, here == nil, queue.contains(where: { $0.kind == .back && $0.rule == hold.rule }) { self.hold = nil }
        let homeAllowed = idleReturnAllowed(context, at: now)
        queue.removeAll { request in
            switch request.kind {
            case .back: return here?.rule != request.rule
            case .home: return !homeAllowed
            case .goto: return !context.pageIDs.contains(request.pageID)
            }
        }
        // Already there: a rule just takes the page over.
        for request in queue where request.kind == .goto && request.pageID == context.currentID {
            if request.hold, let rule = request.rule, here == nil || request.priority >= here!.priority {
                hold = Hold(rule: rule, name: request.name, pageID: request.pageID,
                            fromID: here?.fromID ?? context.currentID ?? request.pageID, at: now, priority: request.priority)
            }
            queue.removeAll { $0.id == request.id }
        }
        let ending = here.map { held in queue.contains { $0.kind == .back && $0.rule == held.rule } } ?? false
        func blocked(_ request: Request) -> Bool {
            guard request.kind == .goto, let here, !ending else { return false }
            return request.priority < here.priority
        }
        func order(_ kind: Kind) -> Int { kind == .goto ? 0 : kind == .back ? 1 : 2 }
        return queue.filter { !blocked($0) }.min { a, b in
            if order(a.kind) != order(b.kind) { return order(a.kind) < order(b.kind) }
            if a.now != b.now { return a.now }
            if a.priority != b.priority { return a.priority > b.priority }
            return a.at < b.at
        }
    }

    private func waitReason(_ request: Request, _ context: Context, at now: Date) -> WaitReason? {
        if context.promptShown { return .prompt }
        if request.kind == .home { return nil }
        if isPagePaused { return .paused }
        if context.overlayOpen { return .busy }
        // A macro's page: step was asked for on purpose, often by a tap on this panel.
        if request.now { return nil }
        if now.timeIntervalSince(lastUserTouch) < context.settings.touchGrace { return .busy }
        let dwell = context.settings.minDwell - now.timeIntervalSince(lastAutoSwitch)
        if dwell > 0 { return .dwell(seconds: Int(dwell.rounded(.up))) }
        return nil
    }

    // MARK: - Rotation

    /// The pages rotation steps through, or nil when fewer than two.
    public func rotationPages(_ context: Context) -> [String]? {
        let wanted = context.settings.rotationPages ?? []
        let list = wanted.isEmpty ? context.pageIDs : wanted.filter(context.pageIDs.contains)
        return list.count >= 2 ? list : nil
    }

    /// Rotation is set to step on its own (single steps may still be skipped). While the computer's rules are paused
    /// it does not step, so it does not keep the idle return from taking the panel home either.
    public func rotationArmed(_ context: Context, at now: Date) -> Bool {
        context.settings.rotationEnabled && !context.rulesPaused(at: now) && rotationPages(context) != nil
    }

    /// The page rotation steps to now, if it is due; the step counts from here. A step that cannot happen now is
    /// skipped, never queued.
    public mutating func rotate(_ context: Context, at now: Date) -> String? {
        let s = context.settings
        guard s.rotationEnabled else { return nil }
        guard now.timeIntervalSince(rotationAt) >= max(s.rotationSeconds, max(0, s.minDwell)) else { return nil }
        guard !context.rulesPaused(at: now), !isPagePaused, !holdsPage(context, at: now), queue.isEmpty,
              !context.promptShown, !context.overlayOpen, !context.night,
              now.timeIntervalSince(lastUserTouch) >= s.touchGrace,
              let list = rotationPages(context) else { return nil }
        let index = context.currentID.flatMap(list.firstIndex(of:)) ?? -1
        let next = list[(index + 1) % list.count]
        guard next != context.currentID else { return nil }
        rotationAt = now
        return next
    }
}
