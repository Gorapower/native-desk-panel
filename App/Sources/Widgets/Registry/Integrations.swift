import DeskPanelKit
import SwiftUI

// Widget registry for S9 — agent-fed integrations.
// Owned by S9: only that slice edits this file. Its views go in App/Sources/Widgets/Integrations/.
// Types this slice owns (21, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `slack`, `ha`, `hadash`, `push`, `klipper`, `bambu`, `octoprint`, `websites`, `mqtt`, `inbox`
//   `camera`, `nextup`, `agenda`, `photos`, `docker`, `clipboard`, `steam`, `steam-activity`
//   `steam-library`, `github-stars`, `github` (from S8, which left it to this slice)

extension WidgetRegistryGroup {
    static let integrationWidgets = WidgetRegistryGroup(slice: .s9, entries: [
        WidgetRegistration("docker") { context in DockerWidget(context: context) },
        WidgetRegistration("ha") { context in HomeAssistantWidget(context: context) },
        WidgetRegistration("hadash") { context in HomeAssistantDashboardWidget(context: context) },
        WidgetRegistration("mqtt") { context in MQTTWidget(context: context) },
        WidgetRegistration("push") { context in PushValueWidget(context: context) },
        WidgetRegistration("inbox") { context in InboxWidget(context: context) },
        WidgetRegistration("slack") { context in SlackWidget(context: context) },
        WidgetRegistration("clipboard") { context in ClipboardHistoryWidget(context: context) },
        WidgetRegistration("github") { context in GitHubWidget(context: context) },
        WidgetRegistration("github-stars") { context in GitHubStarsWidget(context: context) },
        WidgetRegistration("websites", bare: true) { context in WebsitesWidget(context: context) }, // no card while all are up (autoHide)
        WidgetRegistration("klipper") { context in PrinterWidget(context: context, kind: .klipper) },
        WidgetRegistration("octoprint") { context in PrinterWidget(context: context, kind: .octoprint) },
        WidgetRegistration("bambu") { context in PrinterWidget(context: context, kind: .bambu) },
        WidgetRegistration("camera") { context in CameraWidget(context: context) },
        WidgetRegistration("photos") { context in PhotoFrameWidget(context: context) },
        WidgetRegistration("nextup") { context in NextUpWidget(context: context) },
        WidgetRegistration("agenda") { context in AgendaWidget(context: context) },
        WidgetRegistration("steam") { context in SteamFriendsWidget(context: context) },
        WidgetRegistration("steam-activity") { context in SteamActivityWidget(context: context) },
        WidgetRegistration("steam-library") { context in SteamLibraryWidget(context: context) },
    ])
}
