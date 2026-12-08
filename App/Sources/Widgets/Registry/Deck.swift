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
        // WidgetRegistration("type") { context in MyWidgetView(context: context) },
    ])
}
