import DeskPanelKit
import SwiftUI

// Widget registry for S8 — AI coding and approvals.
// Owned by S8: only that slice edits this file. Its views go in App/Sources/Widgets/AI/.
// Types this slice owns (6, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `quotas`, `codexbar`, `llama-swap`, `quotaring`, `sessions`, `github`

extension WidgetRegistryGroup {
    static let aiWidgets = WidgetRegistryGroup(slice: .s8, entries: [
        // WidgetRegistration("type") { context in MyWidgetView(context: context) },
    ])
}
