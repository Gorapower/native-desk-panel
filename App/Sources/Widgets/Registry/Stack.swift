import DeskPanelKit
import SwiftUI

// Widget registry for S12 — Smart Stack, events and rules.
// Owned by S12: only that slice edits this file. Its views go in App/Sources/Widgets/Stack/.
// Types this slice owns (3, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `rules`, `stack`, `pagebuttons`

extension WidgetRegistryGroup {
    static let stackWidgets = WidgetRegistryGroup(slice: .s12, entries: [
        WidgetRegistration("rules") { context in RulesWidget(context: context) },
        // Each card draws its own card (or is bare), so the stack itself has none.
        WidgetRegistration("stack", bare: true) { context in
            // A new card list starts the stack over, so its turn never points past the cards it has now.
            SmartStackWidget(context: context).id(SmartStack(options: context.options).identity)
        },
        WidgetRegistration("pagebuttons", bare: true) { context in PageButtonsWidget(context: context) },
    ])
}
