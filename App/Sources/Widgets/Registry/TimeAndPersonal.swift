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
        // WidgetRegistration("type") { context in MyWidgetView(context: context) },
    ])
}
