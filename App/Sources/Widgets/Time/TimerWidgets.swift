import Charts
import DeskPanelKit
import SwiftUI

// The timers keep their state in the host's `HostLocalStore` (survives a relaunch, never shared between computers);
// `TimeAlertsController` moves them on and rings their alarms while the panel shows, on any page.

/// A timer's face with its controls: the controls under it, or beside it in a wide card.
private struct TimerLayout<Face: View, Controls: View>: View {
    @ViewBuilder let face: () -> Face
    @ViewBuilder let controls: () -> Controls
    @Environment(\.widgetSpace) private var space

    var body: some View {
        if space.isWide, space.size.width >= (space.isCompact ? 170 : 280) {
            HStack(spacing: space.isCompact ? 10 : 20) {
                face()
                controls().frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: space.isCompact ? 4 : 12) {
                face()
                controls()
            }
        }
    }
}

/// Round buttons in a row, small where the card is.
private struct ControlRow<Content: View>: View {
    @ViewBuilder let content: (_ large: CGFloat, _ small: CGFloat) -> Content
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let narrow = space.size.width < 200
        HStack(spacing: space.isCompact ? 5 : narrow ? 10 : 16) {
            if space.isCompact { content(30, 26) } else if narrow { content(46, 36) } else { content(52, 44) }
        }
        .environment(\.layoutDirection, .leftToRight) // as every playback control
        .frame(maxWidth: .infinity)
    }
}

/// Quick timer (`timer`): presets start it; ▶/⏸ pauses, ✕ clears.
struct QuickTimerWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    private var storeKey: String { TimeStoreKey.timer(context.key) }

    var body: some View {
        let state = context.localValue(QuickTimer.self, storeKey) ?? QuickTimer()
        let color = context.optionColor("color", default: "#38bdf8")
        VStack(alignment: .leading, spacing: space.isCompact ? 4 : 12) {
            WidgetHeader(title: context.optionText("label") ?? L("Timer"), symbol: "timer", tint: color, shrinks: true)
            if state.isSet {
                TimelineView(.periodic(from: .now, by: look.refreshInterval)) { timeline in
                    let left = state.remaining(at: timeline.date)
                    TimerLayout {
                        TimerFace(progress: left / state.total, tint: color, label: formatTimer(left))
                    } controls: {
                        ControlRow { large, small in
                            RoundControl(symbol: "xmark", label: L("Clear"), tint: color, size: small) { update { $0.clear() } }
                            RoundControl(symbol: state.isRunning ? "pause.fill" : "play.fill", label: state.isRunning ? L("Pause") : L("Start"),
                                         prominent: true, tint: color, size: large) { update { $0.toggle(at: Date()) } }
                        }
                    }
                }
            } else {
                presets(color)
            }
        }
        .widgetInsets()
        .accessibilityIdentifier("time-timer")
    }

    /// The times to start it with, as capsules that share the card.
    private func presets(_ color: Color) -> some View {
        let presets = QuickTimer.presets(context.options)
        return GeometryReader { proxy in
            let columns = PageButtons.columns(count: presets.count, width: proxy.size.width, height: proxy.size.height)
            let gap: CGFloat = space.isCompact ? 5 : 8
            let rows = stride(from: 0, to: presets.count, by: columns).map { Array(presets[$0..<min($0 + columns, presets.count)]) }
            VStack(spacing: gap) {
                ForEach(IndexedRow.rows(rows)) { row in
                    HStack(spacing: gap) {
                        ForEach(row.value, id: \.self) { minutes in
                            let number = DailyCounter.format(minutes)
                            Button { update { $0.start(minutes: minutes, at: Date()) } } label: {
                                ViewThatFits(in: .horizontal) {
                                    Text(L("\(number) min"))
                                    Text(verbatim: number)
                                    Text(verbatim: number).minimumScaleFactor(0.5)
                                }
                                .monospacedDigit()
                            }
                            .buttonStyle(CapsuleControlStyle(tint: color, minHeight: 16))
                            .frame(maxHeight: 48)
                            .accessibilityLabel(L("\(number) min"))
                            .accessibilityIdentifier("timer-preset-\(number)")
                        }
                        // The last row keeps the columns of the others.
                        ForEach(row.value.count..<max(columns, row.value.count), id: \.self) { _ in Color.clear.frame(maxHeight: 48) }
                    }
                }
            }
            .font(space.isCompact ? .caption : .subheadline)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private func update(_ change: (inout QuickTimer) -> Void) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
    @Environment(\.widgetSpace) private var space

    private var storeKey: String { TimeStoreKey.pomodoro(context.key) }

    var body: some View {
        let plan = PomodoroPlan(options: context.options)
        TimelineView(.periodic(from: .now, by: look.refreshInterval)) { timeline in
            let state = Pomodoro.load(context.localValue(Pomodoro.self, storeKey), plan: plan, now: timeline.date)
            let step = plan.steps[state.step]
            let color: Color = step.kind == .focus ? .red : step.kind == .long ? .blue : .green
            let left = state.remaining(at: timeline.date)
            VStack(alignment: .leading, spacing: space.isCompact ? 4 : 12) {
                if plan.bad != nil, !showsSubtitle {
                    // No line of its own for it: the warning takes the title's place.
                    ViewThatFits(in: .horizontal) {
                        WidgetHeader(title: L("Invalid sequence"), symbol: "exclamationmark.triangle.fill", tint: .orange)
                        Text(L("Invalid sequence")).font(.footnote.weight(.semibold)).foregroundStyle(.orange)
                            .lineLimit(1).minimumScaleFactor(0.85).dynamicTypeSize(...DynamicTypeSize.large)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(subtitle(plan: plan, state: state))
                } else {
                    WidgetHeader(title: state.label(plan: plan), symbol: step.kind == .focus ? "brain.head.profile" : "cup.and.saucer.fill", tint: color,
                                 note: showsSubtitle || space.size.width < 220 ? "" : subtitle(plan: plan, state: state), shrinks: true)
                }
                TimerLayout {
                    TimerFace(progress: 1 - left / step.length, tint: color, label: formatTimer(left))
                } controls: {
                    VStack(spacing: 10) {
                        if showsSubtitle {
                            Text(subtitle(plan: plan, state: state)).font(.footnote).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center).lineLimit(2)
                        }
                        ControlRow { large, small in
                            RoundControl(symbol: "arrow.counterclockwise", label: L("Restart"), tint: color, size: small) {
                                update(plan) { s, _ in s.restart(plan: plan) }
                            }
                            RoundControl(symbol: state.isRunning ? "pause.fill" : "play.fill", label: state.isRunning ? L("Pause") : L("Start"),
                                         prominent: true, tint: color, size: large) { update(plan) { s, now in s.toggle(plan: plan, at: now) } }
                            RoundControl(symbol: "forward.end.fill", label: L("Skip"), tint: color, size: small) {
                                update(plan) { s, now in s.skip(plan: plan, at: now) }
                            }
                        }
                    }
                }
            }
            .widgetInsets()
        }
        .accessibilityIdentifier("time-pomodoro")
    }

    /// The rounds and sessions have a line of their own.
    private var showsSubtitle: Bool { !space.isCompact && (space.isWide || space.size.height >= 230) }

    private func subtitle(plan: PomodoroPlan, state: Pomodoro) -> String {
        if let bad = plan.bad { return L("Sequence not understood: \"\(bad)\"") }
        let tomatoes = state.count == 0 ? L("No sessions today")
            : String(repeating: "🍅", count: min(state.count, 6)) + (state.count > 6 ? " ×\(state.count)" : "")
        return plan.rounds > 1 ? L("Round \(state.round + 1)/\(plan.rounds) · \(tomatoes)") : tomatoes
    }

    private func update(_ plan: PomodoroPlan, _ change: (inout Pomodoro, Date) -> Void) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { timeline in
            let history = context.localValue(FocusHistory.self, TimeStoreKey.focusHistory) ?? FocusHistory()
            let live = context.session.layout.map { TimeAlarms.liveFocusMinutes(layout: $0, store: context.localStore, at: timeline.date) } ?? 0
            let values = history.values(now: timeline.date, live: live)
            let days = FocusHistory.week(endingOn: timeline.date)
            VStack(alignment: .leading, spacing: space.isCompact ? 4 : 8) {
                // A small card has the number at the end of its first line.
                WidgetHeader(title: L("Focus history"), symbol: "chart.bar.fill", tint: look.accentColor, shrinks: true) {
                    if space.isCompact {
                        Text(verbatim: "\(shown(values, days).day) \(shown(values, days).minutes) min".trimmingCharacters(in: .whitespaces))
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                    }
                }
                if !space.isCompact {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        WidgetValue(value: "\(shown(values, days).minutes)", unit: "min")
                        Text(shown(values, days).day).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                bars(values, days)
            }
            .widgetInsets()
        }
        .accessibilityIdentifier("time-focushistory")
    }

    /// The picked day's minutes, else the whole week's.
    private func shown(_ values: [Int], _ days: [Date]) -> (day: String, minutes: Int) {
        guard let selected else { return ("", values.reduce(0, +)) }
        return (days[selected].formatted(.dateTime.weekday(.abbreviated).locale(Localization.locale)), values[selected])
    }

    private func bars(_ values: [Int], _ days: [Date]) -> some View {
        let top = Double(max(values.max() ?? 0, 1))
        let mark = min(0.07, 4 / max(40, space.size.height - 90)) // about 4 pt
        return VStack(spacing: 4) {
            Chart(0..<7, id: \.self) { i in
                // A day without focus keeps a low mark, so an empty week still reads as a chart.
                BarMark(x: .value("Day", String(i)), y: .value("Minutes", max(Double(values[i]), top * mark)), width: .ratio(0.62))
                    .foregroundStyle(values[i] == 0 ? Color(.systemFill) : look.accentColor.opacity(i == (selected ?? 6) ? 1 : 0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .chartXScale(domain: (0..<7).map(String.init), range: .plotDimension(padding: 0))
            .chartYScale(domain: 0...top)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(days[i].formatted(.dateTime.weekday(space.size.width < 260 ? .narrow : .abbreviated).locale(Localization.locale)))
                        .fontWeight(i == (selected ?? 6) ? .semibold : .regular)
                        .foregroundStyle(i == (selected ?? 6) ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .font(.caption)
            .lineLimit(1)
        }
        .accessibilityHidden(true)
        // Every day is a button, over its bar and its name.
        .overlay {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        selected = selected == i ? nil : i
                    } label: { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("\(days[i].formatted(.dateTime.weekday(.wide).locale(Localization.locale))), \(values[i]) minutes"))
                }
            }
        }
    }
}

/// Stopwatch (`stopwatch`): ▶/⏸, lap while running, reset while stopped; the last six laps.
struct StopwatchWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    private var storeKey: String { TimeStoreKey.stopwatch(context.key) }

    var body: some View {
        let state = context.localValue(Stopwatch.self, storeKey) ?? Stopwatch()
        let listsLaps = !state.laps.isEmpty && (space.size.height >= 200 || (space.isWide && !space.isCompact))
        VStack(alignment: .leading, spacing: space.isCompact ? 4 : 12) {
            // The last lap stands beside the title, or in its place in a narrow card.
            let lap = listsLaps ? nil : state.laps.last.map { "#\(state.laps.count)  " + Stopwatch.format($0, tenths: look.eInk) }
            let narrow = space.size.width < 230
            WidgetHeader(title: narrow ? lap ?? L("Stopwatch") : L("Stopwatch"), symbol: "stopwatch.fill", tint: look.accentColor,
                         note: narrow ? "" : lap ?? "", shrinks: true)
            if listsLaps, space.isWide {
                HStack(spacing: 20) {
                    VStack(spacing: 12) {
                        time(state)
                        controls(state)
                    }
                    laps(state)
                }
            } else if listsLaps {
                time(state).frame(maxHeight: 80)
                controls(state)
                laps(state)
            } else {
                TimerLayout { time(state) } controls: { controls(state) }
            }
        }
        .widgetInsets()
        .accessibilityIdentifier("time-stopwatch")
    }

    private func time(_ state: Stopwatch) -> some View {
        // hundredths while running; e-ink redraws every few seconds, with tenths
        TimelineView(.periodic(from: .now, by: state.isRunning && !look.eInk ? 0.05 : look.refreshInterval)) { timeline in
            FittedText(text: Stopwatch.format(state.elapsed(at: timeline.date), tenths: look.eInk),
                       styles: [.largeTitle, .title, .title2, .title3, .headline, .subheadline], weight: .medium, singleLine: true)
                .monospacedDigit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func controls(_ state: Stopwatch) -> some View {
        ControlRow { large, small in
            RoundControl(symbol: state.isRunning ? "flag.fill" : "arrow.counterclockwise", label: state.isRunning ? L("Lap") : L("Restart"),
                         size: small) { update { $0.lapOrReset(at: Date()) } }
            RoundControl(symbol: state.isRunning ? "pause.fill" : "play.fill", label: state.isRunning ? L("Pause") : L("Start"),
                         prominent: true, size: large) { update { $0.toggle(at: Date()) } }
        }
    }

    private func laps(_ state: Stopwatch) -> some View {
        WidgetRows(data: IndexedRow.rows(state.laps).reversed().prefix(6)) { lap in
            HStack {
                Text(verbatim: "#\(lap.id + 1)").foregroundStyle(.secondary)
                Spacer()
                Text(Stopwatch.format(lap.value, tenths: look.eInk))
            }
            .font(.subheadline)
            .monospacedDigit()
        }
    }

    private func update(_ change: (inout Stopwatch) -> Void) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
    @Environment(\.widgetSpace) private var space

    private var storeKey: String { TimeStoreKey.water(context.key) }

    var body: some View {
        let settings = WaterIntake.Settings(options: context.options)
        TimelineView(.everyMinute) { timeline in
            let state = WaterIntake.fresh(context.localValue(WaterIntake.self, storeKey), settings: settings, now: timeline.date)
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeader(title: L("Water intake"), symbol: "drop.fill", tint: .cyan, shrinks: true)
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    WidgetValue(value: state.total.formatted(), unit: "/ " + ml(settings.goal))
                }
                MeterBar(fraction: Double(state.total) / Double(settings.goal), tint: .cyan)
                Text(L("\(ml(max(0, settings.goal - state.total))) remaining")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    ForEach([250, 500], id: \.self) { amount in
                        Button { add(amount, settings) } label: {
                            ViewThatFits(in: .horizontal) {
                                Text(verbatim: "+" + ml(amount))
                                Text(verbatim: "+\(amount)").minimumScaleFactor(0.6)
                            }
                        }
                        .buttonStyle(CapsuleControlStyle(tint: .cyan))
                        .accessibilityLabel(Text(verbatim: "+" + ml(amount)))
                        .accessibilityIdentifier("water-add-\(amount)")
                    }
                }
                .font(.footnote)
                .frame(maxHeight: space.size.height >= 220 ? 40 : 32)
                if context.place.h >= 4 || context.place.w >= 5 { ownAmount(settings) }
            }
            .widgetInsets(compact: space.size.height < 200)
        }
        .accessibilityIdentifier("time-water-intake")
    }

    private func ownAmount(_ settings: WaterIntake.Settings) -> some View {
        HStack(spacing: 8) {
            TextField("ml", text: $custom)
                .keyboardType(.numberPad)
                .focused($typing)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(Color(.tertiarySystemFill), in: Capsule())
            Button("Log water") {
                if let amount = Int(custom), (1...20000).contains(amount) { add(amount, settings) }
                custom = ""
                typing = false
            }
            .buttonStyle(CapsuleControlStyle(tint: .cyan))
            .frame(maxHeight: 32)
            .disabled(Int(custom).map { !(1...20000).contains($0) } ?? true)
        }
        .font(.footnote)
    }

    private func ml(_ n: Int) -> String { n.formatted() + " ml" }

    private func add(_ amount: Int, _ settings: WaterIntake.Settings) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        var state = WaterIntake.fresh(context.localValue(WaterIntake.self, storeKey), settings: settings, now: Date())
        state.add(amount, settings: settings, now: Date())
        context.setLocalValue(state, storeKey)
    }
}
