import DeskPanelKit
import SwiftUI

// The timers keep their state in the host's `HostLocalStore` (survives a relaunch, never shared between computers);
// `TimeAlertsController` moves them on and rings their alarms while the panel shows, on any page.

/// Quick timer (`timer`): presets start it; ▶/⏸ pauses, ✕ clears.
struct QuickTimerWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look

    private var storeKey: String { TimeStoreKey.timer(context.key) }

    var body: some View {
        let state = context.localValue(QuickTimer.self, storeKey) ?? QuickTimer()
        let color = context.optionColor("color", default: "#38bdf8")
        TimelineView(.periodic(from: .now, by: look.refreshInterval)) { timeline in
            VStack(spacing: 6) {
                TimeCardTitle(text: context.optionText("label") ?? "Timer")
                let left = state.remaining(at: timeline.date)
                TimeProgressRing(progress: state.isSet ? left / state.total : 0, color: color) {
                    Text(state.isSet ? formatTimer(left) : "—")
                        .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.3)
                }
                .frame(maxHeight: .infinity)
                if state.isSet {
                    HStack(spacing: 14) {
                        TimeRoundButton(symbol: "xmark", label: "Clear", tint: color) { update { $0.clear() } }
                        TimeRoundButton(symbol: state.isRunning ? "pause.fill" : "play.fill", label: state.isRunning ? "Pause" : "Start",
                                    prominent: true, tint: color) { update { $0.toggle(at: Date()) } }
                    }
                } else {
                    let presets = QuickTimer.presets(context.options)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: min(4, max(1, presets.count))), spacing: 4) {
                        ForEach(presets, id: \.self) { minutes in
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                update { $0.start(minutes: minutes, at: Date()) }
                            } label: {
                                Text(DailyCounter.format(minutes) + "m").font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 26)
                                    .background(color.opacity(0.18), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("timer-preset-\(DailyCounter.format(minutes))")
                        }
                    }
                }
            }
            .padding(10)
        }
        .accessibilityIdentifier("time-timer")
    }

    private func update(_ change: (inout QuickTimer) -> Void) {
        var state = context.localValue(QuickTimer.self, storeKey) ?? QuickTimer()
        change(&state)
        context.setLocalValue(state.isSet ? state : nil, storeKey)
    }
}

/// Pomodoro (`pomodoro`): focus and break steps (or the widget's own sequence) with rounds, today's sessions as
/// tomatoes, ↺ restart, ▶/⏸ and ⏭ skip.
struct PomodoroWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look

    private var storeKey: String { TimeStoreKey.pomodoro(context.key) }

    var body: some View {
        let plan = PomodoroPlan(options: context.options)
        TimelineView(.periodic(from: .now, by: look.refreshInterval)) { timeline in
            let state = Pomodoro.load(context.localValue(Pomodoro.self, storeKey), plan: plan, now: timeline.date)
            let step = plan.steps[state.step]
            let color: Color = step.kind == .focus ? .red : step.kind == .long ? .blue : .green
            let left = state.remaining(at: timeline.date)
            VStack(spacing: 6) {
                TimeProgressRing(progress: 1 - left / step.length, color: color) {
                    Text(formatTimer(left))
                        .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.3)
                }
                .frame(maxHeight: .infinity)
                Text(state.label(plan: plan)).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                Text(subtitle(plan: plan, state: state)).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.6)
                HStack(spacing: 14) {
                    TimeRoundButton(symbol: "arrow.counterclockwise", label: "Restart", tint: color) { update(plan) { s, _ in s.restart(plan: plan) } }
                    TimeRoundButton(symbol: state.isRunning ? "pause.fill" : "play.fill", label: state.isRunning ? "Pause" : "Start",
                                prominent: true, tint: color) { update(plan) { s, now in s.toggle(plan: plan, at: now) } }
                    TimeRoundButton(symbol: "forward.end.fill", label: "Skip", tint: color) { update(plan) { s, now in s.skip(plan: plan, at: now) } }
                }
            }
            .padding(10)
        }
        .accessibilityIdentifier("time-pomodoro")
    }

    private func subtitle(plan: PomodoroPlan, state: Pomodoro) -> String {
        if let bad = plan.bad { return "Sequence not understood: \"\(bad)\"" }
        let tomatoes = state.count == 0 ? "No sessions today"
            : String(repeating: "🍅", count: min(state.count, 6)) + (state.count > 6 ? " ×\(state.count)" : "")
        return plan.rounds > 1 ? "Round \(state.round + 1)/\(plan.rounds) · \(tomatoes)" : tomatoes
    }

    private func update(_ plan: PomodoroPlan, _ change: (inout Pomodoro, Date) -> Void) {
        let now = Date()
        var state = Pomodoro.load(context.localValue(Pomodoro.self, storeKey), plan: plan, now: now)
        // a step that has just ended is moved on by the alarm first (so ▶ does not restart a finished step)
        if let ends = state.endsAt, ends <= now { return }
        change(&state, now)
        context.setLocalValue(state, storeKey)
    }
}

/// Focus history (`focushistory`): finished Pomodoro focus minutes of the last seven days, today with the step that
/// is still going. A tap on a day shows its minutes.
struct FocusHistoryWidget: View {
    let context: WidgetContext
    @State private var selected: Int?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { timeline in
            let history = context.localValue(FocusHistory.self, TimeStoreKey.focusHistory) ?? FocusHistory()
            let live = context.session.layout.map { TimeAlarms.liveFocusMinutes(layout: $0, store: context.localStore, at: timeline.date) } ?? 0
            let values = history.values(now: timeline.date, live: live)
            let days = FocusHistory.week(endingOn: timeline.date)
            VStack(alignment: .leading, spacing: 4) {
                TimeCardTitle(text: "Focus history", trailing: "\(values.reduce(0, +)) min")
                GeometryReader { proxy in
                    let maximum = Double(max(values.max() ?? 1, 1))
                    let points = values.enumerated().map { i, v in
                        CGPoint(x: (Double(i) + 0.5) / 7 * proxy.size.width,
                                y: proxy.size.height * (0.92 - Double(v) / maximum * 0.85))
                    }
                    ZStack(alignment: .topLeading) {
                        Path { p in p.addLines(points) }
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                        Circle().fill(Color.accentColor).frame(width: 8, height: 8).position(points[6])
                        if let selected {
                            Rectangle().fill(Color.secondary.opacity(0.4)).frame(width: 1, height: proxy.size.height)
                                .position(x: points[selected].x, y: proxy.size.height / 2)
                            Text("\(days[selected].formatted(.dateTime.weekday(.abbreviated))) · \(values[selected]) min")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.regularMaterial, in: Capsule())
                                .position(x: min(max(points[selected].x, 48), proxy.size.width - 48), y: 10)
                        }
                    }
                }
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            selected = selected == i ? nil : i
                        } label: {
                            Text(days[i].formatted(.dateTime.weekday(.abbreviated)))
                                .font(.caption2.weight(i == 6 ? .bold : .regular))
                                .foregroundStyle(selected == i ? Color.accentColor : .secondary)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(days[i].formatted(.dateTime.weekday(.wide))), \(values[i]) minutes")
                    }
                }
            }
            .padding(10)
        }
        .accessibilityIdentifier("time-focushistory")
    }
}

/// Stopwatch (`stopwatch`): ▶/⏸, lap while running, reset while stopped; the last six laps.
struct StopwatchWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look

    private var storeKey: String { TimeStoreKey.stopwatch(context.key) }

    var body: some View {
        let state = context.localValue(Stopwatch.self, storeKey) ?? Stopwatch()
        // hundredths while running; e-ink redraws every few seconds, with tenths
        TimelineView(.periodic(from: .now, by: state.isRunning && !look.eInk ? 0.05 : look.refreshInterval)) { timeline in
            VStack(spacing: 6) {
                TimeCardTitle(text: "Stopwatch")
                Text(Stopwatch.format(state.elapsed(at: timeline.date), tenths: look.eInk))
                    .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.3)
                    .frame(maxHeight: .infinity)
                HStack(spacing: 14) {
                    TimeRoundButton(symbol: state.isRunning ? "flag.fill" : "arrow.counterclockwise",
                                label: state.isRunning ? "Lap" : "Restart") { update { $0.lapOrReset(at: Date()) } }
                    TimeRoundButton(symbol: state.isRunning ? "pause.fill" : "play.fill", label: state.isRunning ? "Pause" : "Start",
                                prominent: true) { update { $0.toggle(at: Date()) } }
                }
                if !state.laps.isEmpty, context.place.h >= 3 {
                    VStack(spacing: 1) {
                        ForEach(Array(state.laps.enumerated().reversed().prefix(context.place.h >= 4 ? 6 : 2)), id: \.offset) { i, lap in
                            HStack {
                                Text("#\(i + 1)").foregroundStyle(.secondary)
                                Spacer()
                                Text(Stopwatch.format(lap, tenths: look.eInk))
                            }
                            .font(.caption.monospacedDigit())
                        }
                    }
                }
            }
            .padding(10)
        }
        .accessibilityIdentifier("time-stopwatch")
    }

    private func update(_ change: (inout Stopwatch) -> Void) {
        var state = context.localValue(Stopwatch.self, storeKey) ?? Stopwatch()
        change(&state)
        context.setLocalValue(state == Stopwatch() ? nil : state, storeKey)
    }
}

/// Water intake (`water-intake`): today's millilitres against the goal, +250/+500 and an own amount, with an
/// optional reminder every N minutes until the goal is met.
struct WaterIntakeWidget: View {
    let context: WidgetContext
    @State private var custom = ""
    @FocusState private var typing: Bool

    private var storeKey: String { TimeStoreKey.water(context.key) }

    var body: some View {
        let settings = WaterIntake.Settings(options: context.options)
        TimelineView(.everyMinute) { timeline in
            let state = WaterIntake.fresh(context.localValue(WaterIntake.self, storeKey), settings: settings, now: timeline.date)
            VStack(alignment: .leading, spacing: 6) {
                TimeCardTitle(text: "Water intake")
                Text("\(ml(state.total)) / \(ml(settings.goal))").font(.title3.weight(.semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.5)
                ProgressView(value: Double(min(settings.goal, state.total)), total: Double(settings.goal)).tint(.cyan)
                Text("\(ml(max(0, settings.goal - state.total))) remaining").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    ForEach([250, 500], id: \.self) { amount in
                        Button("+\(ml(amount))") { add(amount, settings) }
                            .buttonStyle(.bordered).controlSize(.small)
                            .accessibilityIdentifier("water-add-\(amount)")
                    }
                }
                if context.place.h >= 4 || context.place.w >= 5 {
                    HStack(spacing: 6) {
                        TextField("ml", text: $custom)
                            .keyboardType(.numberPad)
                            .textFieldStyle(.roundedBorder)
                            .focused($typing)
                            .frame(maxWidth: 90)
                        Button("Log water") {
                            if let amount = Int(custom), (1...20000).contains(amount) { add(amount, settings) }
                            custom = ""
                            typing = false
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        .disabled(Int(custom).map { !(1...20000).contains($0) } ?? true)
                    }
                }
            }
            .padding(10)
        }
        .accessibilityIdentifier("time-water-intake")
    }

    private func ml(_ n: Int) -> String { n.formatted() + " ml" }

    private func add(_ amount: Int, _ settings: WaterIntake.Settings) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        var state = WaterIntake.fresh(context.localValue(WaterIntake.self, storeKey), settings: settings, now: Date())
        state.add(amount, settings: settings, now: Date())
        context.setLocalValue(state, storeKey)
    }
}
