import DeskPanelKit
import SwiftUI

// Widget registry for S9 — agent-fed integrations.
// Owned by S9: only that slice edits this file. Its views go in App/Sources/Widgets/Integrations/.
// Types this slice owns (20, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `slack`, `ha`, `hadash`, `push`, `klipper`, `bambu`, `octoprint`, `websites`, `mqtt`, `inbox`
//   `camera`, `nextup`, `agenda`, `photos`, `docker`, `clipboard`, `steam`, `steam-activity`
//   `steam-library`, `github-stars`

extension WidgetRegistryGroup {
    static let integrationWidgets = WidgetRegistryGroup(slice: .s9, entries: [
        // WidgetRegistration("type") { context in MyWidgetView(context: context) },
    ])
}
