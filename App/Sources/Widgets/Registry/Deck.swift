import DeskPanelKit
import SwiftUI

// Widget registry for S6 — shortcuts and Control Deck.
// Owned by S6: only that slice edits this file. Its views go in App/Sources/Widgets/Deck/.
// Types this slice owns (51, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `shortcuts`, `button`, `audio-mixer`, `app-volume`, `device-volume`, `audio-balance`, `equalizer`
//   `audio-meter`, `panic-mute`, `mics-camera-off`, `microphone`, `audio-inputs`, `audio-outputs`
//   `push-to-talk`, `audio-profiles`, `audio-ducking`, `media-sources`, `media-remote`, `media-seek`
//   `media-modes`, `media-sleep`, `brightness`, `power-plans`, `desktops`, `system-keys`, `power-controls`
//   `pc-listen`, `app-dock`, `hotkeys`, `macro-pad`, `window-layouts`, `project-launcher`, `snippets`
//   `presentation`, `display-profiles`, `focus-profile`, `meeting-controls`, `discord-controls`
//   `meeting-profile`, `task-runner`, `dev-servers`, `services`, `workflow-runner`, `script-pad`
//   `soundboard`, `radio`, `audio-routing`, `external-mixer`, `midi-pad`, `osc-pad`, `meeting-timer`

extension WidgetRegistryGroup {
    static let deckWidgets = WidgetRegistryGroup(slice: .s6, entries: [
        WidgetRegistration("shortcuts") { context in ShortcutGridWidget(context: context) },
        WidgetRegistration("button", bare: true) { context in BigButtonWidget(context: context) }, // the key is its own card
        WidgetRegistration("audio-mixer") { context in AudioDeckWidget(context: context, mode: .apps) },
        WidgetRegistration("app-volume") { context in AudioDeckWidget(context: context, mode: .app) },
        WidgetRegistration("device-volume") { context in AudioDeckWidget(context: context, mode: .output) },
        WidgetRegistration("audio-balance") { context in AudioDeckWidget(context: context, mode: .balance) },
        WidgetRegistration("audio-meter") { context in AudioDeckWidget(context: context, mode: .meter) },
        WidgetRegistration("microphone") { context in AudioDeckWidget(context: context, mode: .microphone) },
        WidgetRegistration("equalizer") { context in EqualizerDeckWidget(context: context) },
        WidgetRegistration("external-mixer") { context in ExternalMixerDeckWidget(context: context) },
        WidgetRegistration("audio-inputs") { context in ChooserDeckWidget(context: context, kind: .input) },
        WidgetRegistration("audio-outputs") { context in ChooserDeckWidget(context: context, kind: .output) },
        WidgetRegistration("media-sources") { context in ChooserDeckWidget(context: context, kind: .media) },
        WidgetRegistration("power-plans") { context in ChooserDeckWidget(context: context, kind: .plans) },
        WidgetRegistration("push-to-talk") { context in PushToTalkDeckWidget(context: context) },
        WidgetRegistration("power-controls") { context in PowerDeckWidget(context: context) },
        WidgetRegistration("panic-mute") { context in MuteAllDeckWidget(context: context, camera: false) },
        WidgetRegistration("mics-camera-off") { context in MuteAllDeckWidget(context: context, camera: true) },
        WidgetRegistration("desktops") { context in TwoButtonDeckWidget(context: context, kind: .desktops) },
        WidgetRegistration("system-keys") { context in TwoButtonDeckWidget(context: context, kind: .systemKeys) },
        WidgetRegistration("brightness") { context in BrightnessDeckWidget(context: context) },
        WidgetRegistration("audio-ducking") { context in DuckingDeckWidget(context: context) },
        WidgetRegistration("audio-profiles") { context in ProfilesDeckWidget(context: context) },
        WidgetRegistration("media-remote") { context in MediaDeckWidget(context: context, mode: .remote) },
        WidgetRegistration("media-seek") { context in MediaDeckWidget(context: context, mode: .seek) },
        WidgetRegistration("media-modes") { context in MediaDeckWidget(context: context, mode: .modes) },
        WidgetRegistration("media-sleep") { context in SleepTimerDeckWidget(context: context) },
        WidgetRegistration("pc-listen") { context in ListenDeckWidget(context: context) },
        WidgetRegistration("radio") { context in RadioDeckWidget(context: context) },
        WidgetRegistration("meeting-timer") { context in MeetingTimerDeckWidget(context: context) },
        actionGroup("app-dock"),
        actionGroup("hotkeys"),
        actionGroup("macro-pad"),
        actionGroup("window-layouts"),
        actionGroup("project-launcher"),
        actionGroup("snippets"),
        actionGroup("presentation"),
        actionGroup("display-profiles"),
        actionGroup("focus-profile"),
        actionGroup("meeting-controls"),
        actionGroup("discord-controls"),
        actionGroup("meeting-profile"),
        actionGroup("task-runner"),
        actionGroup("dev-servers"),
        actionGroup("services"),
        actionGroup("workflow-runner"),
        actionGroup("script-pad"),
        actionGroup("soundboard"),
        actionGroup("audio-routing"),
        actionGroup("midi-pad"),
        actionGroup("osc-pad"),
    ])

    /// One of the action groups: the computer's bindings of the kinds `DeckWidgetKind.actionGroups` names.
    private static func actionGroup(_ type: String) -> WidgetRegistration {
        WidgetRegistration(type) { context in
            ActionGroupDeckWidget(context: context, kinds: DeckWidgetKind.actionGroups[type] ?? [])
        }
    }
}
