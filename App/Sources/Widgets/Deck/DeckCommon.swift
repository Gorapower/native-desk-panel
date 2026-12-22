import DeskPanelKit
import SwiftUI
import UIKit

/// One deck widget's link to its host: the host's shared deck feed (state, levels) and this widget's status line.
/// Everything it sends goes to `feed.client`, which is bound to the widget's own host.
@MainActor
@Observable
final class DeckWidgetModel {
    let feed: DeckFeed
    var client: DeckClient { feed.client }
    private(set) var status: String?
    private(set) var statusIsError = false
    /// Keys of the controls whose command is on its way (their buttons stay disabled until it answers).
    private(set) var busy: Set<String> = []
    @ObservationIgnored private var statusTask: Task<Void, Never>?

    init(connection: HostConnection) {
        feed = DeckFeed.for(connection)
    }

    /// Sends a command once. Shows `done` (or nothing) on success, the agent's reason or "no answer" otherwise.
    @discardableResult
    func perform(_ command: DeckCommand, key: String = "", done: String? = nil) async -> DeckResult? {
        guard !busy.contains(key) || key.isEmpty else { return nil }
        if !key.isEmpty { busy.insert(key) }
        defer { if !key.isEmpty { busy.remove(key) } }
        DeckHaptics.tap()
        do {
            let result = try await client.send(command)
            if let done { show(done) }
            return result
        } catch let error as DeckError {
            show(error.message, error: true)
            DeckHaptics.failure()
            if case let .refused(_, result) = error { return result }
            return nil
        } catch {
            show(L("The computer did not answer."), error: true)
            return nil
        }
    }

    func isBusy(_ key: String) -> Bool { busy.contains(key) }

    var controlStatus: ControlStatus? { status.map { ControlStatus(text: $0, isError: statusIsError, id: "deck-status") } }

    func show(_ text: String, error: Bool = false, for seconds: Double = 4) {
        status = text
        statusIsError = error
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.status = nil
        }
    }
}

enum DeckHaptics {
    @MainActor static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    @MainActor static func heavy() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
    @MainActor static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    @MainActor static func failure() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

/// The frame of every deck widget: its title, its content from the host's deck state, and the answer to the last
/// command. Watches the host's deck feed while on screen and the app is in front; stops when it scrolls away or the app
/// leaves.
struct DeckCard<Accessory: View, Content: View>: View {
    let context: WidgetContext
    let model: DeckWidgetModel
    var symbol: String = "slider.horizontal.3"
    var tint: Color = .secondary
    /// See `ControlCard.namesItself`; a title set on the computer is always shown.
    var namesItself = false
    /// The widget draws level meters (asks the agent for levels while shown).
    var meters = false
    var note = ""
    @ViewBuilder var accessory: (DeckSnapshot) -> Accessory
    @ViewBuilder let content: (DeckSnapshot) -> Content

    @Environment(\.scenePhase) private var scenePhase
    @State private var token: UUID?
    @State private var onScreen = false

    private var chosenTitle: String? { DeckOptions(context.options).title }

    var body: some View {
        let snapshot = model.feed.snapshot
        ControlCard(title: chosenTitle ?? context.catalogEntry?.name ?? context.widget.type, symbol: symbol, tint: tint, note: snapshot == nil ? "" : note,
                    namesItself: namesItself && chosenTitle == nil,
                    staleReason: snapshot == nil ? nil : model.feed.lastError?.message,
                    status: model.controlStatus) {
            if let snapshot { accessory(snapshot) }
        } content: {
            if let snapshot {
                content(snapshot)
            } else if let error = model.feed.lastError {
                WidgetMessage(text: error.message, symbol: "wifi.exclamationmark")
            } else {
                WidgetMessage(text: L("Loading…"), isLoading: true)
            }
        }
        .onScreenChange { onScreen in
            self.onScreen = onScreen
            onScreen ? start() : stop()
        }
        .onDisappear(perform: stop)
        .onChange(of: scenePhase) { _, phase in phase == .active ? start() : stop() }
    }

    private func start() {
        guard token == nil, scenePhase == .active, onScreen else { return }
        token = model.feed.watch(levels: meters)
    }

    private func stop() {
        if let token { model.feed.unwatch(token) }
        token = nil
    }
}

extension DeckCard where Accessory == EmptyView {
    init(context: WidgetContext, model: DeckWidgetModel, symbol: String, tint: Color = .secondary, namesItself: Bool = false,
         meters: Bool = false, note: String = "", @ViewBuilder content: @escaping (DeckSnapshot) -> Content) {
        self.init(context: context, model: model, symbol: symbol, tint: tint, namesItself: namesItself, meters: meters, note: note,
                  accessory: { _ in EmptyView() }, content: content)
    }
}

/// A sound level on a dB scale (−60 to 0 dBFS): green, then yellow from −12 and red from −3 dB.
struct DeckMeter: View {
    let peak: Double
    var vertical = false
    @State private var hold = DeckRules.PeakHold()

    var body: some View {
        let level = DeckRules.meterLevel(peak)
        GeometryReader { proxy in
            ZStack(alignment: vertical ? .bottom : .leading) {
                Color(.tertiarySystemFill)
                scale
                    .mask(alignment: vertical ? .bottom : .leading) {
                        Rectangle().frame(width: vertical ? nil : proxy.size.width * level,
                                          height: vertical ? proxy.size.height * level : nil)
                    }
                if vertical, hold.shown > 0 {
                    Rectangle().fill(.primary).frame(height: 2)
                        .offset(y: -min(proxy.size.height - 2, proxy.size.height * hold.shown))
                }
            }
            .clipShape(Capsule())
        }
        .frame(width: vertical ? 10 : nil, height: vertical ? nil : 4)
        .animation(.linear(duration: 0.1), value: level)
        .onChange(of: level) { _, new in hold.update(level: new, now: ProcessInfo.processInfo.systemUptime) }
        .accessibilityHidden(true)
    }

    private var scale: LinearGradient {
        // -60…-12 dB green, up to -3 dB yellow, above red: 48/60, 57/60 of the scale.
        LinearGradient(stops: [.init(color: .green, location: 0), .init(color: .green, location: 0.8),
                               .init(color: .yellow, location: 0.8), .init(color: .yellow, location: 0.95),
                               .init(color: .red, location: 0.95), .init(color: .red, location: 1)],
                       startPoint: vertical ? .bottom : .leading, endPoint: vertical ? .top : .trailing)
    }
}

/// Phone-local deck settings of one host, in its `HostLocalStore`.
enum DeckLocal {
    /// The computer's OS from its state ("windows", "linux", "macos").
    @MainActor static func os(_ context: WidgetContext) -> String? { context.connection.state?.os }

    /// The media player picked in Media sources (shared by that host's media widgets, as on the panel).
    static let playerKey = "deck/control-player"
}

/// Reports whether a view is on screen. The pager keeps a neighbouring page's view alive off screen after a swipe
/// (so `onDisappear` does not fire), so this checks the view's place in its window four times a second.
private struct OnScreenProbe: UIViewRepresentable {
    let changed: (Bool) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.changed = changed
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) { view.changed = changed }

    static func dismantleUIView(_ view: ProbeView, coordinator: ()) { view.stop() }

    final class ProbeView: UIView {
        var changed: ((Bool) -> Void)?
        private var timer: Timer?
        private var last: Bool?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            timer?.invalidate()
            timer = nil
            guard window != nil else { report(false); return }
            timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.check() }
            }
            check()
        }

        func stop() {
            timer?.invalidate()
            timer = nil
        }

        private func check() {
            guard let window, !isHiddenOrTransparent else { report(false); return }
            let frame = convert(bounds, to: window)
            report(frame.width > 0 && frame.height > 0 && frame.intersects(window.bounds.insetBy(dx: 2, dy: 2)))
        }

        private var isHiddenOrTransparent: Bool {
            var view: UIView? = self
            while let current = view {
                if current.isHidden || current.alpha < 0.01 { return true }
                view = current.superview
            }
            return false
        }

        private func report(_ onScreen: Bool) {
            guard onScreen != last else { return }
            last = onScreen
            changed?(onScreen)
        }
    }
}

extension View {
    /// Calls `changed` when the view comes on screen or leaves it (scrolled away, page swiped, window gone).
    func onScreenChange(_ changed: @escaping (Bool) -> Void) -> some View {
        background(OnScreenProbe(changed: changed))
    }
}
