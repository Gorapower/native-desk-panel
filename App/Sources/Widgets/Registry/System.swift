import DeskPanelKit
import SwiftUI

// Widget registry for S3 — widget host and system widgets.
// Owned by S3: only that slice edits this file. Its views go in App/Sources/Widgets/System/.
// Types this slice owns (13, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `stat`, `gauge`, `chart`, `meters`, `gpu`, `topprocs`, `processes`, `apps`, `app-console`, `command`
//   `batteries`, `onair`, `meeting-status`

extension WidgetRegistryGroup {
    static let systemWidgets = WidgetRegistryGroup(slice: .s3, entries: [
        WidgetRegistration("stat") { context in StatWidget(context: context) },
        WidgetRegistration("gauge") { context in GaugeWidget(context: context) },
        WidgetRegistration("chart") { context in ChartWidget(context: context) },
        WidgetRegistration("meters") { context in MetersWidget(context: context) },
        WidgetRegistration("gpu") { context in GPUDetailsWidget(context: context) },
        WidgetRegistration("topprocs") { context in TopProcessesWidget(context: context) },
        WidgetRegistration("processes") { context in ProcessesWidget(context: context) },
        WidgetRegistration("apps") { context in AppsWidget(context: context) },
        WidgetRegistration("app-console") { context in AppConsoleWidget(context: context) },
        WidgetRegistration("command") { context in CommandWidget(context: context) },
        WidgetRegistration("batteries") { context in BatteriesWidget(context: context) },
        WidgetRegistration("onair", bare: true) { context in OnAirWidget(context: context) },
        WidgetRegistration("meeting-status", bare: true) { context in OnAirWidget(context: context, defaultText: "ON AIR") },
    ])
}
