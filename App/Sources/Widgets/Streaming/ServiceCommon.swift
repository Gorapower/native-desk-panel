import DeskPanelKit
import SwiftUI
import UIKit

/// Something a widget watches while it is on screen (an integration feed).
@MainActor
protocol ServiceWatchable: AnyObject {
    func watch() -> UUID
    func unwatch(_ token: UUID)
    func refresh(after delay: TimeInterval)
}

extension ServiceFeed: ServiceWatchable {}

/// One integration widget's commands and status line. Everything goes to `client`, bound to the widget's own host;
/// each command is sent once. After a command the watched feeds are read again.
@MainActor
@Observable
final class ServiceWidgetModel {
    let client: ServiceClient
    let connection: HostConnection
    private(set) var status: String?
    private(set) var statusIsError = false
    private(set) var busy: Set<String> = []
    @ObservationIgnored var feeds: [ServiceWatchable] = []
    @ObservationIgnored private var statusTask: Task<Void, Never>?

    init(connection: HostConnection) {
        self.connection = connection
        client = ServiceClient(host: connection)
    }

    func isBusy(_ key: String) -> Bool { busy.contains(key) }

    var controlStatus: ControlStatus? { status.map { ControlStatus(text: $0, isError: statusIsError, id: "service-status") } }

    /// Runs one command. `describe` turns a refusal into the sentence shown (Discord's share and sound codes).
    func perform(_ key: String, done: String? = nil, describe: ((ServiceError) -> String)? = nil,
                 _ operation: @escaping (ServiceClient) async throws -> Void) async {
        guard !busy.contains(key) else { return }
        busy.insert(key)
        defer { busy.remove(key) }
        DeckHaptics.tap()
        do {
            try await operation(client)
            if let done { show(done) }
        } catch let error as ServiceError {
            show(describe?(error) ?? error.message, error: true)
            DeckHaptics.failure()
        } catch {
            show(ServiceError.unknownOutcome.message, error: true)
        }
        for feed in feeds { feed.refresh(after: 0.6) }
    }

    /// A `/api/controls/…` command (`{ok, error}`).
    func deck(_ path: String, key: String, done: String? = nil, slow: Bool = false) async {
        await perform(key, done: done) { try await $0.deckAction(path, slow: slow) }
    }

    /// A `/api/obs` or `/api/discord` command (400 `{error}` when refused).
    func action(_ path: String, key: String, done: String? = nil, describe: ((ServiceError) -> String)? = nil) async {
        await perform(key, done: done, describe: describe) { try await $0.action(path) }
    }

    func show(_ text: String, error: Bool = false, for seconds: Double = 4) {
        status = text
        statusIsError = error
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.status = nil
        }
    }
}

/// Watches feeds while the view is on screen and the app is in front (like the deck widgets).
struct ServiceWatch: ViewModifier {
    let feeds: [ServiceWatchable]
    @Environment(\.scenePhase) private var scenePhase
    @State private var tokens: [UUID] = []
    @State private var watched: [ServiceWatchable] = []
    @State private var onScreen = false

    func body(content: Content) -> some View {
        content
            .onScreenChange { onScreen in
                self.onScreen = onScreen
                onScreen ? start() : stop()
            }
            .onDisappear(perform: stop)
            .onChange(of: scenePhase) { _, phase in phase == .active ? start() : stop() }
            .onChange(of: feeds.map { ObjectIdentifier($0) }) { _, _ in
                stop()
                start()
            }
    }

    private func start() {
        guard tokens.isEmpty, scenePhase == .active, onScreen else { return }
        watched = feeds
        tokens = feeds.map { $0.watch() }
    }

    private func stop() {
        for (feed, token) in zip(watched, tokens) { feed.unwatch(token) }
        tokens = []
        watched = []
    }
}

extension View {
    func watching(_ feeds: [ServiceWatchable]) -> some View { modifier(ServiceWatch(feeds: feeds)) }
}

/// The frame of an integration widget: its title, the feed's value (or why there is none), and the answer to the last
/// command.
struct ServiceCard<Value: Decodable & Sendable, Accessory: View, Content: View>: View {
    let title: String
    let symbol: String
    var tint: Color = .secondary
    /// See `ControlCard.namesItself`.
    var namesItself = false
    /// See `ControlCard.keepsAccessory`.
    var keepsAccessory = false
    /// A quiet word at the end of the header: a count, when it was read.
    var note: (Value) -> String = { _ in "" }
    let feed: ServiceFeed<Value>
    var model: ServiceWidgetModel?
    var also: [ServiceWatchable] = []
    /// Shown while the feed has no value: what the widget can show without the computer's answer.
    var fallback: Value?
    @ViewBuilder var accessory: (Value) -> Accessory
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        let value = feed.lastError == .notAllowed ? nil : feed.value ?? fallback
        ControlCard(title: title, symbol: symbol, tint: tint, note: value.map(note) ?? "", namesItself: namesItself,
                    keepsAccessory: keepsAccessory, staleReason: value == nil || feed.value == nil ? nil : feed.lastError?.message, status: model?.controlStatus) {
            if let value { accessory(value) }
        } content: {
            FeedContent(feed: feed, fallback: fallback, content: content)
        }
        .watching([feed] + also)
    }
}

extension ServiceCard where Accessory == EmptyView {
    init(title: String, symbol: String, tint: Color = .secondary, namesItself: Bool = false, note: @escaping (Value) -> String = { _ in "" },
         feed: ServiceFeed<Value>, model: ServiceWidgetModel? = nil, also: [ServiceWatchable] = [], fallback: Value? = nil,
         @ViewBuilder content: @escaping (Value) -> Content) {
        self.init(title: title, symbol: symbol, tint: tint, namesItself: namesItself, note: note, feed: feed, model: model, also: also,
                  fallback: fallback, accessory: { _ in EmptyView() }, content: content)
    }
}

/// What a feed has: its value, why there is none, or that it is still loading. Does not watch the feed.
struct FeedContent<Value: Decodable & Sendable, Content: View>: View {
    let feed: ServiceFeed<Value>
    var fallback: Value?
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        if let value = feed.value ?? fallback, feed.lastError != .notAllowed {
            content(value)
        } else if let error = feed.lastError {
            WidgetMessage(text: error.message, symbol: error == .notAllowed ? "lock.fill" : "wifi.exclamationmark")
        } else {
            WidgetMessage(text: L("Loading…"), isLoading: true)
        }
    }
}

/// The answer to the last command as a line, where no card floats it (a sheet).
struct ServiceStatusLine: View {
    let model: ServiceWidgetModel?

    var body: some View {
        if let model, let status = model.status {
            Label {
                Text(status).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
            } icon: {
                Image(systemName: model.statusIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(model.statusIsError ? .red : .green)
            }
            .font(.caption)
            .accessibilityIdentifier("service-status")
            .transition(.opacity)
        }
    }
}

/// The widget's title: its `title` option, or the catalog name.
enum ServiceTitle {
    static func of(_ context: WidgetContext) -> String {
        DeckOptions(context.options).title ?? context.catalogEntry?.name ?? context.widget.type
    }
}

/// A picture read from the host (`/api/discord/img`), kept per host and path while the app runs.
@MainActor
@Observable
final class AgentImageCache {
    private var images: [String: UIImage] = [:]
    @ObservationIgnored private var loading: Set<String> = []
    @ObservationIgnored private var failed: Set<String> = []
    @ObservationIgnored let client: ServiceClient

    private init(client: ServiceClient) { self.client = client }

    private static var caches: [HostID: AgentImageCache] = [:]

    static func of(_ connection: HostConnection) -> AgentImageCache {
        if let cache = caches[connection.id], cache.client.deck.host === connection { return cache }
        let cache = AgentImageCache(client: ServiceClient(host: connection))
        caches[connection.id] = cache
        return cache
    }

    func image(_ path: String) -> UIImage? {
        if let image = images[path] { return image }
        if !loading.contains(path), !failed.contains(path), images.count < 300 {
            loading.insert(path)
            Task {
                let data = await client.image(path)
                loading.remove(path)
                if let data, let image = UIImage(data: data) { images[path] = image } else { failed.insert(path) }
            }
        }
        return nil
    }
}

/// A round avatar: the picture when the host has it, else initials.
struct InitialsAvatar: View {
    let name: String
    var image: UIImage?
    var size: CGFloat = 28
    var ring: Color?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Circle().fill(Self.tint(name).gradient)
                Text(Self.initials(name)).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay { if let ring { Circle().strokeBorder(ring, lineWidth: 2.5) } }
        .accessibilityHidden(true)
    }

    static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" }).prefix(2)
        let text = words.compactMap(\.first).map(String.init).joined()
        return text.isEmpty ? "?" : text.uppercased()
    }

    static func tint(_ name: String) -> Color {
        let palette: [Color] = [.indigo, .teal, .orange, .pink, .purple, .blue, .green, .brown]
        let sum = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
        return palette[sum % palette.count]
    }
}

/// A square cover from Spotify's image host, or a note symbol.
struct CoverImage: View {
    let url: URL?
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { placeholder }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        ZStack {
            Color(.tertiarySystemFill)
            Image(systemName: "music.note").foregroundStyle(.secondary)
        }
    }
}

/// A row of a track list: cover, name and artist; tap to play.
struct TrackRow: View {
    let name: String
    let detail: String
    var cover: URL?
    var showCover = false
    var current = false
    var trailing: String?
    @Environment(\.panelLook) private var look
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 38

    var body: some View {
        HStack(spacing: 10) {
            if showCover { CoverImage(url: cover, size: 38) }
            VStack(alignment: .leading, spacing: 1) {
                Text(name.isEmpty ? L("Untitled") : name)
                    .font(.subheadline.weight(current ? .semibold : .regular))
                    .foregroundStyle(current ? AnyShapeStyle(look.accentColor) : AnyShapeStyle(.primary))
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let trailing { Image(systemName: trailing).font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
        }
        .frame(minHeight: height)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
