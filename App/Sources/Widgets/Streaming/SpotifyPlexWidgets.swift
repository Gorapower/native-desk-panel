import DeskPanelKit
import SwiftUI

/// Spotify queue (`media-queue`) and Plex queue (`plex-queue`): what plays now and what comes next; tap an item to
/// play it. Spotify covers come from Spotify's image host; Plex sends none.
struct QueueWidget: View {
    enum Service { case spotify, plex }

    let context: WidgetContext
    let service: Service
    @State private var model: ServiceWidgetModel
    @State private var spotify: ServiceFeed<SpotifyState>?
    @State private var plex: ServiceFeed<PlexState>?

    init(context: WidgetContext, service: Service) {
        self.context = context
        self.service = service
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        switch service {
        case .spotify:
            _spotify = State(initialValue: ServiceFeed<SpotifyState>.for(context.connection, path: SpotifyRules.statePath, interval: { _ in 1 }))
        case .plex:
            _plex = State(initialValue: ServiceFeed<PlexState>.for(context.connection, path: PlexRules.statePath, interval: { _ in 1 }))
        }
    }

    private var covers: Bool { service == .spotify && (DeckOptions(context.options).bool("covers") ?? true) }

    var body: some View {
        Group {
            if let spotify {
                ServiceCard(title: ServiceTitle.of(context), symbol: "music.note.list", feed: spotify, model: model) { state in
                    if !state.connected {
                        DeckMessage(text: state.error ?? L("Connect Spotify in the computer's settings."), symbol: "music.note")
                    } else {
                        list(current: state.current.map { Row(id: $0.id, name: $0.name, artist: $0.artist, cover: $0.coverURL) },
                             playing: state.playing == true,
                             queue: state.queue.map { Row(id: $0.id, name: $0.name, artist: $0.artist, cover: $0.coverURL) },
                             note: nil) { row in
                            await model.deck(SpotifyCommand.playQueued(id: row.id).path, key: "play", slow: true)
                        }
                    }
                }
                .onAppear { model.feeds = [spotify] }
            } else if let plex {
                ServiceCard(title: ServiceTitle.of(context), symbol: "music.note.list", feed: plex, model: model) { state in
                    if !state.connected {
                        DeckMessage(text: state.error ?? L("Connect Plex in the computer's settings."), symbol: "music.note")
                    } else {
                        list(current: state.current.map { Row(id: $0.id, name: $0.name, artist: $0.artist, cover: nil) },
                             playing: state.playing,
                             queue: state.queue.map { Row(id: $0.id, name: $0.name, artist: $0.artist, cover: nil) },
                             note: state.error) { row in
                            await model.deck(PlexCommand.playQueued(id: row.id).path, key: "play", slow: true)
                        }
                    }
                }
                .onAppear { model.feeds = [plex] }
            }
        }
    }

    struct Row: Identifiable {
        let id: String
        let name: String
        let artist: String
        let cover: URL?
    }

    private func list(current: Row?, playing: Bool, queue: [Row], note: String?,
                      play: @escaping (Row) async -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if covers { CoverImage(url: current?.cover, size: 52) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(current == nil ? L("Nothing playing") : playing ? L("Now playing") : L("Paused"))
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                    Text(current?.name ?? "—").font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                    if let artist = current?.artist, !artist.isEmpty {
                        Text(artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if playing { Image(systemName: "waveform").foregroundStyle(Color.accentColor).symbolEffect(.variableColor.iterative) }
            }
            .accessibilityElement(children: .combine)
            Divider()
            if queue.isEmpty {
                DeckMessage(text: note ?? L("The queue is empty."), symbol: "list.bullet")
            } else {
                Text("Up next").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(queue) { row in
                            Button {
                                Task { await play(row) }
                            } label: {
                                TrackRow(name: row.name, detail: row.artist, cover: row.cover, showCover: covers, trailing: "play.fill")
                            }
                            .buttonStyle(.plain)
                            .disabled(model.isBusy("play"))
                            .accessibilityHint("Plays this on the computer")
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

/// Spotify favourites (`media-favorites`): the item playing now and Save to library.
struct SpotifySaveWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<SpotifyState>

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: ServiceFeed<SpotifyState>.for(context.connection, path: SpotifyRules.statePath, interval: { _ in 1 }))
    }

    var body: some View {
        ServiceCard(title: ServiceTitle.of(context), symbol: "heart", feed: feed, model: model) { state in
            if !state.connected {
                DeckMessage(text: state.error ?? L("Connect Spotify in the computer's settings."), symbol: "music.note")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        CoverImage(url: state.current?.coverURL, size: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(state.current?.name ?? L("Nothing playing")).font(.callout.weight(.semibold)).lineLimit(2)
                            if let artist = state.current?.artist, !artist.isEmpty {
                                Text(artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    Button {
                        Task { await model.deck(SpotifyCommand.saveCurrent.path, key: "save", done: L("Saved to your Spotify library."), slow: true) }
                    } label: {
                        Label("Save to library", systemImage: "heart.fill")
                    }
                    .buttonStyle(ServiceButtonStyle(tint: .green, prominent: true))
                    .frame(maxHeight: 48)
                    .disabled(state.current == nil || model.isBusy("save"))
                    .accessibilityIdentifier("spotify-save")
                }
            }
        }
        .onAppear { model.feeds = [feed] }
    }
}

/// Spotify library (`spotify-library`): playlists and liked songs, 50 a page with Load more; open a playlist to see
/// its tracks and play it, or tap a track to play it in its list. The phone sends back only the ids it was given.
struct SpotifyLibraryWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var library: SpotifyLibraryModel

    init(context: WidgetContext) {
        self.context = context
        let model = ServiceWidgetModel(connection: context.connection)
        _model = State(initialValue: model)
        _library = State(initialValue: SpotifyLibraryModel(client: model.client))
    }

    private var covers: Bool { DeckOptions(context.options).bool("covers") ?? true }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DeckTitle(title: ServiceTitle.of(context), symbol: "books.vertical")
            if let refused = library.refused {
                DeckMessage(text: refused, symbol: "lock")
            } else if case let .playlist(id, name) = library.view {
                HStack(spacing: 6) {
                    Button {
                        library.show(library.tab)
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                    }
                    .buttonStyle(ServiceButtonStyle())
                    .frame(maxWidth: 110, maxHeight: 34)
                    .accessibilityIdentifier("spotify-library-back")
                    Button {
                        Task { await model.deck(SpotifyCommand.playPlaylist(id: id).path, key: "play", slow: true) }
                    } label: {
                        Label("Play playlist", systemImage: "play.fill")
                    }
                    .buttonStyle(ServiceButtonStyle(tint: .green, prominent: true))
                    .frame(maxHeight: 34)
                    .disabled(model.isBusy("play"))
                    .accessibilityIdentifier("spotify-play-playlist")
                }
                Text(name).font(.callout.weight(.semibold)).lineLimit(1)
            } else {
                Picker("Library", selection: Binding(get: { library.tab }, set: { library.show($0) })) {
                    Text("Playlists").tag(SpotifyLibraryView.playlists)
                    Text("Liked songs").tag(SpotifyLibraryView.liked)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("spotify-library-tabs")
            }
            if library.refused == nil {
                listView
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            ServiceStatusLine(model: model)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onScreenChange { library.setOnScreen($0) }
        .onDisappear { library.setOnScreen(false) }
    }

    @ViewBuilder private var listView: some View {
        let list = library.current
        if list.items.isEmpty, let problem = list.problem {
            DeckMessage(text: problem, symbol: list.needsReconnect ? "person.crop.circle.badge.exclamationmark" : "exclamationmark.circle")
        } else if list.items.isEmpty, library.loading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if list.items.isEmpty {
            VStack(spacing: 6) {
                DeckMessage(text: list.note ?? (library.view == .playlists ? L("No playlists.") : L("No songs.")), symbol: "music.note.list")
                // the agent drops unplayable items after paging, so an empty page can have more after it
                if list.nextPage != nil { loadMore }
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if let note = list.note { Text(note).font(.caption).foregroundStyle(.secondary) }
                    ForEach(list.items) { item in
                        Button {
                            tap(item)
                        } label: {
                            TrackRow(name: item.name, detail: item.artist, cover: item.coverURL, showCover: covers,
                                     trailing: library.view == .playlists ? "chevron.right" : "play.fill")
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isBusy("play"))
                    }
                    if list.nextPage != nil { loadMore }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var loadMore: some View {
        Button {
            Task { await library.loadMore() }
        } label: {
            if library.loading { ProgressView() } else { Text("Load more") }
        }
        .buttonStyle(ServiceButtonStyle())
        .frame(height: 36)
        .disabled(library.loading)
        .accessibilityIdentifier("spotify-load-more")
    }

    private func tap(_ item: SpotifyItem) {
        switch library.view {
        case .playlists:
            library.show(.playlist(id: item.id, name: item.name))
        case .liked:
            Task { await model.deck(SpotifyCommand.playTrack(id: item.id, playlist: nil).path, key: "play", slow: true) }
        case let .playlist(id, _):
            Task { await model.deck(SpotifyCommand.playTrack(id: item.id, playlist: id).path, key: "play", slow: true) }
        }
    }
}

/// The library widget's lists and reading schedule (one per widget; every read goes to its own host).
@MainActor
@Observable
final class SpotifyLibraryModel {
    private(set) var view: SpotifyLibraryView = .playlists
    /// The tab to go back to from a playlist.
    private(set) var tab: SpotifyLibraryView = .playlists
    private(set) var lists: [SpotifyLibraryView: SpotifyLibraryList] = [:]
    private(set) var loading = false
    /// Set while the computer refuses this phone's library reads (403): no list or play control is shown.
    private(set) var refused: String?
    @ObservationIgnored private let client: ServiceClient
    @ObservationIgnored private var schedule: Task<Void, Never>?
    @ObservationIgnored private var onScreen = false
    @ObservationIgnored private var networkError = false
    /// Bumped when the shown list changes or reads restart: an answer to an older read is dropped.
    @ObservationIgnored private var generation = 0

    init(client: ServiceClient) { self.client = client }

    var current: SpotifyLibraryList { lists[view] ?? SpotifyLibraryList(view: view) }

    func show(_ view: SpotifyLibraryView) {
        if view == .playlists || view == .liked { tab = view }
        self.view = view
        if case .playlist = view { lists[view] = nil }
        restart()
    }

    func setOnScreen(_ onScreen: Bool) {
        guard onScreen != self.onScreen else { return }
        self.onScreen = onScreen
        onScreen ? restart() : stop()
    }

    func loadMore() async {
        guard !loading, let page = current.nextPage else { return }
        loading = true
        let started = generation
        await read(view, page: page, generation: started)
        if started == generation { loading = false }
    }

    private func stop() {
        schedule?.cancel()
        schedule = nil
        generation += 1
        loading = false
    }

    /// Reads the shown list now (all pages already loaded), then again after the agent's suggested wait.
    private func restart() {
        stop()
        guard onScreen else { return }
        let view = view
        let generation = generation
        schedule = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.view == view else { return }
                // one read at a time: a refresh waits for Load more and holds it off until every page is read again
                while self.loading {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    guard !Task.isCancelled else { return }
                }
                self.loading = true
                let pages = max(1, self.lists[view]?.pages ?? 1)
                for page in 0..<pages {
                    await self.read(view, page: page, generation: generation)
                    guard !Task.isCancelled, self.lists[view]?.problem == nil else { break }
                }
                guard !Task.isCancelled, generation == self.generation else { return }
                self.loading = false
                let wait = SpotifyRules.retryDelay(self.lists[view] ?? SpotifyLibraryList(view: view), networkError: self.networkError)
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
    }

    /// One page read; the caller holds `loading` for the whole operation.
    private func read(_ view: SpotifyLibraryView, page: Int, generation: Int) async {
        let result: Result<SpotifyLibraryPage, ServiceError>
        do {
            result = .success(try await client.read(view.path(page: page), as: SpotifyLibraryPage.self))
        } catch let error as ServiceError {
            result = .failure(error)
        } catch {
            result = .failure(.unknownOutcome)
        }
        // a read for a list no longer shown, or from before a restart, changes nothing
        guard generation == self.generation, view == self.view else { return }
        var list = lists[view] ?? SpotifyLibraryList(view: view)
        switch result {
        case let .success(answer):
            networkError = false
            refused = nil
            list.apply(answer, page: page)
        case let .failure(error) where error == .notAllowed:
            // the computer refused this phone: drop the rows so nothing offers to play
            networkError = true
            refused = error.message
            list = SpotifyLibraryList(view: view)
            list.failed(error.message)
        case let .failure(error):
            networkError = true
            list.failed(error.message)
        }
        lists[view] = list
    }
}
