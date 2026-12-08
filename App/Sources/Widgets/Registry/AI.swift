import DeskPanelKit
import SwiftUI

// Widget registry for S8 — AI coding and approvals.
// Owned by S8: only that slice edits this file. Its views go in App/Sources/Widgets/AI/ (the permission prompt card
// is in App/Sources/Overlays/).
// Types this slice owns (6, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `quotas`, `codexbar`, `llama-swap`, `quotaring`, `sessions`, `github`
// `github` reads the GitHub part of the agent's `work` feed, an agent-fed integration; it is left to the
// integrations work (S9 in docs/parity-plan.md) and keeps its placeholder card here.

extension WidgetRegistryGroup {
    static let aiWidgets = WidgetRegistryGroup(slice: .s8, entries: [
        WidgetRegistration("sessions") { context in SessionsWidget(context: context) },
        WidgetRegistration("quotas") { context in QuotasWidget(context: context) },
        WidgetRegistration("codexbar") { context in QuotasWidget(context: context) },
        WidgetRegistration("quotaring") { context in QuotaRingWidget(context: context) },
        WidgetRegistration("llama-swap") { context in LlamaSwapWidget(context: context) },
    ])
}
