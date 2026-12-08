import DeskPanelKit
import SwiftUI

// Widget registry for S11 — phone-fetched web widgets and Custom HTML.
// Owned by S11: only that slice edits this file. Its views go in App/Sources/Widgets/Web/ and App/Sources/Widgets/CustomHTML/.
// Types this slice owns (13, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `stocks`, `guba`, `html`, `feeds`, `hackernews`, `exchange`, `crypto`, `image`, `weather`, `forecast`
//   `sun`, `air`, `moon`

extension WidgetRegistryGroup {
    static let webWidgets = WidgetRegistryGroup(slice: .s11, entries: [
        // WidgetRegistration("type") { context in MyWidgetView(context: context) },
    ])
}
