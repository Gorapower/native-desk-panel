import DeskPanelKit
import SwiftUI

// Widget registry for S4 — time and personal widgets.
// Owned by S4: only that slice edits this file. Its views go in App/Sources/Widgets/Time/ and App/Sources/Widgets/Personal/.
// Types this slice owns (20, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `clock`, `analog`, `worldclock`, `calendar`, `progress`, `countdown`, `pomodoro`, `focushistory`
//   `timer`, `water-intake`, `stopwatch`, `wordclock`, `prayer-times`, `note`, `checklist`, `counter`
//   `pet`, `breathe`, `quote`, `label`

extension WidgetRegistryGroup {
    static let timeAndPersonalWidgets = WidgetRegistryGroup(slice: .s4, entries: [
        WidgetRegistration("clock", bare: true) { context in ClockWidget(context: context) },
        WidgetRegistration("analog", bare: true) { context in AnalogClockWidget(context: context) },
        WidgetRegistration("worldclock") { context in WorldClockWidget(context: context) },
        WidgetRegistration("calendar") { context in CalendarWidget(context: context) },
        WidgetRegistration("progress") { context in TimeProgressWidget(context: context) },
        WidgetRegistration("countdown") { context in CountdownWidget(context: context) },
        WidgetRegistration("pomodoro") { context in PomodoroWidget(context: context) },
        WidgetRegistration("focushistory") { context in FocusHistoryWidget(context: context) },
        WidgetRegistration("timer") { context in QuickTimerWidget(context: context) },
        WidgetRegistration("water-intake") { context in WaterIntakeWidget(context: context) },
        WidgetRegistration("stopwatch") { context in StopwatchWidget(context: context) },
        WidgetRegistration("wordclock", bare: true) { context in WordClockWidget(context: context) },
        WidgetRegistration("prayer-times") { context in PrayerTimesWidget(context: context) },
        WidgetRegistration("note", bare: true) { context in NoteWidget(context: context) },
        WidgetRegistration("checklist") { context in ChecklistWidget(context: context) },
        WidgetRegistration("counter") { context in CounterWidget(context: context) },
        WidgetRegistration("pet") { context in PetWidget(context: context) },
        WidgetRegistration("breathe") { context in BreatheWidget(context: context) },
        WidgetRegistration("quote") { context in QuoteWidget(context: context) },
        WidgetRegistration("label", bare: true) { context in LabelWidget(context: context) },
    ])
}
