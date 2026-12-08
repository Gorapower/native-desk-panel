// Adapted from PhoneBox (https://github.com/ersinkoc/phonebox), android/app/src/main/assets/www/widgets/controls.js
// (`W.trackpad`, agent 0.10.19). Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: a pure state machine with an injected clock instead of DOM pointer events, timers and animation frames;
// touches arrive in batches (one UIKit event per display frame), so each batch is one frame of the original.

import CoreGraphics
import Foundation

/// A vibration the pad asks for. The view plays it (if the device can) at `TrackpadOptions.hapticStrength`.
public enum TrackpadFeel: String, Equatable, Sendable {
    case click, rightClick, drag, swipe, spread, pinch, scroll
}

/// What the engine asks for: a message to send to the computer, or a vibration.
public enum TrackpadEffect: Equatable, Sendable {
    case send(TrackpadMessage)
    case feel(TrackpadFeel)
}

/// One touch the pad reports: a stable id while the finger is down, its position in points, and whether it is on the
/// scroll bar.
public struct TrackpadTouch: Equatable, Sendable {
    public var id: Int
    public var point: CGPoint
    public var onBar: Bool

    public init(id: Int, point: CGPoint, onBar: Bool = false) {
        self.id = id
        self.point = point
        self.onBar = onBar
    }
}

/// Turns touches on the pad into the stock trackpad's messages, as the stock web panel does:
///
/// - one finger moves the pointer (with the Windows precision-touchpad gain curve when acceleration is on), a short
///   tap clicks, touch-and-hold (or tap then touch again, with double-tap drag) holds the button down to drag;
/// - two fingers scroll (locked to an axis once the direction is clear, coasting after a flick) and a two-finger tap
///   right-clicks; a finger on the scroll bar scrolls vertically;
/// - three or four fingers swipe, four or more spread or pinch; after a gesture the fingers do nothing until all lift.
///
/// Time is in seconds from any fixed origin and only moves forward. Timers (hold, double-tap window, landing grace,
/// gesture settle) and the scroll's coast run from `tick(at:)`, which the view calls every display frame while
/// `isBusy`.
public final class TrackpadEngine {
    public var options: TrackpadOptions
    /// Whether the computer is a Mac: the gestures vibrate only there, as only macOS acts on them.
    public var gesturesAct: Bool

    public init(options: TrackpadOptions, gesturesAct: Bool = false) {
        self.options = options
        self.gesturesAct = gesturesAct
    }

    // MARK: - Constants (ms and points, as in the web panel)

    static let landingGraceMs = 40.0
    static let tapMaxMs = 300.0
    static let rightTapMaxMs = 400.0
    static let moveThreshold: CGFloat = 6
    static let scrollVelocityWindowMs = 90.0
    static let scrollInertiaTauMs = 230.0
    static let scrollInertiaMinStop = 0.12
    static let scrollInertiaMaxV = 45.0
    static let scrollInertiaMaxGapMs = 200.0
    static let gestureQuietMs = 90.0

    // MARK: - State

    private struct Pointer {
        var start: CGPoint
        var last: CGPoint
        var base: CGPoint
        var downTime: Double
        var lastMoveTime: Double
        var history: [(t: Double, p: CGPoint)]
        var isBar: Bool
        var order: Int
    }

    private struct Shape {
        var n: Int
        var cx: Double
        var cy: Double
        var r: Double
    }

    private var pointers: [Int: Pointer] = [:]
    private var pointerOrder = 0
    private var maxActive = 0
    private var moved = false
    private var tapFired = false
    private var sequenceCancelled = false
    public private(set) var isDragging = false
    private var holdDeadline: Double?
    private var pendingTapDeadline: Double?
    private var lastTapUpTime = 0.0

    private var accDx = 0.0, accDy = 0.0
    private var initMoveDx = 0.0, initMoveDy = 0.0
    private var landingDeadline: Double?

    private var accScrollX = 0.0, accScrollY = 0.0
    private enum Axis { case x, y, free }
    private var scrollAxis: Axis?
    private var cumScrollX = 0.0, cumScrollY = 0.0
    private var scrollSamples: [(t: Double, dx: Double, dy: Double)] = []
    private var inertia: (vx: Double, vy: Double, last: Double)?

    private var gestureBase: Shape?
    private var gestureFired = false
    private var gestureQuietDeadline: Double?

    private var scrollSince = 0.0
    private var lastScrollTick = -Double.infinity

    private var out: [TrackpadEffect] = []

    /// Whether a timer or the coast is pending: the view keeps calling `tick(at:)` meanwhile.
    public var isBusy: Bool {
        holdDeadline != nil || pendingTapDeadline != nil || landingDeadline != nil || gestureQuietDeadline != nil
            || inertia != nil
    }

    /// Touches down on the pad now.
    public var activeTouches: Int { pointers.count }

    /// Whether a scroll-bar touch is down (the bar lights up).
    public var isBarActive: Bool { pointers.values.contains { $0.isBar } }

    // MARK: - Touches

    public func touchesBegan(_ touches: [TrackpadTouch], at time: TimeInterval) -> [TrackpadEffect] {
        let now = time * 1000
        for touch in touches { began(touch, now: now) }
        return take()
    }

    public func touchesMoved(_ touches: [TrackpadTouch], at time: TimeInterval) -> [TrackpadEffect] {
        let now = time * 1000
        var checkGestureNow = false
        for touch in touches where pointers[touch.id] != nil {
            if moved(touch, now: now) { checkGestureNow = true }
        }
        // the fingers are judged together once per frame, never between two of them
        if checkGestureNow, gestureBase != nil, !gestureFired { checkGesture(final: false, now: now) }
        flushMove()
        flushScroll(now: now)
        return take()
    }

    /// Fingers lifted (`cancelled`: the system took the touches, e.g. a call or a system gesture).
    public func touchesEnded(_ touches: [TrackpadTouch], at time: TimeInterval, cancelled: Bool = false) -> [TrackpadEffect] {
        let now = time * 1000
        // the lifted fingers' last positions count (a quick flick can lift in the frame of its last move)
        for touch in touches where pointers[touch.id] != nil && !cancelled {
            pointers[touch.id]!.last = touch.point
        }
        for touch in touches where pointers[touch.id] != nil {
            ended(touch.id, now: now, cancelled: cancelled)
        }
        return take()
    }

    /// Runs the timers and the coast at `time`.
    public func tick(at time: TimeInterval) -> [TrackpadEffect] {
        let now = time * 1000
        if let deadline = holdDeadline, now >= deadline {
            holdDeadline = nil
            if !moved, !tapFired, maxActive == 1, pointers.count == 1, !isDragging {
                isDragging = true
                clearPendingInitMove()
                flushMove()
                send(.mouseDown)
                feel(.drag)
            }
        }
        if let deadline = pendingTapDeadline, now >= deadline {
            flushPendingTap()
        }
        if let deadline = landingDeadline, now >= deadline {
            landingDeadline = nil
            if maxActive != 1 || pointers.count != 1 || (!moved && !isDragging) {
                initMoveDx = 0; initMoveDy = 0
            } else if initMoveDx != 0 || initMoveDy != 0 {
                accDx += initMoveDx; accDy += initMoveDy
                initMoveDx = 0; initMoveDy = 0
                flushMove()
            }
        }
        if let deadline = gestureQuietDeadline, now >= deadline {
            gestureQuietDeadline = nil
            if gestureBase != nil, !gestureFired { checkGesture(final: true, now: now) }
        }
        coast(now: now)
        return take()
    }

    /// The pad leaves the screen: a held button is released and everything pending is dropped.
    public func reset() -> [TrackpadEffect] {
        if isDragging { send(.mouseUp) }
        isDragging = false
        pointers.removeAll()
        maxActive = 0; moved = false; tapFired = false; sequenceCancelled = false
        holdDeadline = nil; pendingTapDeadline = nil; landingDeadline = nil; gestureQuietDeadline = nil
        clearPendingInitMove()
        accDx = 0; accDy = 0; accScrollX = 0; accScrollY = 0
        scrollAxis = nil; cumScrollX = 0; cumScrollY = 0
        cancelInertia()
        gestureBase = nil; gestureFired = false; scrollSince = 0
        return take()
    }

    // MARK: - Pointer down / move / up (the web panel's handlers)

    private func began(_ touch: TrackpadTouch, now: Double) {
        cancelInertia()
        pointerOrder += 1
        pointers[touch.id] = Pointer(start: touch.point, last: touch.point, base: touch.point, downTime: now,
                                     lastMoveTime: now, history: [(now, touch.point)], isBar: touch.onBar,
                                     order: pointerOrder)
        maxActive = max(maxActive, pointers.count)
        if pointers.count > 1 {
            clearPendingInitMove()
            accDx = 0; accDy = 0
            holdDeadline = nil
            pendingTapDeadline = nil
            if isDragging {
                isDragging = false
                send(.mouseUp)
            }
            scrollAxis = nil
            cumScrollX = 0; cumScrollY = 0
            if pointers.count >= 3 { scrollSamples.removeAll() }
        }
        if touch.onBar, pendingTapDeadline != nil { flushPendingTap() }
        if !touch.onBar { rebase() }
        guard !touch.onBar, pointers.count == 1 else { return }
        moved = false
        tapFired = false
        if options.doubleTapDrag {
            if pendingTapDeadline != nil {
                let withinInterval = now - lastTapUpTime < options.holdDuration
                pendingTapDeadline = nil
                flushMove()
                if withinInterval {
                    isDragging = true
                    send(.mouseDown)
                    feel(.drag)
                } else {
                    send(.click)
                    feel(.click)
                }
            }
        } else {
            holdDeadline = now + options.holdDuration
        }
    }

    /// Returns whether the gestures should be judged after this frame.
    private func moved(_ touch: TrackpadTouch, now: Double) -> Bool {
        guard var pt = pointers[touch.id] else { return false }
        let rawDx = Double(touch.point.x - pt.last.x), rawDy = Double(touch.point.y - pt.last.y)
        pt.last = touch.point
        pointers[touch.id] = pt
        // after a gesture fires, the fingers still down do nothing until all of them lift
        if gestureFired { return false }

        if pt.isBar {
            let factor: Double = options.naturalScroll ? 1 : -1
            queueScroll(0, rawDy * options.scrollSpeed * 10 * factor)
            return false
        }

        if hypot(touch.point.x - pt.start.x, touch.point.y - pt.start.y) > Self.moveThreshold {
            moved = true
            if !isDragging { holdDeadline = nil }
        }

        var check = false
        if gestureBase != nil, !gestureFired {
            check = true
            gestureQuietDeadline = now + Self.gestureQuietMs
        }

        // the pointer never moves once a second finger has been part of this touch
        if pointers.count == 1, maxActive == 1 {
            var gain = 1.0
            if options.acceleration {
                let elapsed = now - pt.lastMoveTime
                if elapsed > 60 {
                    let dt = max(12, min(35, elapsed))
                    gain = Self.gain(hypot(rawDx, rawDy) / dt)
                    pt.history = [(now - dt, CGPoint(x: Double(touch.point.x) - rawDx, y: Double(touch.point.y) - rawDy)),
                                  (now, touch.point)]
                } else {
                    pt.history.append((now, touch.point))
                    while pt.history.count > 2, now - pt.history[0].t > 45 { pt.history.removeFirst() }
                    let oldest = pt.history[0]
                    let dt = now - oldest.t
                    if dt > 0 {
                        gain = Self.gain(Double(hypot(touch.point.x - oldest.p.x, touch.point.y - oldest.p.y)) / dt)
                    } else {
                        gain = Self.gain(0)
                    }
                }
                pt.lastMoveTime = now
                pointers[touch.id] = pt
            }
            let moveDx = rawDx * gain * options.sensitivity, moveDy = rawDy * gain * options.sensitivity
            // hold tap jitter (≤ 6 points) until the finger means to move, and the first moves briefly for a
            // second finger that may be landing
            if !isDragging, !moved || now - pt.downTime < Self.landingGraceMs {
                initMoveDx += moveDx; initMoveDy += moveDy
                if landingDeadline == nil, moved {
                    landingDeadline = max(now, pt.downTime + Self.landingGraceMs)
                }
            } else {
                landingDeadline = nil
                accDx += initMoveDx + moveDx; accDy += initMoveDy + moveDy
                initMoveDx = 0; initMoveDy = 0
            }
        } else if pointers.count == 2 {
            if isDragging {
                isDragging = false
                send(.mouseUp)
            }
            let factorY: Double = options.naturalScroll ? 1 : -1
            let factorX: Double = options.naturalScroll ? -1 : 1
            // both fingers move, so each gives half: ×5 matches the one-finger bar's ×10
            let scale = options.scrollSpeed * 5
            let dxDelta = rawDx * scale * factorX, dyDelta = rawDy * scale * factorY
            cumScrollX += abs(rawDx); cumScrollY += abs(rawDy)
            switch scrollAxis {
            case nil:
                if cumScrollX + cumScrollY > 3 {
                    moved = true
                    if cumScrollY >= cumScrollX * 1.25 { scrollAxis = .y }
                    else if cumScrollX >= cumScrollY * 1.25 { scrollAxis = .x }
                    else { scrollAxis = .free }
                }
            case .y?:
                if abs(rawDx) > abs(rawDy) * 2.5, abs(rawDx) > 7 { scrollAxis = .x; cumScrollX = abs(rawDx); cumScrollY = 0 }
            case .x?:
                if abs(rawDy) > abs(rawDx) * 2.5, abs(rawDy) > 7 { scrollAxis = .y; cumScrollY = abs(rawDy); cumScrollX = 0 }
            case .free?:
                break
            }
            var sendX = 0.0, sendY = 0.0
            switch scrollAxis {
            case .y?: sendY = dyDelta
            case .x?: sendX = dxDelta
            default:
                sendX = abs(rawDx) >= 1.5 ? dxDelta : 0
                sendY = abs(rawDy) >= 1.5 ? dyDelta : 0
            }
            queueScroll(sendX, sendY)
            if sendX != 0 || sendY != 0 {
                scrollSamples.append((now, sendX, sendY))
                while let first = scrollSamples.first, now - first.t > Self.scrollVelocityWindowMs { scrollSamples.removeFirst() }
            }
        }
        return check
    }

    private func ended(_ id: Int, now: Double, cancelled: Bool) {
        holdDeadline = nil
        if cancelled {
            sequenceCancelled = true
            scrollSamples.removeAll()
        }
        if pointers.count == 1, maxActive == 1 {
            landingDeadline = nil
            if moved || isDragging, !cancelled, initMoveDx != 0 || initMoveDy != 0 {
                accDx += initMoveDx; accDy += initMoveDy
            }
            initMoveDx = 0; initMoveDy = 0
        }
        if !cancelled, gestureBase != nil, !gestureFired { checkGesture(final: true, now: now) }
        guard let pt = pointers[id] else { return }
        let duration = now - pt.downTime
        if pt.isBar {
            flushScroll(now: now)
        } else if isDragging {
            flushMove()
            send(.mouseUp)
            isDragging = false
            tapFired = true
            if options.doubleTapDrag, !moved, maxActive == 1, duration < Self.tapMaxMs, !cancelled {
                send(.click)
                feel(.click)
            }
        } else if !moved, !tapFired, !cancelled {
            if maxActive == 1, duration < Self.tapMaxMs {
                if options.doubleTapDrag {
                    lastTapUpTime = now
                    pendingTapDeadline = now + options.holdDuration
                } else {
                    flushMove()
                    send(.click)
                    feel(.click)
                }
                tapFired = true
            } else if maxActive == 2, duration < Self.rightTapMaxMs {
                flushMove()
                flushScroll(now: now)
                send(.rightClick)
                feel(.rightClick)
                tapFired = true
            }
        }
        pointers[id] = nil
        rebase()
        if pointers.count < 2 {
            scrollAxis = nil
            cumScrollX = 0; cumScrollY = 0
        }
        if pointers.isEmpty {
            let shouldCoast = !sequenceCancelled && !cancelled && !gestureFired && maxActive == 2 && moved
            maxActive = 0; moved = false; tapFired = false; sequenceCancelled = false
            gestureFired = false; gestureBase = nil; scrollSince = 0
            flushMove()
            flushScroll(now: now)
            if shouldCoast { startInertia(now: now) } else { scrollSamples.removeAll() }
        }
    }

    // MARK: - Movement and scrolling

    /// The Windows Precision Touchpad ballistics curve: 3.5× base gain with a controlled +1.6× flick boost.
    static func gain(_ velocity: Double) -> Double {
        let vp = velocity * velocity
        return 3.5 + (1.6 * vp) / (2.0 + vp)
    }

    /// `Math.round`: halves go up (towards +∞), as in the web panel.
    static func jsRound(_ value: Double) -> Int { Int((value + 0.5).rounded(.down)) }

    private func clearPendingInitMove() {
        landingDeadline = nil
        initMoveDx = 0; initMoveDy = 0
    }

    private func flushMove() {
        let dx = Self.jsRound(accDx), dy = Self.jsRound(accDy)
        accDx -= Double(dx); accDy -= Double(dy)
        if dx != 0 || dy != 0 { send(.move(dx: dx, dy: dy)) }
    }

    private func queueScroll(_ dx: Double, _ dy: Double) {
        accScrollX += dx; accScrollY += dy
    }

    private func flushScroll(now: Double) {
        let sx = Self.jsRound(accScrollX), sy = Self.jsRound(accScrollY)
        accScrollX -= Double(sx); accScrollY -= Double(sy)
        guard sx != 0 || sy != 0 else { return }
        send(.scroll(dx: sx, dy: sy))
        // a light tick for each wheel notch (120), at most one every 45 ms
        scrollSince += Double(abs(sx) + abs(sy))
        guard scrollSince >= 120, now - lastScrollTick >= 45 else { return }
        scrollSince = scrollSince.truncatingRemainder(dividingBy: 120)
        lastScrollTick = now
        feel(.scroll)
    }

    private func flushPendingTap() {
        guard pendingTapDeadline != nil else { return }
        pendingTapDeadline = nil
        flushMove()
        send(.click)
        feel(.click)
    }

    private func cancelInertia() {
        inertia = nil
        scrollSamples.removeAll()
    }

    private func startInertia(now: Double) {
        defer { scrollSamples.removeAll() }
        guard options.inertialScroll, let newest = scrollSamples.last?.t else { return }
        guard now - newest <= Self.scrollVelocityWindowMs else { return }
        let cutoff = newest - Self.scrollVelocityWindowMs
        var sumDx = 0.0, sumDy = 0.0, oldest = newest
        for sample in scrollSamples where sample.t >= cutoff {
            sumDx += sample.dx; sumDy += sample.dy
            oldest = min(oldest, sample.t)
        }
        let span = max(24, newest - oldest)
        var vx = sumDx / span, vy = sumDy / span
        let speed = hypot(vx, vy)
        guard speed >= 1.2 * options.scrollSpeed else { return }
        if speed > Self.scrollInertiaMaxV {
            let k = Self.scrollInertiaMaxV / speed
            vx *= k; vy *= k
        }
        inertia = (vx, vy, now)
    }

    private func coast(now: Double) {
        guard var state = inertia else { return }
        let dt = now - state.last
        guard dt > 0 else { return }
        if dt > Self.scrollInertiaMaxGapMs {
            inertia = nil
            accScrollX = 0; accScrollY = 0
            return
        }
        state.last = now
        let decay = exp(-dt / Self.scrollInertiaTauMs)
        accScrollX += state.vx * Self.scrollInertiaTauMs * (1 - decay)
        accScrollY += state.vy * Self.scrollInertiaTauMs * (1 - decay)
        state.vx *= decay; state.vy *= decay
        inertia = state
        flushScroll(now: now)
        if hypot(state.vx, state.vy) < Self.scrollInertiaMinStop {
            inertia = nil
            accScrollX = 0; accScrollY = 0
        }
    }

    // MARK: - Gestures

    private var fingers: [Pointer] { pointers.values.filter { !$0.isBar }.sorted { $0.order < $1.order } }

    private func shape() -> Shape {
        let ps = fingers
        let n = ps.count
        guard n > 0 else { return Shape(n: 0, cx: 0, cy: 0, r: 0) }
        var cx = 0.0, cy = 0.0, r = 0.0
        for p in ps { cx += Double(p.last.x); cy += Double(p.last.y) }
        cx /= Double(n); cy /= Double(n)
        for p in ps { r += hypot(Double(p.last.x) - cx, Double(p.last.y) - cy) }
        return Shape(n: n, cx: cx, cy: cy, r: r / Double(n))
    }

    /// Measure from here: with three or more fingers down, or there is no gesture to judge.
    private func rebase() {
        gestureQuietDeadline = nil
        gestureBase = !gestureFired && fingers.count >= 3 ? shape() : nil
        for (id, var p) in pointers where !p.isBar {
            p.base = p.last
            pointers[id] = p
        }
    }

    private enum Radial { case outward, inward }

    /// Outward when every finger that moved went mostly away from the middle it started around, inward when towards.
    private func radialMotion(_ b: Shape) -> Radial? {
        var out = 0, inward = 0, other = 0
        for p in fingers {
            let dx = Double(p.last.x - p.base.x), dy = Double(p.last.y - p.base.y), d = hypot(dx, dy)
            if d <= 12 { continue } // it rests
            let rx = Double(p.base.x) - b.cx, ry = Double(p.base.y) - b.cy, r = hypot(rx, ry)
            if r < 8 { continue } // it started in the middle: neither away nor towards
            let along = (dx * rx + dy * ry) / (d * r)
            if along >= 0.6 { out += 1 } else if along <= -0.6 { inward += 1 } else { other += 1 }
        }
        if other == 0, out > 0, inward == 0 { return .outward }
        if other == 0, inward > 0, out == 0 { return .inward }
        return nil
    }

    /// A swipe is judged as it goes, from how far the fingers' middle moved; a spread or pinch only when the fingers
    /// have finished (one lifts, or they rested for a moment).
    private func checkGesture(final: Bool, now: Double) {
        guard let b = gestureBase else { return }
        let g = shape()
        if g.n != b.n { rebase(); return } // a finger landed or lifted: measure again from here
        let dx = g.cx - b.cx, dy = g.cy - b.cy, dist = hypot(dx, dy)
        let ratio = b.r > 8 ? g.r / b.r : 1
        let movers = fingers.filter { hypot($0.last.x - $0.base.x, $0.last.y - $0.base.y) > 12 }.count
        let together = movers >= (g.n + 1) / 2
        let way = radialMotion(b)
        let gesture: TrackpadGesture
        if final, g.n >= 4, together, way == .outward, dist < 45, ratio > 1.35 {
            gesture = .spread
        } else if final, g.n >= 4, together, way == .inward, dist < 45, ratio < 0.72 {
            gesture = .pinch
        } else if dist > 60 {
            let direction: TrackpadGesture.Direction = abs(dx) > abs(dy) ? (dx < 0 ? .left : .right) : (dy < 0 ? .up : .down)
            gesture = .swipe(fingers: min(g.n, 4), direction)
        } else {
            return
        }
        gestureFired = true
        gestureQuietDeadline = nil
        cancelInertia()
        moved = true
        send(.gesture(gesture))
        switch gesture {
        case .swipe: feel(.swipe)
        case .spread: feel(.spread)
        case .pinch: feel(.pinch)
        }
    }

    // MARK: - Output

    private func send(_ message: TrackpadMessage) { out.append(.send(message)) }

    private func feel(_ kind: TrackpadFeel) {
        guard options.hapticStrength > 0 else { return }
        if kind == .scroll, !options.scrollHaptics { return }
        if [.swipe, .spread, .pinch].contains(kind), !gesturesAct { return }
        out.append(.feel(kind))
    }

    private func take() -> [TrackpadEffect] {
        defer { out.removeAll() }
        return out
    }
}
