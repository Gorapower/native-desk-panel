import DeskPanelKit
import SwiftUI

// Widget registry for S16 — phone extras.
// Owned by S16: only that slice edits this file. Its views go in App/Sources/Widgets/Phone/.
// Types this slice owns (3, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `battery`, `dictate`, `chargecare`

extension WidgetRegistryGroup {
    static let phoneWidgets = WidgetRegistryGroup(slice: .s16, entries: [
        WidgetRegistration("battery") { context in PhoneBatteryWidget(context: context) },
        WidgetRegistration("chargecare") { context in ChargeCareWidget(context: context) },
        WidgetRegistration("dictate") { context in DictationWidget(context: context) },
    ])
}
