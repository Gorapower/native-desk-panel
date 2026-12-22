import DeskPanelKit
import SwiftUI

/// DailyCounter (`counter`): − and + by the widget's step, Reset; starts from zero each day unless `daily` is off.
struct CounterWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    private var storeKey: String { TimeStoreKey.counter(context.key) }

    var body: some View {
        let step = DailyCounter.step(context.options)
        let daily = DailyCounter.daily(context.options)
        let color = context.optionColor("color", default: "#a78bfa")
        TimelineView(.everyMinute) { timeline in
            let today = LocalDay.key(timeline.date)
            let value = (context.localValue(DailyCounter.self, storeKey) ?? DailyCounter(day: today)).current(today: today, daily: daily)
            let size: CGFloat = space.isCompact ? 30 : 48
            let minus = RoundControl(symbol: "minus", label: L("Minus \(DailyCounter.format(step))"), tint: color, size: size) {
                add(-step, daily: daily)
            }
            let plus = RoundControl(symbol: "plus", label: L("Plus \(DailyCounter.format(step))"), prominent: true, tint: color, size: size) {
                add(step, daily: daily)
            }
            VStack(spacing: space.isCompact ? 4 : 12) {
                WidgetHeader(title: context.optionText("label") ?? L("Counter"), symbol: "number", tint: color, shrinks: true) {
                    Button { change(to: 0, today: today, daily: daily) } label: {
                        ViewThatFits(in: .horizontal) {
                            Text("Reset")
                            Image(systemName: "arrow.counterclockwise")
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(color)
                        .contentShape(Rectangle().inset(by: -14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Reset")
                    .accessibilityIdentifier("counter-reset")
                }
                let number = FittedText(text: DailyCounter.format(value.n), styles: [.largeTitle, .title, .title2, .title3, .headline],
                                        weight: .bold, singleLine: true)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("counter-value")
                if space.isWide {
                    HStack(spacing: 4) {
                        minus
                        number
                        plus
                    }
                } else {
                    number
                    HStack(spacing: space.isCompact ? 14 : 24) {
                        minus
                        plus
                    }
                }
            }
            .widgetInsets()
        }
        .accessibilityIdentifier("personal-counter")
    }

    private func add(_ delta: Double, daily: Bool) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let today = LocalDay.key(Date())
        var value = context.localValue(DailyCounter.self, storeKey) ?? DailyCounter(day: today)
        value.add(delta, today: today, daily: daily)
        context.setLocalValue(value, storeKey)
    }

    private func change(to n: Double, today: String, daily: Bool) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        context.setLocalValue(DailyCounter(n: n, day: today), storeKey)
    }
}

/// Breathe (`breathe`): a ball that grows on the in-breath and shrinks on the out-breath; tap to start and stop. With
/// Reduce Motion it brightens and fades instead.
struct BreatheWidget: View {
    let context: WidgetContext
    @State private var start: Date?
    @Environment(\.widgetSpace) private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pattern = BreathePattern(options: context.options)
        TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
            let position = start.map { pattern.position(elapsed: timeline.date.timeIntervalSince($0)) }
            let layout = space.isWide ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: space.isCompact ? 4 : 12))
            layout {
                ball(scale(position))
                    .animation(.easeInOut(duration: position?.seconds ?? 1), value: position?.index)
                    .animation(.easeInOut(duration: 0.6), value: start == nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                let words = space.isCompact ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 0))
                words {
                    Text(position.map { phaseName($0.phase) } ?? L("Tap to start"))
                        .font(space.isCompact ? .footnote.weight(.semibold) : .headline)
                        .multilineTextAlignment(.center)
                        .lineLimit(space.isWide ? 2 : 1)
                        .minimumScaleFactor(0.7)
                    if let position {
                        Text(verbatim: "\(position.left)").font(space.isCompact ? .footnote : .title2).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: space.isWide ? .infinity : nil)
            }
            .widgetInsets(compact: true)
            .contentShape(Rectangle())
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                start = start == nil ? Date() : nil
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("personal-breathe")
    }

    /// Three soft rings around a solid core.
    private func ball(_ scale: CGFloat) -> some View {
        ZStack {
            ForEach(0..<4, id: \.self) { ring in
                Circle()
                    .fill(Color.cyan.opacity(ring == 3 ? 0.9 : 0.22))
                    .scaleEffect(1 - CGFloat(ring) * 0.2)
            }
        }
        .scaleEffect(reduceMotion ? 0.8 : scale)
        .opacity(reduceMotion ? 0.3 + 0.7 * scale : 1)
        .accessibilityHidden(true)
    }

    private func phaseName(_ phase: BreathePattern.Phase) -> String {
        switch phase {
        case .inhale: L("Inhale")
        case .hold: L("Hold")
        case .exhale: L("Exhale")
        }
    }

    private func scale(_ p: (index: Int, phase: BreathePattern.Phase, seconds: Double, left: Int)?) -> CGFloat {
        guard let p else { return 0.7 }
        switch p.phase {
        case .inhale: return 1
        case .exhale: return 0.45
        case .hold:
            // a hold keeps the size the breath before it left
            let before = p.index > 0 ? BreathePattern(options: context.options).phases[p.index - 1].phase : .exhale
            return before == .inhale ? 1 : 0.45
        }
    }
}

/// Quote (`quote`): a quote that changes every N minutes (the widget's own or built-in ones); a tap shows the next.
struct QuoteWidget: View {
    let context: WidgetContext
    @State private var taps = 0
    @Environment(\.panelLook) private var look
    @Environment(\.widgetAppearance) private var appearance
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let list = Quotes.list(context.options)
        let minutes = Quotes.minutes(context.options)
        // A quote is set in a serif unless the computer picked a font.
        let design: Font.Design = appearance.font == nil && look.theme.font == nil ? .serif : look.fontStyle(appearance).design
        TimelineView(.everyMinute) { timeline in
            let quote = list[Quotes.index(count: list.count, minutes: minutes, taps: taps, now: timeline.date)]
            let roomy = space.size.height >= 130
            VStack(alignment: .leading, spacing: roomy ? 8 : 2) {
                if roomy { Image(systemName: "quote.opening").font(.title3).foregroundStyle(look.accentColor).accessibilityHidden(true) }
                FittedText(text: quote.text, styles: [.title, .title2, .title3, .headline, .subheadline, .footnote, .caption], weight: .medium)
                    .fontDesign(design)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                if !quote.author.isEmpty, space.size.height >= 80 {
                    Text(quote.author).font(space.isCompact ? .caption : .subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .widgetInsets()
            .contentShape(Rectangle())
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                taps += 1
            }
        }
        .accessibilityIdentifier("personal-quote")
    }
}

/// Title (`label`, bare): a heading on the page.
struct LabelWidget: View {
    let context: WidgetContext

    var body: some View {
        FittedText(text: context.options["text"]?.stringValue ?? "", styles: [.largeTitle, .title, .title2, .title3, .headline, .footnote], weight: .bold)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .modifier(BareWidgetText())
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("personal-label")
    }
}

/// Pet (`pet`): a slime with a face that reacts to a tap and to what the computer is doing (AI sessions, load,
/// GitHub CI and quotas). Moves only while on screen; still on e-ink and with Reduce Motion.
struct PetWidget: View {
    let context: WidgetContext
    @State private var brain: PetBrain?
    @State private var shown: (mood: PetMood, reason: String) = (.idle, "free")
    @State private var squishAt: Date?
    @State private var freeUntil = Date()
    @Environment(\.panelLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let still = look.eInk || reduceMotion
        let skin = context.optionColor("color", default: "#4ade80")
        let ink = context.optionColor("eyeColor", default: "#111111")
        let lips = context.optionColor("mouthColor", default: "#111111")
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { timeline in
            let t = still ? 0 : timeline.date.timeIntervalSinceReferenceDate
            let squish = squishAt.map { max(0, 1 - timeline.date.timeIntervalSince($0) * 3) } ?? 0
            Canvas { g, size in
                PetDrawing(mood: shown.mood, t: t, squish: squish, body: skin, ink: ink, lips: lips)
                    .draw(in: &g, size: size)
            }
        }
        .padding(4)
        .contentShape(Rectangle())
        .onTapGesture {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            squishAt = Date()
            var b = brain ?? PetBrain(options: PetOptions(options: context.options), born: Date())
            b.poke(at: Date(), random: Double.random(in: 0..<1))
            shown = b.mood(at: Date())
            brain = b
        }
        .task(id: context.widget.id) {
            // the mood is read once a second from the host's live data while the pet is on screen
            while !Task.isCancelled {
                think()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(L("Pet, \(Self.moodName(shown.mood))"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("personal-pet")
    }

    private func think() {
        let now = Date()
        let options = PetOptions(options: context.options)
        var b = brain ?? PetBrain(options: options, born: now)
        b.options = options
        if now >= freeUntil {
            b.freeMood = [.idle, .idle, .idle, .happy, .love].randomElement()!
            freeUntil = now.addingTimeInterval(Double.random(in: 10...30))
        }
        let raw = PetRawSignals(state: context.session.state, work: context.session.work,
                                approvalsWaiting: !(context.session.approvals?.items.isEmpty ?? true),
                                quotas: context.session.quotas, musicPlaying: false, options: options)
        b.read(raw, at: now)
        shown = b.mood(at: now)
        brain = b
    }
}

/// The slime, drawn from its mood: a wobbling blob, eyes, brows, cheeks and mouth.
private struct PetDrawing {
    let mood: PetMood
    let t: Double
    let squish: Double
    let body: Color
    let ink: Color
    let lips: Color

    struct Face {
        var mouthW = 12.0, mouthOpen = 1.0, smile = 3.0, browTilt = 0.0, brow = 0.0, eyeH = 1.0, cheek = 0.0
        var tear = 0.0, sweat = 0.0, zzz = 0.0, hearts = 0.0, lookY = 0.0
    }

    var face: Face {
        var f = Face()
        switch mood {
        case .idle: break
        case .happy: f.mouthW = 20; f.mouthOpen = 9; f.smile = 10; f.eyeH = 0.75; f.cheek = 0.6
        case .surprised: f.mouthW = 9; f.mouthOpen = 12; f.smile = 0; f.brow = 1; f.eyeH = 1.25
        case .sad: f.mouthW = 13; f.smile = -6; f.browTilt = -5; f.brow = 1; f.eyeH = 0.9; f.tear = 1; f.lookY = 0.4
        case .angry: f.mouthW = 16; f.mouthOpen = 3; f.smile = -4; f.browTilt = 6; f.brow = 1; f.eyeH = 0.7
        case .love: f.mouthW = 16; f.mouthOpen = 5; f.smile = 8; f.eyeH = 0.85; f.cheek = 1; f.hearts = 1
        case .sleepy: f.mouthW = 8; f.mouthOpen = 3; f.smile = 0; f.eyeH = 0.08; f.cheek = 0.2; f.zzz = 1; f.lookY = 0.3
        case .focused: f.mouthW = 9; f.smile = 0; f.browTilt = 2; f.brow = 1; f.eyeH = 0.55; f.lookY = 0.5
        case .hot: f.mouthW = 14; f.mouthOpen = 8; f.smile = -1; f.browTilt = -3; f.brow = 1; f.eyeH = 0.8; f.cheek = 1; f.sweat = 1
        case .headphones: f.mouthW = 10; f.smile = 4; f.eyeH = 0.45; f.cheek = 0.3; f.lookY = 0.2
        }
        return f
    }

    func draw(in g: inout GraphicsContext, size: CGSize) {
        // the drawing's own space is 180 × 138 (as the stock SVG's viewBox), scaled to fit
        let scale = min(size.width / 180, size.height / 138)
        g.translateBy(x: (size.width - 180 * scale) / 2, y: (size.height - 138 * scale) / 2)
        g.scaleBy(x: scale, y: scale)
        g.translateBy(x: -10, y: -46)
        let f = face
        let sleepy = mood == .sleepy
        let breathe = sin(t * (sleepy ? 1.2 : 2.2)) * (sleepy ? 0.035 : 0.025)
        let sy = 1 - squish * 0.25 + breathe, sx = 1 + squish * 0.3 - breathe * 0.8
        let jitter = mood == .hot || mood == .angry ? sin(t * 40) * 0.5 : 0
        let cx = 100 + jitter, base = 168.0, R = 56.0, H = 62.0

        g.fill(Path(ellipseIn: CGRect(x: cx - 52 * sx, y: 165, width: 104 * sx, height: 14)), with: .color(.black.opacity(0.3)))
        var pts: [CGPoint] = []
        for i in 0..<16 {
            let a = Double(i) / 16 * .pi * 2
            let wob = sin(a * 3 + t * 2.1) * 2.2 + sin(a * 5 - t * 3.3) * 1.4
            let x = cos(a) * (R + wob) * sx
            var y = sin(a) * (H + wob) * sy
            if y > 0 { y *= 0.55 }
            pts.append(CGPoint(x: cx + x, y: base - H * 0.55 * sy + y))
        }
        let blob = Self.closedPath(pts)
        g.fill(blob, with: .radialGradient(Gradient(colors: [body.opacity(0.75), body, body.opacity(0.85)]),
                                           center: CGPoint(x: cx - 20, y: base - 80), startRadius: 4, endRadius: 110))
        g.fill(blob, with: .linearGradient(Gradient(colors: [.white.opacity(0.18), .black.opacity(0.18)]),
                                           startPoint: CGPoint(x: cx, y: base - 100), endPoint: CGPoint(x: cx, y: base)))

        let faceY = base - H * 0.62 * sy, faceX = cx
        g.fill(Path(ellipseIn: CGRect(x: faceX - 37, y: faceY - 32, width: 22, height: 12)), with: .color(.white.opacity(0.45)))
        let blink = (t.truncatingRemainder(dividingBy: 4.3)) < 0.12 ? 0.1 : 1.0
        for side in [-1.0, 1.0] {
            let ex = faceX + side * 20 * sx, ey = faceY - 6 + f.lookY * 3
            let eh = 11 * f.eyeH * blink * (1 - f.hearts)
            if f.hearts > 0.5 {
                var heart = Path()
                heart.move(to: CGPoint(x: ex, y: ey + 6))
                heart.addCurve(to: CGPoint(x: ex, y: ey - 4), control1: CGPoint(x: ex - 12, y: ey - 2), control2: CGPoint(x: ex - 6, y: ey - 11))
                heart.addCurve(to: CGPoint(x: ex, y: ey + 6), control1: CGPoint(x: ex + 6, y: ey - 11), control2: CGPoint(x: ex + 12, y: ey - 2))
                g.fill(heart, with: .color(Color(red: 1, green: 0.23, blue: 0.42)))
            } else {
                g.fill(Path(ellipseIn: CGRect(x: ex - 9, y: ey - max(0.6, eh), width: 18, height: max(1.2, eh * 2))), with: .color(.white))
                let pr = eh > 3 ? min(5, eh * 0.6) : 0
                if pr > 0 {
                    g.fill(Path(ellipseIn: CGRect(x: ex - pr, y: ey + f.lookY * 3 - pr, width: pr * 2, height: pr * 2)), with: .color(ink))
                    g.fill(Path(ellipseIn: CGRect(x: ex + 0.2, y: ey + f.lookY * 3 - 3.6, width: 3.2, height: 3.2)), with: .color(.white))
                }
            }
            if f.brow > 0 {
                let by = ey - 15, tilt = f.browTilt * -side
                var brow = Path()
                brow.move(to: CGPoint(x: ex - 7, y: by - tilt * 0.5))
                brow.addLine(to: CGPoint(x: ex + 7, y: by + tilt * 0.5))
                g.stroke(brow, with: .color(ink.opacity(f.brow)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            if f.cheek > 0 {
                g.fill(Path(ellipseIn: CGRect(x: ex + side * 7 - 7, y: ey + 8, width: 14, height: 8)),
                       with: .color(Color(red: 1, green: 0.42, blue: 0.6).opacity(f.cheek * 0.8)))
            }
        }
        let mx = faceX, my = faceY + 16 + f.lookY * 2, w = f.mouthW * sx, s = f.smile
        let open = f.mouthOpen * (mood == .hot ? 0.6 + sin(t * 9) * 0.4 : 1)
        var mouth = Path()
        mouth.move(to: CGPoint(x: mx - w, y: my - s * 0.4))
        mouth.addQuadCurve(to: CGPoint(x: mx + w, y: my - s * 0.4), control: CGPoint(x: mx, y: my + s * 0.6))
        mouth.addQuadCurve(to: CGPoint(x: mx - w, y: my - s * 0.4), control: CGPoint(x: mx, y: my + s * 0.6 + open * 1.6))
        mouth.closeSubpath()
        g.fill(mouth, with: .color(Color(red: 0.23, green: 0.05, blue: 0.1)))
        g.stroke(mouth, with: .color(lips), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
        if f.tear > 0 {
            let p = (t * 0.7).truncatingRemainder(dividingBy: 1)
            g.fill(Path(ellipseIn: CGRect(x: faceX - 26 * sx - 3, y: faceY + p * 20, width: 6, height: 9)),
                   with: .color(Color(red: 0.49, green: 0.83, blue: 0.99).opacity(1 - p)))
        }
        if f.sweat > 0 {
            let p = (t * 0.9).truncatingRemainder(dividingBy: 1)
            g.fill(Path(ellipseIn: CGRect(x: faceX + 34 * sx - 3, y: faceY - 38 + p * 22, width: 6, height: 9)),
                   with: .color(Color(red: 0.73, green: 0.9, blue: 0.99).opacity(1 - p)))
        }
        if f.zzz > 0 {
            let p = (t * 0.6).truncatingRemainder(dividingBy: 1)
            g.draw(Text("z").font(.system(size: 10 + p * 10, weight: .bold)).foregroundColor(body.opacity(1 - p)),
                   at: CGPoint(x: cx + 40 + p * 14, y: base - H * 1.1 - p * 24))
        }
    }

    static func closedPath(_ pts: [CGPoint]) -> Path {
        var p = Path()
        let n = pts.count
        p.move(to: pts[0])
        for i in 0..<n {
            let p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n]
            p.addCurve(to: p2,
                       control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                       control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
        }
        p.closeSubpath()
        return p
    }
}

extension PetWidget {
    /// The pet's mood for VoiceOver.
    static func moodName(_ mood: PetMood) -> String {
        switch mood {
        case .idle: return L("idle")
        case .happy: return L("happy")
        case .surprised: return L("surprised")
        case .sad: return L("sad")
        case .angry: return L("angry")
        case .love: return L("in love")
        case .sleepy: return L("sleepy")
        case .focused: return L("focused")
        case .hot: return L("hot")
        case .headphones: return L("listening")
        }
    }
}
