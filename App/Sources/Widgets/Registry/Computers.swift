import DeskPanelKit
import SwiftUI

// Widget registry for S14 — multi-computer.
// Owned by S14: only that slice edits this file. Its views go in App/Sources/Widgets/Computers/.
// Types this slice owns (1, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `pcswitch`

extension WidgetRegistryGroup {
    static let computerWidgets = WidgetRegistryGroup(slice: .s14, entries: [
        WidgetRegistration("pcswitch") { context in ComputersWidget(context: context) },
    ])
}
