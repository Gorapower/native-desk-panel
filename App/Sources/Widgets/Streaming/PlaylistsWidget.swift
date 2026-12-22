import DeskPanelKit
import SwiftUI

/// Spotify `playlists` and `plex-playlists`: the computer's playlist controls from the deck state (S6's action
/// items, narrowed by the widget's `ids`), each sent once with `POST /api/controls/command/action`. A Spotify or Plex
/// play waits for the player before the agent answers, so these wait up to `ServiceClient.timeout`.
struct PlaylistsWidget: View {
    let context: WidgetContext
    let kinds: [String]
    @State private var deck: DeckWidgetModel
    @State private var service: ServiceWidgetModel
    @State private var busy: Set<String> = []

    init(context: WidgetContext, kinds: [String]) {
        self.context = context
        self.kinds = kinds
        _deck = State(initialValue: DeckWidgetModel(connection: context.connection))
        _service = State(initialValue: ServiceWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: deck, symbol: "music.note.list", tint: tint) { snapshot in
            let items = DeckRules.actionItems(type: context.widget.type, kinds: kinds, snapshot: snapshot,
                                              options: DeckOptions(context.options))
            if items.isEmpty {
                WidgetMessage(text: L("Assign controls in the computer's Control Deck settings."), symbol: "music.note.list")
            } else {
                ControlGrid(items: items) { item in
                    ControlButton(title: item.name, detail: ActionGroupDeckWidget.stateText(item), symbol: "play.fill", tint: tint,
                                  isBusy: busy.contains(item.id)) {
                        Task { await play(item) }
                    }
                    .disabled(!item.available)
                    .accessibilityIdentifier("deck-action-\(item.id)")
                }
            }
        }
    }

    private var tint: Color { context.widget.type == "plex-playlists" ? .orange : .green }

    private func play(_ item: DeckItem) async {
        guard !busy.contains(item.id) else { return }
        busy.insert(item.id)
        defer { busy.remove(item.id) }
        let path = DeckRules.actionCommand(type: context.widget.type, item: item).path
        DeckHaptics.tap()
        do {
            try await service.client.deckAction(path, slow: true)
            deck.show(L("Started \(item.name)."))  // replaces an earlier error
        } catch let error as ServiceError {
            deck.show(error.message, error: true)
            DeckHaptics.failure()
        } catch {
            deck.show(ServiceError.unknownOutcome.message, error: true)
        }
        deck.feed.refresh()
    }
}
