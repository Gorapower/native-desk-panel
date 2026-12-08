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

/// The frame of every deck widget: its title, its content from the host's deck state, and a status line. Watches
/// the host's deck feed while on screen and the app is in front; stops when it scrolls away or the app leaves.
struct DeckCard<Content: View>: View {
    let context: WidgetContext
    let model: DeckWidgetModel
    var symbol: String = "slider.horizontal.3"
    /// The widget draws level meters (asks the agent for levels while shown).
    var meters = false
    @ViewBuilder let content: (DeckSnapshot) -> Content

    @Environment(\.scenePhase) private var scenePhase
    @State private var token: UUID?
    @State private var onScreen = false

    private var title: String { DeckOptions(context.options).title ?? context.catalogEntry?.name ?? context.widget.type }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DeckTitle(title: title, symbol: symbol)
            Group {
                if let snapshot = model.feed.snapshot {
                    content(snapshot)
                } else if let error = model.feed.lastError {
                    DeckMessage(text: error.message, symbol: "wifi.exclamationmark")
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .opacity(model.feed.lastError != nil && model.feed.snapshot != nil ? 0.55 : 1)
            if let status = model.status {
                Text(status)
                    .font(.caption2)
                    .foregroundStyle(model.statusIsError ? Color.red : Color.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("deck-status")
                    .transition(.opacity)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.easeOut(duration: 0.2), value: model.status)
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

struct DeckTitle: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

/// Why a widget shows nothing (unavailable, nothing configured…).
struct DeckMessage: View {
    let text: String
    var symbol: String = "info.circle"

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.body).foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(4)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// A rounded deck button.
struct DeckButtonStyle: ButtonStyle {
    var tint: Color = .accentColor
    var selected = false
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(prominent || selected ? Color.white : Color.primary)
            .background(background(configuration.isPressed), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                if selected && !prominent {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tint, lineWidth: 2)
                }
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }

    private func background(_ pressed: Bool) -> Color {
        if prominent || selected { return tint.opacity(pressed ? 0.75 : 1) }
        return Color(.tertiarySystemFill).opacity(pressed ? 1 : 0.7)
    }
}

/// A slider that shows the finger's value while dragging and sends once the finger lifts (like the agent's own
/// faders); otherwise it follows the computer.
struct DeckSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let label: String
    var disabled = false
    var vertical = false
    let commit: (Double) async -> Void

    @State private var editing: Double?
    @State private var sending: Double?

    private var shown: Double { editing ?? sending ?? value }

    var body: some View {
        let slider = Slider(value: Binding(get: { shown }, set: { editing = $0 }), in: range, step: step) { began in
            guard !began, let final = editing else { return }
            editing = nil
            sending = final
            Task {
                await commit(final)
                sending = nil
            }
        }
        // one write at a time: a second drag waits for the first answer, so the newest value lands last
        .disabled(disabled || sending != nil)
        .accessibilityLabel(label)
        .accessibilityValue(String(Int(shown.rounded())))

        if vertical {
            GeometryReader { proxy in
                slider
                    .frame(width: proxy.size.height)
                    .rotationEffect(.degrees(-90))
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
        } else {
            slider
        }
    }

    /// The value the slider shows now (for a number beside it).
    static func display(_ value: Double) -> String { String(Int(value.rounded())) }
}

/// A level meter on a dB scale (−60 to 0 dBFS), green to yellow to red.
struct DeckMeter: View {
    let peak: Double
    var vertical = false
    @State private var hold = DeckRules.PeakHold()

    var body: some View {
        let level = DeckRules.meterLevel(peak)
        GeometryReader { proxy in
            ZStack(alignment: vertical ? .bottom : .leading) {
                RoundedRectangle(cornerRadius: 2).fill(Color(.tertiarySystemFill))
                gradient
                    .mask(alignment: vertical ? .bottom : .leading) {
                        Rectangle().frame(width: vertical ? nil : proxy.size.width * level,
                                          height: vertical ? proxy.size.height * level : nil)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                if vertical, hold.shown > 0 {
                    Rectangle().fill(Color.primary.opacity(0.8)).frame(height: 2)
                        .offset(y: -min(proxy.size.height - 2, proxy.size.height * hold.shown))
                }
            }
        }
        .frame(width: vertical ? 8 : nil, height: vertical ? nil : 5)
        .animation(.linear(duration: 0.1), value: level)
        .onChange(of: level) { _, new in hold.update(level: new, now: ProcessInfo.processInfo.systemUptime) }
        .accessibilityHidden(true)
    }

    private var gradient: LinearGradient {
        // -60…-12 dB green, up to -3 dB yellow, above red: 48/60, 57/60 of the scale.
        LinearGradient(stops: [.init(color: .green, location: 0), .init(color: .green, location: 0.8),
                               .init(color: .yellow, location: 0.8), .init(color: .yellow, location: 0.95),
                               .init(color: .red, location: 0.95), .init(color: .red, location: 1)],
                       startPoint: vertical ? .bottom : .leading, endPoint: vertical ? .top : .trailing)
    }
}

/// Picks a layout for a list of buttons from the widget's cells: a grid when there is room for columns.
struct DeckButtonGrid<Item: Identifiable, Cell: View>: View {
    let items: [Item]
    var minWidth: CGFloat = 96
    var height: CGFloat = 52
    @ViewBuilder let cell: (Item) -> Cell

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: minWidth), spacing: 6)], spacing: 6) {
                ForEach(items) { item in
                    cell(item).frame(height: height)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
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
