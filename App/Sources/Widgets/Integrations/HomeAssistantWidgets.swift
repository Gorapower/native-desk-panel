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
                ServiceCard(title: title, symbol: "house.fill", tint: .orange, namesItself: true, feed: first, model: model,
                            also: Array(feeds.dropFirst())) { _ in
                    content
                }
            } else {
                ControlCard(title: title, symbol: "house.fill", tint: .orange) {
                    WidgetMessage(text: HAOptions.empty, symbol: "house")
                }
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
                VStack(alignment: .leading, spacing: 6) {
                    // High enough for the name and the state, which is all a sensor has to say.
                    ControlGrid(items: options.tiles(states), minWidth: 88, minHeight: 60) { tile in
                        HATile(item: tile.item, entity: tile.entity, busy: model.isBusy(tile.item.id)) {
                            Task { await toggle(tile.item.id) }
                        }
                    }
                    if let error = states.error { ControlNote(text: error, isWarning: true) }
                }
            }
        } else {
            WidgetMessage(text: L("Loading…"), isLoading: true)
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

    private var switchable: Bool { HAOptions.canSwitch(item, entity) }

    var body: some View {
        let name = item.name ?? entity.name
        let tile = ControlTile(title: item.showName ? name : entity.stateText, detail: item.showName ? entity.stateText : "",
                               symbol: item.showIcon ? entity.symbol : nil, state: entity.isOn ? .on : .off, isBusy: busy)
        Group {
            if switchable {
                Button(action: toggle) { tile }
                    .buttonStyle(PressedStyle())
                    .disabled(busy)
            } else {
                tile
            }
        }
        .opacity(entity.isUnavailable ? 0.45 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(name), \(entity.stateText)"))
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
            Group {
                if dashboard.bases.isEmpty {
                    WidgetMessage(text: HADashboard.noAddress, symbol: "house")
                } else if loaded == nil {
                    if unreachable {
                        WidgetMessage(text: HADashboard.noAnswer, symbol: "wifi.exclamationmark")
                    } else {
                        WidgetMessage(text: L("Loading…"), isLoading: true)
                    }
                }
            }
            .widgetInsets()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
