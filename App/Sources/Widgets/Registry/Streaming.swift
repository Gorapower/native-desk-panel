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
        WidgetRegistration("discord") { context in DiscordWidget(context: context) },
        WidgetRegistration("discord-bar", bare: true) { context in DiscordBarWidget(context: context) }, // empty outside a call
        WidgetRegistration("discord-chat") { context in DiscordQuickChatWidget(context: context) },
        WidgetRegistration("discord-pings") { context in DiscordPingsWidget(context: context) },
        WidgetRegistration("obs") { context in ObsStudioWidget(context: context) },
        WidgetRegistration("obs-mixer") { context in ObsDeckWidget(context: context, kind: .mixer) },
        WidgetRegistration("obs-scenes") { context in ObsDeckWidget(context: context, kind: .scenes) },
        WidgetRegistration("obs-sources") { context in ObsDeckWidget(context: context, kind: .sources) },
        WidgetRegistration("obs-recording") { context in ObsDeckWidget(context: context, kind: .recording) },
        WidgetRegistration("obs-replay") { context in ObsDeckWidget(context: context, kind: .replay) },
        WidgetRegistration("obs-transition") { context in ObsDeckWidget(context: context, kind: .transition) },
        WidgetRegistration("obs-camera") { context in ObsDeckWidget(context: context, kind: .camera) },
        WidgetRegistration("media-queue") { context in QueueWidget(context: context, service: .spotify) },
        WidgetRegistration("plex-queue") { context in QueueWidget(context: context, service: .plex) },
        WidgetRegistration("spotify-library") { context in SpotifyLibraryWidget(context: context) },
        WidgetRegistration("media-favorites") { context in SpotifySaveWidget(context: context) },
        // the computer's Spotify and Plex playlist controls, through S6's action group (`/api/controls/command/action`)
        WidgetRegistration("playlists") { context in
            ActionGroupDeckWidget(context: context, kinds: PlaylistWidgets.kinds["playlists"] ?? [])
        },
        WidgetRegistration("plex-playlists") { context in
            ActionGroupDeckWidget(context: context, kinds: PlaylistWidgets.kinds["plex-playlists"] ?? [])
        },
    ])
}
