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
    @Environment(\.verticalSizeClass) private var verticalSizeClass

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
                                 })
                    .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in noteTouch() })
                    // The sheet covers the panel: its events show here (toast, Stay on a countdown).
                    .overlay { EventOverlays(controller: events, layout: layout) }
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(connection.credentials.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(verticalSizeClass == .compact && scene.layout != nil ? .hidden : .visible, for: .navigationBar)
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
                HostDetailView(connection: connection) {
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
        }
        .onAppear(perform: applyLayout)
        .onChange(of: connection.session.layout) { applyLayout() }
        .onChange(of: scene.pageID) { events.pageShown(scene.pageID) }
        .task(id: connection.id) {
            startEvents()
            defer { events.stop() }
            var last = Date.distantPast
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                let now = Date()
                events.tick(at: now)
                if now.timeIntervalSince(last) >= 1 {
                    last = now
                    tick(now)
                }
            }
        }
        .accessibilityIdentifier("panel-view")
    }

    // MARK: - Panel

    @ViewBuilder
    private func panel(_ layout: PanelLayout, size: CGSize) -> some View {
        let display = layout.display
        let showsBar = display.pageBar != .hidden
        let expanded = display.pageBar == .bar || (display.pageBar == .auto && (barOpenUntil ?? .distantPast) > Date())
        // The bar goes on its own side; the dots follow the controls' side.
        let edge = expanded ? display.pageBarSide : (display.controlsSide ?? .bottom)
        ZStack(alignment: edge.alignment) {
            PagePager(pageIDs: layout.pages.map(\.id), index: scene.pageIndex,
                      onSwipe: { index in
                          scene.show(page: index)
                          flashTitle(index)
                      },
                      onTouch: noteTouch) { index in
                PageView(connection: connection, page: layout.pages[index], tabletRows: display.tabletRows,
                         reserved: showsBar ? edge.reserved(expanded: display.pageBar == .bar) : EdgeInsets(),
                         onLongPress: showOverview)
                    .environment(\.panelNavigation, PanelNavigation(current: scene.pageIndex, go: { go(to: $0) }))
            }
            if showsBar {
                PageBar(pages: layout.pages, current: scene.pageIndex, expanded: expanded, edge: edge,
                        select: { index in
                            if display.pageBar == .auto && !expanded { openBar(); return }
                            if display.pageBar == .auto { openBar() }
                            go(to: index)
                        },
                        openOverview: showOverview,
                        touched: {
                            noteTouch()
                            // An open `auto` bar stays open while it is being used.
                            if display.pageBar == .auto && expanded { openBar() }
                        })
                .padding(edge == .bottom ? .bottom : (edge == .left ? .leading : .trailing), 2)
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

    /// Lets this host's events move this panel.
    private func startEvents() {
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
                PhaseBadge(phase: phase)
                    .background(.regularMaterial, in: Capsule())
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
            VStack(spacing: 16) {
                StatusBanner(connection: connection, phase: phase, now: context.date)
                if connection.session.unavailable.contains(.config) {
                    ContentUnavailableView("No Pages", systemImage: "rectangle.on.rectangle.slash",
                                           description: Text("\(connection.credentials.name) does not share its pages with this device."))
                } else if phase == .connecting || phase == .online || phase == .stale {
                    ProgressView(phase == .connecting ? "Connecting…" : "Loading pages…")
                        .frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .accessibilityIdentifier("panel-waiting")
    }
}
