import DeskPanelKit
import SwiftUI

// Widget registry for S3 — widget host and system widgets.
// Owned by S3: only that slice edits this file. Its views go in App/Sources/Widgets/System/.
// Types this slice owns (13, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `stat`, `gauge`, `chart`, `meters`, `gpu`, `topprocs`, `processes`, `apps`, `app-console`, `command`
//   `batteries`, `onair`, `meeting-status`

extension WidgetRegistryGroup {
    static let systemWidgets = WidgetRegistryGroup(slice: .s3, entries: [
        // WidgetRegistration("type") { context in MyWidgetView(context: context) },
    ])
}
