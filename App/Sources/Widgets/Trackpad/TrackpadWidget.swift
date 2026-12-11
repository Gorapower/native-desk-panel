import DeskPanelKit
import QuartzCore
import SwiftUI
import UIKit

/// The Trackpad widget (`trackpad`): a multi-touch pad that moves the pointer of the computer whose page it is on.
/// Its line to that computer (`TrackpadLink`, a WebSocket on the host's pinned TLS with a POST fallback) is open only
/// while the pad is on screen, not under the night screen, with the app in front; leaving closes it, after releasing a
/// held button.
struct TrackpadWidget: View {
    let context: WidgetContext

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.panelLook) private var look
    /// The night screen covers the panel: a page under it still counts as on screen, so the line closes here.
    @Environment(\.panelCovered) private var covered
    @State private var link: TrackpadLink?
    @State private var onScreen = false
    @State private var barActive = false
    @State private var touching = false
    /// The pad's gestures, shared by the touch view and this view (which releases a held button before closing).
    @State private var engine = TrackpadEngine(options: TrackpadOptions(.object([:])))

    private var options: TrackpadOptions { TrackpadOptions(context.options) }

    var body: some View {
        let options = options
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "rectangle.and.hand.point.up.left")
                Text(options.title ?? L("Trackpad")).lineLimit(1)
                Spacer(minLength: 4)
                if options.control { TrackpadStatusChip(status: link?.status ?? .idle) }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(look.text.opacity(0.85))
            .padding(.horizontal, 6)

            pad(options)
        }
        .onAppear {
            onScreen = true
            update()
        }
        .onDisappear {
            onScreen = false
            update()
        }
        .onChange(of: scenePhase) { _, _ in update() }
        .onChange(of: covered) { _, _ in update() }
        .onChange(of: options.control) { _, _ in update() }
    }

    @ViewBuilder
    private func pad(_ options: TrackpadOptions) -> some View {
        let refused = link?.status == .controlOff
        let enabled = options.control && !refused
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(look.text.opacity(touching ? 0.10 : 0.06))
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(look.text.opacity(0.18), lineWidth: 1)

            HStack(spacing: 0) {
                if enabled, options.scrollBar == .left { bar(options) }
                VStack(spacing: 8) {
                    Image(systemName: enabled ? "cursorarrow.motionlines" : "lock.fill")
                        .font(.title2)
                        .foregroundStyle(enabled ? look.accentColor : look.text.opacity(0.6))
                    Text(enabled ? options.hint : turnOnControl(options))
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(look.text.opacity(0.7))
                        .minimumScaleFactor(0.7)
                        .accessibilityIdentifier(enabled ? "trackpad-hint" : "trackpad-turn-on-control")
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if enabled, options.scrollBar == .right { bar(options) }
            }
            .allowsHitTesting(false)

            // refused by the computer: the pad stops taking touches (pages swipe over it) while the link retries
            if enabled, let link {
                TrackpadSurface(engine: engine, options: options, gesturesAct: context.session.state?.os == "macos",
                                link: link, barActive: $barActive, touching: $touching)
                    .accessibilityIdentifier("trackpad-surface")
                    .accessibilityLabel(options.title ?? L("Trackpad"))
                    .accessibilityHint(options.hint)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func bar(_ options: TrackpadOptions) -> some View {
        VStack {
            Image(systemName: "chevron.up")
            Spacer()
            Image(systemName: "chevron.down")
        }
        .font(.caption2.weight(.bold))
        .foregroundStyle(look.text.opacity(barActive ? 0.9 : 0.45))
        .padding(.vertical, 10)
        .frame(width: options.scrollBarWidth)
        .frame(maxHeight: .infinity)
        .background(look.text.opacity(barActive ? 0.16 : 0.07))
    }

    private func turnOnControl(_ options: TrackpadOptions) -> String {
        options.control
            ? L("Turn on control: the computer refused this trackpad. Allow mouse control for it in the computer's widget settings.")
            : options.hint
    }

    /// Opens the line while on screen, uncovered, with the app in front (and control on); otherwise releases and closes
    /// it.
    private func update() {
        let shouldRun = onScreen && !covered && scenePhase == .active && options.control
        if shouldRun {
            if link == nil { link = TrackpadLink(host: context.connection) }
            link?.start()
        } else if let link, link.isStarted {
            // a held button is released before the line closes
            for case let .send(message) in engine.reset() { link.send(message) }
            link.stop()
        }
    }
}

/// How the pad reaches the computer, in a few words.
private struct TrackpadStatusChip: View {
    let status: TrackpadLink.Status

    var body: some View {
        let (text, symbol): (String, String) = {
            switch status {
            case .idle: return (L("Paused"), "pause.circle")
            case .connecting: return (L("Connecting…"), "ellipsis.circle")
            case .socket: return (L("Live"), "dot.radiowaves.left.and.right")
            case .posting: return (L("Sending by request"), "arrow.up.circle")
            case .controlOff: return (L("Control off"), "lock.circle")
            case .unreachable: return (L("Not answering"), "exclamationmark.circle")
            }
        }()
        Label(text, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(.caption2)
            .foregroundStyle(status == .socket ? Color.green : Color.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityIdentifier("trackpad-status")
    }
}

/// The touch surface: a UIKit view that takes every touch on the pad (so the pager does not turn the page under a
/// finger) and feeds them to a `TrackpadEngine`, whose messages go to the host's link.
private struct TrackpadSurface: UIViewRepresentable {
    let engine: TrackpadEngine
    let options: TrackpadOptions
    let gesturesAct: Bool
    let link: TrackpadLink
    @Binding var barActive: Bool
    @Binding var touching: Bool

    func makeUIView(context: Context) -> TrackpadTouchView {
        let view = TrackpadTouchView(engine: engine)
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        view.isAccessibilityElement = true
        view.accessibilityTraits = .allowsDirectInteraction
        apply(to: view)
        return view
    }

    func updateUIView(_ view: TrackpadTouchView, context: Context) {
        apply(to: view)
    }

    static func dismantleUIView(_ view: TrackpadTouchView, coordinator: ()) {
        view.release()
    }

    private func apply(to view: TrackpadTouchView) {
        view.link = link
        view.engine.options = options
        view.engine.gesturesAct = gesturesAct
        view.onBarActive = { active in if barActive != active { barActive = active } }
        view.onTouching = { active in if touching != active { touching = active } }
    }
}

final class TrackpadTouchView: UIView {
    let engine: TrackpadEngine
    weak var link: TrackpadLink?
    var onBarActive: ((Bool) -> Void)?
    var onTouching: ((Bool) -> Void)?
    private var displayLink: CADisplayLink?
    private lazy var capture = TouchCapture(pad: self)

    init(engine: TrackpadEngine) {
        self.engine = engine
        super.init(frame: .zero)
        addGestureRecognizer(capture)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { release() }
    }

    /// Drops every touch and releases a held button (the pad left the screen).
    func release() {
        handle(engine.reset())
        stopFrames()
    }

    private func barContains(_ point: CGPoint) -> Bool {
        let options = engine.options
        switch options.scrollBar {
        case .none: return false
        case .left: return point.x <= options.scrollBarWidth
        case .right: return point.x >= bounds.width - options.scrollBarWidth
        }
    }

    fileprivate func began(_ touches: Set<UITouch>, event: UIEvent?) {
        let list = touches.map { touch -> TrackpadTouch in
            let point = touch.location(in: self)
            return TrackpadTouch(id: Self.id(touch), point: point, onBar: barContains(point))
        }
        handle(engine.touchesBegan(list, at: event?.timestamp ?? CACurrentMediaTime()))
    }

    fileprivate func moved(_ touches: Set<UITouch>, event: UIEvent?) {
        handle(engine.touchesMoved(touches.map { TrackpadTouch(id: Self.id($0), point: $0.location(in: self)) },
                                   at: event?.timestamp ?? CACurrentMediaTime()))
    }

    fileprivate func ended(_ touches: Set<UITouch>, event: UIEvent?, cancelled: Bool) {
        handle(engine.touchesEnded(touches.map { TrackpadTouch(id: Self.id($0), point: $0.location(in: self)) },
                                   at: event?.timestamp ?? CACurrentMediaTime(), cancelled: cancelled))
    }

    private static func id(_ touch: UITouch) -> Int { ObjectIdentifier(touch).hashValue }

    private func handle(_ effects: [TrackpadEffect]) {
        for effect in effects {
            switch effect {
            case let .send(message): link?.send(message)
            case let .feel(kind): TrackpadHaptics.play(kind, strength: engine.options.hapticStrength)
            }
        }
        onBarActive?(engine.isBarActive)
        onTouching?(engine.activeTouches > 0)
        if engine.isBusy { startFrames() } else { stopFrames() }
    }

    private func startFrames() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: FrameTarget(self), selector: #selector(FrameTarget.frame(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopFrames() {
        displayLink?.invalidate()
        displayLink = nil
    }

    fileprivate func onFrame(_ time: CFTimeInterval) {
        handle(engine.tick(at: time))
    }

    /// Breaks the display link's strong reference to the view.
    private final class FrameTarget {
        weak var pad: TrackpadTouchView?
        init(_ pad: TrackpadTouchView) { self.pad = pad }
        @objc func frame(_ link: CADisplayLink) {
            guard let pad else { return link.invalidate() }
            pad.onFrame(link.timestamp)
        }
    }
}

/// Takes every touch on the pad: it begins with the first finger and never fails while one is down, and every other
/// gesture recognizer (the pager's scroll, the page's taps) must wait for it to fail, so none of them fires under the
/// pad. The touches themselves go to the pad's engine.
private final class TouchCapture: UIGestureRecognizer {
    private unowned let pad: TrackpadTouchView
    private var down: Set<UITouch> = []

    init(pad: TrackpadTouchView) {
        self.pad = pad
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool { other !== self }
    override func canBePrevented(by preventing: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        down.formUnion(touches)
        pad.began(touches, event: event)
        state = state == .possible ? .began : .changed
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        pad.moved(touches, event: event)
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        down.subtract(touches)
        pad.ended(touches, event: event, cancelled: false)
        state = down.isEmpty ? .ended : .changed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        down.subtract(touches)
        pad.ended(touches, event: event, cancelled: true)
        state = down.isEmpty ? .cancelled : .changed
    }

    override func reset() {
        super.reset()
        down.removeAll()
    }
}

/// The pad's vibrations: a tick for a click, two for a right click, a firmer press for a drag, a longer one for a
/// gesture, a light tick per scroll notch; scaled by the widget's "Haptic feedback" setting. A device without a
/// vibration motor (iPad, the Simulator) does nothing.
enum TrackpadHaptics {
    @MainActor static func play(_ kind: TrackpadFeel, strength: Double) {
        guard strength > 0 else { return }
        func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, _ intensity: Double, after delay: TimeInterval = 0) {
            let fire = { UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: CGFloat(min(1, intensity * strength))) }
            if delay > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: fire) } else { fire() }
        }
        switch kind {
        case .click: impact(.light, 0.7)
        case .rightClick: impact(.light, 0.7); impact(.light, 0.7, after: 0.084)
        case .drag: impact(.medium, 0.8)
        case .swipe: impact(.medium, 0.7); impact(.medium, 0.7, after: 0.065)
        case .spread, .pinch: impact(.heavy, 0.8)
        case .scroll: impact(.soft, 0.4)
        }
    }
}
