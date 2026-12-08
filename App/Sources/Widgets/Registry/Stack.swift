import DeskPanelKit
import SwiftUI

// Widget registry for S12 — Smart Stack, events and rules.
// Owned by S12: only that slice edits this file. Its views go in App/Sources/Widgets/Stack/.
// Types this slice owns (3, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `rules`, `stack`, `pagebuttons`

extension WidgetRegistryGroup {
    static let stackWidgets = WidgetRegistryGroup(slice: .s12, entries: [
        // WidgetRegistration("type") { context in MyWidgetView(context: context) },
    ])
}
