import DeskPanelKit
import SwiftUI

// Widget registry for S7 — trackpad.
// Owned by S7: only that slice edits this file. Its views go in App/Sources/Widgets/Trackpad/.
// Types this slice owns (1, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `trackpad`

extension WidgetRegistryGroup {
    static let trackpadWidgets = WidgetRegistryGroup(slice: .s7, entries: [
        WidgetRegistration("trackpad") { context in TrackpadWidget(context: context) },
    ])
}
