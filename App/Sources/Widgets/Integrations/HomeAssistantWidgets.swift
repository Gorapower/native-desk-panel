import DeskPanelKit
import SwiftUI
import WebKit

/// Home Assistant (`ha`): a grid of entity tiles read through the computer (which holds the token). A tile the widget
/// allows to switch toggles it with one tap (`POST /api/ha/toggle/{id}`, sent once to this widget's host).
struct HomeAssistantWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
    }

    /// One shared feed per batch of ids; follows the widget's options when the computer changes them.
    private var feeds: [ServiceFeed<HAStates>] {
        options.paths.map { ServiceFeed<HAStates>.for(context.connection, path: $0, interval: { _ in HAOptions.interval }) }
    }

    private var options: HAOptions { HAOptions(context.options) }
    private var title: String { context.options["title"]?.stringValue ?? L("Home") }

    var body: some View {
        Group {
            if let first = feeds.first {
                IntegrationCard(title: title, symbol: "house", feed: first, model: model, also: Array(feeds.dropFirst())) { _ in
                    content
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    if !title.isEmpty { WidgetHeader(title: title, symbol: "house") }
                    WidgetMessage(text: HAOptions.empty, symbol: "house")
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .onAppear { model.feeds = feeds }
        .onChange(of: options.paths) { _, _ in model.feeds = feeds }
    }

    @ViewBuilder
    private var content: some View {
        if let states = HAMerge.merge(feeds.compactMap(\.value)) {
            if !states.configured {
                WidgetMessage(text: states.error ?? L("Set up Home Assistant in the computer’s settings."), symbol: "house")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 6)], spacing: 6) {
                            ForEach(options.tiles(states)) { tile in
                                HATile(item: tile.item, entity: tile.entity, busy: model.isBusy(tile.item.id)) {
                                    Task { await toggle(tile.item.id) }
                                }
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    if let error = states.error {
                        Label(error, systemImage: "exclamationmark.triangle").font(.caption2).foregroundStyle(.orange).lineLimit(2)
                    }
                }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func toggle(_ id: String) async {
        await model.perform(id) { client in try await client.action(HAOptions.togglePath(id)) }
    }
}

private struct HATile: View {
    let item: HAItem
    let entity: HAEntity
    let busy: Bool
    let toggle: () -> Void
    @Environment(\.panelLook) private var look

    private var switchable: Bool { HAOptions.canSwitch(item, entity) }

    private var face: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if item.showIcon {
                    Image(systemName: entity.symbol)
                        .font(.title3)
                        .foregroundStyle(entity.isOn ? look.accentColor : Color.secondary)
                        .symbolRenderingMode(.hierarchical)
                }
                Spacer(minLength: 0)
                if busy { ProgressView().controlSize(.small) }
            }
            Spacer(minLength: 0)
            if item.showName {
                Text(item.name ?? entity.name).font(.caption.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
            }
            Text(entity.stateText).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(entity.isOn ? look.accentColor.opacity(0.18) : Color(.tertiarySystemFill))
        )
        .opacity(entity.isUnavailable ? 0.45 : 1)
        .contentShape(Rectangle())
    }

    var body: some View {
        Group {
            if switchable {
                Button(action: toggle) { face }
                    .buttonStyle(.plain)
                    .disabled(busy)
            } else {
                face
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(item.name ?? entity.name), \(entity.stateText)"))
        .accessibilityHint(switchable ? L("Switches it on the computer’s Home Assistant") : "")
        .accessibilityIdentifier("ha-tile-\(entity.id)")
    }
}

/// Home Assistant dashboard (`hadash`): the phone loads Home Assistant itself in a web view, from the address the
/// computer gives this phone (`config.homeAssistant`) or the widget's own. Sign-in is Home Assistant's own; the
/// computer's token never reaches the phone. Checks the address every minute (15 s while it does not answer).
struct HomeAssistantDashboardWidget: View {
    let context: WidgetContext
    @State private var loaded: URL?
    @State private var base: URL?
    @State private var unreachable = false
    @State private var onScreen = false
    @Environment(\.scenePhase) private var scenePhase

    private var dashboard: HADashboard {
        HADashboard(options: context.options, config: context.session.config?.config)
    }

    var body: some View {
        ZStack {
            if let loaded {
                DashboardWebView(url: loaded)
            }
            if dashboard.bases.isEmpty {
                WidgetMessage(text: HADashboard.noAddress, symbol: "house")
            } else if loaded == nil {
                if unreachable {
                    WidgetMessage(text: HADashboard.noAnswer, symbol: "wifi.exclamationmark")
                } else {
                    ProgressView()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onScreenChange { onScreen = $0 }
        .task(id: [onScreen, scenePhase == .active].description + dashboard.bases.description + dashboard.path) {
            await watch()
        }
        .accessibilityIdentifier("hadash")
    }

    /// Tries the address in use first, then the others; loads the page when one answers and it changed.
    private func watch() async {
        let dashboard = dashboard
        if let current = base, !dashboard.bases.contains(current) {
            // the address changed on the computer or in the widget: forget the old server and its page
            base = nil
            loaded = nil
        }
        if dashboard.bases.isEmpty { loaded = nil }
        guard onScreen, scenePhase == .active, !dashboard.bases.isEmpty else { return }
        while !Task.isCancelled {
            let order = (base.map { [$0] } ?? []) + dashboard.bases.filter { $0 != base }
            var answered: URL?
            for candidate in order where !Task.isCancelled {
                if await Self.reachable(dashboard.probe(on: candidate)) {
                    answered = candidate
                    break
                }
            }
            guard !Task.isCancelled else { return }
            if let answered {
                unreachable = false
                let url = dashboard.url(on: answered)
                if loaded == nil || answered != base || loaded != url { loaded = url }
                base = answered
            } else {
                unreachable = true
            }
            try? await Task.sleep(nanoseconds: UInt64((answered == nil ? 15 : 60) * 1_000_000_000))
        }
    }

    private static func reachable(_ url: URL?) async -> Bool {
        guard let url else { return false }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "GET"
        do {
            _ = try await URLSession.shared.data(for: request)
            return true
        } catch {
            return false
        }
    }
}

/// Home Assistant in a web view, keeping its own sign-in (default data store).
private struct DashboardWebView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        if view.url?.absoluteString != url.absoluteString, !view.isLoading, context.coordinator.last != url {
            context.coordinator.last = url
            view.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(last: url) }

    final class Coordinator {
        var last: URL
        init(last: URL) { self.last = last }
    }
}
