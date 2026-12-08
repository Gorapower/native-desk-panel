import DeskPanelKit
import SwiftUI

// Widget registry for S5 — media and audio.
// Owned by S5: only that slice edits this file. Its views go in App/Sources/Widgets/Media/.
// Types this slice owns (4, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `media`, `lyrics`, `volume`, `spectrum`

extension WidgetRegistryGroup {
    static let mediaWidgets = WidgetRegistryGroup(slice: .s5, entries: [
        // WidgetRegistration("type") { context in MyWidgetView(context: context) },
    ])
}
