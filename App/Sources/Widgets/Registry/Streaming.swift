import DeskPanelKit
import SwiftUI

// Widget registry for S10 — Discord, OBS, Spotify, Plex.
// Owned by S10: only that slice edits this file. Its views go in App/Sources/Widgets/Discord/, App/Sources/Widgets/OBS/ and App/Sources/Widgets/Streaming/.
// Types this slice owns (18, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `discord`, `discord-bar`, `discord-chat`, `discord-pings`, `obs`, `playlists`, `obs-mixer`
//   `obs-scenes`, `obs-sources`, `obs-recording`, `obs-replay`, `obs-transition`, `obs-camera`
//   `media-queue`, `spotify-library`, `plex-queue`, `plex-playlists`, `media-favorites`

extension WidgetRegistryGroup {
    static let streamingWidgets = WidgetRegistryGroup(slice: .s10, entries: [
        // WidgetRegistration("type") { context in MyWidgetView(context: context) },
    ])
}
