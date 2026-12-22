import DeskPanelKit
import SwiftUI

/// The pages one host's `/api/config` describes for this device, with paging, the page bar, the overview and the
/// idle return. It is given the host it shows; its `PanelScene` (which page, last touch) is navigation state of
/// this view alone.
struct HostPanelView: View {
    let connection: HostConnection
    let forget: () -> Void
    let showComputers: () -> Void

    @State private var scene: PanelScene
    @State private var overviewShown = false
    @State private var statusShown = false
    /// `auto` page bar: open until this time.
    @State private var barOpenUntil: Date?
    @State private var flash: Flash?
    /// This host's events on this panel: page switches, toasts, rotation, the page pause.
    @State private var events: PanelEventsController
    /// This host's display behavior on this panel: keep-awake, night screen, dim, pixel shift, theme.
    @State private var display: PanelDisplayController
    @State private var backdrop: PanelBackdropModel
    /// The panel's clock while it is on screen. Started and stopped with the view's appearance rather than with
    /// `.task`: a `.task` started as the pairing sheet closes can be cancelled at once and is then never restarted,
    /// which stopped the idle return, the event queue and the display behavior on a freshly paired computer.
    @State private var ticker: Task<Void, Never>?
    /// This host's permission prompts and session finish toasts on this panel (S8).
    @State private var ai: AIPanelController
    /// This host's Quick timers, Pomodoros and water reminders on this panel, on any page (S4).
    @State private var timeAlerts: TimeAlertsController
    /// This host's battery reminder and the panel size its battery report carries (S16).
    @State private var phone: PhonePanelController
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    /// The window's computer switch, handed to each page for the Computers widget (`pcswitch`).
    @Environment(\.computerSwitch) private var computerSwitch

    private struct Flash: Equatable {
        let index: Int
        let id = UUID()
    }

    init(connection: HostConnection, forget: @escaping () -> Void, showComputers: @escaping () -> Void) {
        self.connection = connection
        self.forget = forget
        self.showComputers = showComputers
        _scene = State(initialValue: PanelScene(hostID: connection.id))
        _events = State(initialValue: PanelEventsController(connection: connection))
        _display = State(initialValue: PanelDisplayController(connection: connection))
        _backdrop = State(initialValue: PanelBackdropModel(connection: connection))
        _ai = State(initialValue: AIPanelController(connection: connection))
        _timeAlerts = State(initialValue: TimeAlertsController(connection: connection))
        _phone = State(initialValue: PhonePanelController(connection: connection))
    }

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let layout = scene.layout {
                    panel(layout, size: proxy.size)
                } else {
                    PanelWaitingView(connection: connection)
                }
            }
            // Above the waiting view too: a notification that comes while the pages load still shows.
            .overlay { EventOverlays(controller: events, layout: scene.layout) }
            .overlay {
                if display.dimmed && !display.nightOn { DimLayer(display: display) }
            }
            .overlay {
                if display.nightOn {
                    NightScreenView(display: display, hour12: hour12)
                        .transition(.opacity)
                }
            }
            .overlay { ApprovalOverlay(controller: ai) }
            .overlay { TimeAlertOverlay(controller: timeAlerts) }
            .overlay(alignment: .bottom) { BatteryReminderCard(controller: phone) }
            .onChange(of: proxy.size, initial: true) { _, size in phone.setViewport(size) }
            .sheet(isPresented: closedByUser($overviewShown)) {
                if let layout = scene.layout {
                    OverviewView(connection: connection, layout: layout, current: scene.pageIndex, screen: proxy.size,
                                 select: { index in
                                     closeOverviewByUser()
                                     go(to: index)
                                 },
                                 showConnection: {
                                     closeOverviewByUser()
                                     statusShown = true
                                 },
                                 showComputers: {
                                     closeOverviewByUser()
                                     showComputers()
                                 },
                                 pagePaused: events.isPagePaused,
                                 togglePagePause: {
                                     closeOverviewByUser()
                                     events.togglePagePause()
                                 },
                                 aodOn: display.aodOn,
                                 toggleAOD: {
                                     overviewShown = false
                                     display.setAOD(!display.aodOn)
                                 })
                    .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in noteTouch() })
                    // The sheet covers the panel: its events show here (toast, Stay on a countdown).
                    .overlay { EventOverlays(controller: events, layout: layout) }
                    .overlay { ApprovalOverlay(controller: ai) }
                    .overlay { TimeAlertOverlay(controller: timeAlerts) }
                }
            }
        }
        .background {
            if scene.layout != nil {
                PanelBackdropView(model: backdrop, look: display.look, settings: display.settings, pageID: scene.pageID)
            } else {
                Color(.systemGroupedBackground).ignoresSafeArea()
            }
        }
        .overlay {
            if display.look.theme.scanlines, !display.look.eInk, scene.layout != nil, !display.nightOn {
                Scanlines().ignoresSafeArea()
            }
        }
        .environment(\.panelLook, display.look)
        .preferredColorScheme(scene.layout != nil ? display.look.colorScheme : nil)
        .tint(scene.layout != nil ? display.look.accentColor : nil)
        .transaction { if display.look.eInk { $0.animation = nil } }
        .animation(display.look.eInk ? nil : .easeInOut(duration: 0.6), value: display.nightOn)
        .persistentSystemOverlays(scene.layout != nil ? .hidden : .automatic)
        .navigationTitle(connection.credentials.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar((verticalSizeClass == .compact || display.nightOn || display.dimmed) && scene.layout != nil ? .hidden : .visible,
                 for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showOverview()
                } label: {
                    Label("Overview", systemImage: "square.grid.2x2")
                }
                .disabled(scene.layout == nil)
                .accessibilityIdentifier("toolbar-overview")
                Button {
                    noteTouch()
                    statusShown = true
                } label: {
                    Label("Connection", systemImage: "info.circle")
                }
                .accessibilityIdentifier("toolbar-connection")
            }
        }
        .sheet(isPresented: closedByUser($statusShown)) {
            NavigationStack {
                HostDetailView(connection: connection, display: display) {
                    statusShown = false
                    forget()
                }
                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in noteTouch() })
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") {
                            scene.touch()
                            statusShown = false
                        }
                    }
                }
            }
            .overlay { EventOverlays(controller: events, layout: scene.layout) }
            .overlay { ApprovalOverlay(controller: ai) }
            .overlay { TimeAlertOverlay(controller: timeAlerts) }
        }
        .onAppear {
            applyLayout()
            startTicking()
            if scenePhase == .active { display.activate() }
        }
        .onChange(of: connection.session.layout) { applyLayout() }
        .onChange(of: scene.pageID) {
            events.pageShown(scene.pageID)
            display.pageShown()
        }
        .onChange(of: connection.session.config?.version) { display.apply(connection.session.config) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { display.activate() } else { display.deactivate() }
        }
        .onDisappear {
            stopTicking()
            display.deactivate()
            phone.leave()
        }
        .accessibilityIdentifier("panel-view")
    }

    // MARK: - Panel

    @ViewBuilder
    private func panel(_ layout: PanelLayout, size: CGSize) -> some View {
        let options = layout.display
        let showsBar = options.pageBar != .hidden
        let expanded = options.pageBar == .bar || (options.pageBar == .auto && (barOpenUntil ?? .distantPast) > Date())
        // The bar goes on its own side; the dots follow the controls' side.
        let edge = expanded ? options.pageBarSide : (options.controlsSide ?? .bottom)
        ZStack(alignment: edge.alignment) {
            PagePager(pageIDs: layout.pages.map(\.id), index: scene.pageIndex, animates: !display.look.eInk,
                      onSwipe: { index in
                          scene.show(page: index)
                          flashTitle(index)
                      },
                      onTouch: noteTouch) { index in
                PageView(connection: connection, page: layout.pages[index], tabletRows: options.tabletRows,
                         reserved: showsBar ? edge.reserved(expanded: options.pageBar == .bar) : EdgeInsets(),
                         onLongPress: showOverview)
                    .environment(\.panelNavigation, PanelNavigation(current: scene.pageIndex, go: { go(to: $0) }))
                    // Each page is its own hosting controller: hand the theme over explicitly.
                    .environment(\.panelLook, display.look)
                    .environment(\.panelCovered, display.nightOn)
                    .environment(\.computerSwitch, computerSwitch)
            }
            if showsBar {
                PageBar(pages: layout.pages, current: scene.pageIndex, expanded: expanded, edge: edge,
                        select: { index in
                            if options.pageBar == .auto && !expanded { openBar(); return }
                            if options.pageBar == .auto { openBar() }
                            go(to: index)
                        },
                        openOverview: showOverview,
                        touched: {
                            noteTouch()
                            // An open `auto` bar stays open while it is being used.
                            if options.pageBar == .auto && expanded { openBar() }
                        })
                .padding(edge == .bottom ? .bottom : (edge == .left ? .leading : .trailing), 2)
                .padding(edge == .bottom ? .horizontal : .vertical, 8)
            }
        }
        .overlay(alignment: .top) {
            if let flash, layout.pages.indices.contains(flash.index) {
                PageTitleFlash(index: flash.index, page: layout.pages[flash.index])
                    .padding(.top, 6)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) {
            ConnectionPill(connection: connection).padding(8)
        }
        .offset(display.panelOffset)
        .animation(.easeInOut(duration: 0.2), value: flash)
    }

    private func applyLayout() {
        guard let layout = connection.session.layout else { return }
        scene.apply(layout)
    }

    private func go(to index: Int) {
        events.touched()
        guard index != scene.pageIndex else { return }
        scene.show(page: index)
        flashTitle(index)
    }

    private func startTicking() {
        guard ticker == nil else { return }
        startEvents()
        ticker = Task { @MainActor in
            var last = Date.distantPast
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { break }
                let now = Date()
                // a new permission prompt wakes the night screen for a minute and keeps the panel from dimming (S8)
                if ai.tick(at: now, quiet: display.nightOn) { display.alert(at: now) }
                display.promptShown = ai.promptShown
                events.tick(at: now)
                if now.timeIntervalSince(last) >= 1 {
                    last = now
                    tick(now)
                    // a timer or Pomodoro that ended lifts the night screen for a minute (S4)
                    // only while the app is in front: an alarm taken during the move to the background would go unseen
                    if UIApplication.shared.applicationState == .active, timeAlerts.tick(at: now, quiet: display.nightOn) { display.alert(at: now) }
                    display.tick(at: now)
                    phone.tick(at: now, canPresent: !display.nightOn && !display.dimmed && !ai.promptShown)
                    backdrop.tick(pageID: scene.pageID, look: display.look, settings: display.settings,
                                  nightOn: display.nightOn, at: now)
                }
            }
        }
    }

    private func stopTicking() {
        ticker?.cancel()
        ticker = nil
        events.stop()
    }

    /// `display.hour12` of this host: true, false, or nil ("auto": the phone's own setting).
    private var hour12: Bool? {
        connection.session.config?.config["display"]?["hour12"]?.boolValue
    }

    /// Lets this host's events move this panel.
    private func startEvents() {
        events.display = display
        events.attach(scene: { scene }, overlayOpen: { overviewShown || statusShown })
        events.resetIdle = { scene.touch() }
        events.closeOverlays = {
            overviewShown = false
            statusShown = false
        }
        events.perform = { move in
            let now = Date()
            switch move {
            case let .automatic(index):
                // Not a touch, but the idle time counts from the switch.
                scene.show(page: index, byUser: false, at: now)
                scene.touch(at: now)
                flashTitle(index)
            case .home:
                if scene.returnHome(at: now) { flashTitle(scene.pageIndex) }
            case let .step(index):
                scene.show(page: index, byUser: true, at: now)
                flashTitle(index)
            }
        }
        events.start()
    }

    private func flashTitle(_ index: Int) {
        let next = Flash(index: index)
        flash = next
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if flash == next { flash = nil }
        }
    }

    /// A sheet's binding that counts its closing by the user (Done, swipe down) as a touch, at the moment it
    /// closes, so the idle return cannot fire in between. The idle return closes sheets directly, not through it.
    private func closedByUser(_ shown: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { shown.wrappedValue }, set: { value in
            if !value { scene.touch() }
            shown.wrappedValue = value
        })
    }

    private func closeOverviewByUser() {
        scene.touch()
        overviewShown = false
    }

    private func showOverview() {
        noteTouch()
        overviewShown = true
    }

    private func openBar() {
        barOpenUntil = Date().addingTimeInterval(5)
        noteTouch()
    }

    /// Records a touch for the idle return, at most once a second (for streams of touch events; a closing sheet
    /// calls `scene.touch()` directly so its moment is exact).
    private func noteTouch() {
        let now = Date()
        events.touched(at: now)
        display.touched(at: now)
        if now.timeIntervalSince(scene.lastTouch) >= 1 { scene.touch(at: now) }
    }

    /// The idle return, the page pause and rotation run in `events.tick`.
    private func tick(_ now: Date) {
        if let until = barOpenUntil, until <= now { barOpenUntil = nil }
    }
}

private extension PanelEdge {
    var alignment: Alignment {
        switch self {
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }

    /// Room kept for the dots or a docked bar.
    func reserved(expanded: Bool) -> EdgeInsets {
        switch self {
        case .bottom: return EdgeInsets(top: 0, leading: 0, bottom: expanded ? 34 : 22, trailing: 0)
        case .left: return EdgeInsets(top: 0, leading: expanded ? PageBar.verticalTabWidth + 14 : 24, bottom: 0, trailing: 0)
        case .right: return EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: expanded ? PageBar.verticalTabWidth + 14 : 24)
        }
    }
}

/// A small badge while the host is not online; the pages keep showing the last data.
private struct ConnectionPill: View {
    let connection: HostConnection

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let phase = connection.phase(at: context.date)
            if phase != .online {
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 6) {
                        StatusDot(phase: phase)
                        Text(phase.title)
                    }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .floatingSurface()
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("phase-badge")
                    WakeButton(connection: connection, compact: true)
                }
            }
        }
    }
}

/// Before the host's layout has arrived.
private struct PanelWaitingView: View {
    let connection: HostConnection

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let phase = connection.phase(at: context.date)
            Group {
                if let problem = StatusBanner(connection: connection, phase: phase, now: context.date).content {
                    ContentUnavailableView {
                        Label(problem.title, systemImage: problem.icon)
                    } description: {
                        Text(problem.message)
                    } actions: {
                        if phase != .unauthorized {
                            Button("Retry Now") { connection.refreshNow() }.buttonStyle(.bordered)
                        }
                        WakeButton(connection: connection)
                    }
                    .accessibilityIdentifier("status-banner")
                } else if connection.session.unavailable.contains(.config) {
                    ContentUnavailableView("No Pages", systemImage: "rectangle.on.rectangle.slash",
                                           description: Text(L("\(connection.credentials.name) does not share its pages with this device.")))
                } else {
                    ProgressView(phase == .connecting ? L("Connecting…") : L("Loading pages…"))
                        .controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityIdentifier("panel-waiting")
    }
}
