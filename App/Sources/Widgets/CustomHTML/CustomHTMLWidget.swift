import DeskPanelKit
import SwiftUI
import UIKit
import WebKit

/// Custom HTML (`html`): the one widget drawn by a web view. Either a web page by address (a plain page in a web view of
/// its own: no bridge, nothing from the panel), or the user's own HTML in an opaque-origin sandboxed frame that gets
/// this host's data through `window.phonebox` and may ask for three things: run one of this host's configured
/// shortcuts, show a page, note a touch. Both kinds keep nothing (a non-persistent data store), never see the agent's
/// address or key, cannot open windows, other apps or files, and cannot move the panel away.
struct CustomHTMLWidget: View {
    let context: WidgetContext
    @Environment(\.panelNavigation) private var navigation
    @Environment(\.panelLook) private var look
    @State private var problem: String?
    @State private var problemTask: Task<Void, Never>?

    var body: some View {
        let options = CustomHTMLOptions(options: context.options)
        let frame = content(options)
            .overlay(alignment: .bottom) {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.circle.fill")
                        .font(.footnote).foregroundStyle(look.text).lineLimit(2)
                        .symbolRenderingMode(.multicolor)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .floatingSurface(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(8)
                        .accessibilityIdentifier("html-problem")
                }
            }
            .accessibilityIdentifier("web-html")
        if options.transparent {
            frame
        } else {
            frame.widgetCard()
        }
    }

    @ViewBuilder
    private func content(_ options: CustomHTMLOptions) -> some View {
        switch options.content {
        case let .page(url):
            CustomHTMLView(mode: .page(url), connection: context.connection, payloads: [:], route: route, problem: show)
                .id(url.absoluteString)
        case let .html(html) where html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            WidgetMessage(text: L("Custom HTML"), symbol: "chevron.left.forwardslash.chevron.right").widgetInsets()
        case let .html(html):
            let weather = context.weatherFeed
            CustomHTMLView(mode: .html(html), connection: context.connection,
                           payloads: payloads(weather: weather.value), route: route, problem: show)
                .id(html)
                .watching([weather])
                .refreshesWeather(context)
        }
    }

    /// What the page can follow, as JSON text by kind. Read here so the view updates when the host's data does.
    private func payloads(weather: WeatherReport?) -> [String: String] {
        var all: [String: String] = [:]
        for kind in CustomHTMLDocument.kinds {
            all[kind] = HTMLBridgeData.payload(kind: kind, session: context.session, weather: weather)
        }
        return all
    }

    /// Where the page's `goto` and touches go: this panel, and only while it shows this widget's page.
    private var route: CustomHTMLRoute {
        let layout = context.session.layout
        let pageIndex = layout?.pages.firstIndex { $0.id == context.page.id }
        return CustomHTMLRoute(
            goto: { [navigation] reference in
                guard let index = layout?.index(ofPage: reference) else { return }
                navigation.go(index)
            },
            touch: { [navigation] in
                guard let pageIndex, navigation.current == pageIndex else { return }
                navigation.go(pageIndex) // a tap on the page shown: counts as a touch, moves nothing
            })
    }

    private func show(_ text: String) {
        problem = text
        problemTask?.cancel()
        problemTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            problem = nil
        }
    }
}

struct CustomHTMLRoute {
    let goto: (String) -> Void
    let touch: () -> Void
}

/// The web view of one Custom HTML widget.
private struct CustomHTMLView: UIViewRepresentable {
    enum Mode {
        case page(URL)
        case html(String)
    }

    let mode: Mode
    let connection: HostConnection
    let payloads: [String: String]
    let route: CustomHTMLRoute
    let problem: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        coordinator.route = route
        coordinator.problem = problem
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.allowsInlineMediaPlayback = true
        configuration.dataDetectorTypes = []
        if case .html = mode {
            let world = WKContentWorld.world(name: CustomHTMLDocument.worldName)
            let relay = WKUserScript(source: CustomHTMLDocument.relayScript(nonce: coordinator.nonce), injectionTime: .atDocumentStart,
                                     forMainFrameOnly: true, in: world)
            configuration.userContentController.addUserScript(relay)
            configuration.userContentController.add(WeakMessageHandler(coordinator), contentWorld: world,
                                                    name: CustomHTMLDocument.handlerName)
            coordinator.world = world
            let connection = connection
            coordinator.bridge = HTMLBridge(
                host: connection,
                allowList: { HTMLBridge.allowList(config: connection.session.config?.config) },
                goto: { [weak coordinator] page in coordinator?.route?.goto(page) },
                touch: { [weak coordinator] in coordinator?.route?.touch() })
            coordinator.bridge?.onProblem = { [weak coordinator] text in coordinator?.problem?(text) }
        }
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.addGestureRecognizer(TouchEndObserver { [weak coordinator] in coordinator?.touchEnded() })
        coordinator.observeKeyboard()
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        webView.allowsLinkPreview = false
        webView.allowsBackForwardNavigationGestures = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        coordinator.webView = webView
        coordinator.payloads = payloads
        switch mode {
        case let .page(url):
            coordinator.mode = .page
            webView.loadHTMLString(CustomHTMLDocument.pageWrapper(url: url), baseURL: nil)
        case let .html(html):
            coordinator.mode = .html
            webView.scrollView.isScrollEnabled = false
            webView.scrollView.bounces = false
            webView.loadHTMLString(CustomHTMLDocument.wrapper(html: html, nonce: coordinator.nonce), baseURL: nil)
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.route = route
        coordinator.problem = problem
        coordinator.payloads = payloads
        coordinator.deliverChanged()
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        if let world = coordinator.world {
            webView.configuration.userContentController.removeScriptMessageHandler(forName: CustomHTMLDocument.handlerName,
                                                                                   contentWorld: world)
        }
        coordinator.webView = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var mode: HTMLNavigationPolicy.Mode = .html
        var world: WKContentWorld?
        var bridge: HTMLBridge?
        var route: CustomHTMLRoute?
        var problem: ((String) -> Void)?
        var payloads: [String: String] = [:]
        private var delivered: [String: String] = [:]
        private var loaded = false
        /// This web view's page nonce: only the page's own prelude knows it.
        let nonce = CustomHTMLDocument.makeNonce()
        private var initial = true
        private var keyboardShown = false
        private var keyboardObservers: [NSObjectProtocol] = []

        deinit { keyboardObservers.forEach(NotificationCenter.default.removeObserver) }

        // MARK: Focus
        //
        // A web view that keeps the first responder after a tap makes UIKit loop forever when the pager later removes its
        // page (a dot, the overview, a rule, the idle return): UIKit's resign walks the responder chain without end and the
        // panel freezes. So the web view gives the first responder back as soon as a touch in it ends, except while it
        // shows the keyboard (a text field in the page); then it gives it back when the keyboard goes away.

        func observeKeyboard() {
            let center = NotificationCenter.default
            keyboardObservers = [
                center.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.keyboardShown = true }
                },
                center.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.keyboardShown = false
                        self?.releaseFocus()
                    }
                },
            ]
        }

        func touchEnded() {
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.keyboardShown else { return }
                self.releaseFocus()
            }
        }

        /// Hands the first responder back if this web view (or a view inside it) has it.
        func releaseFocus() {
            guard let webView, let responder = Self.firstResponder(in: webView) else { return }
            responder.resignFirstResponder()
        }

        private static func firstResponder(in view: UIView) -> UIView? {
            if view.isFirstResponder { return view }
            for subview in view.subviews {
                if let found = firstResponder(in: subview) { return found }
            }
            return nil
        }

        /// Sends each kind whose data changed since it was last sent (all of them once the page has loaded).
        func deliverChanged() {
            guard loaded, let webView, let world else { return }
            for kind in CustomHTMLDocument.kinds {
                guard let value = payloads[kind], delivered[kind] != value else { continue }
                delivered[kind] = value
                webView.callAsyncJavaScript(CustomHTMLDocument.deliverScript, arguments: ["kind": kind, "value": value],
                                            in: nil, in: world) { _ in }
            }
        }

        // MARK: Messages from the page (through the isolated relay only)

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.world.name == CustomHTMLDocument.worldName, let bridge,
                  let text = message.body as? String, let request = HTMLBridgeMessage(json: text) else { return }
            switch request {
            case .ready:
                // the relay holds this load's channel: everything the page can follow goes now (once a load)
                guard !loaded else { return }
                loaded = true
                delivered = [:]
                deliverChanged()
            case .goto:
                releaseFocus()
                bridge.handle(request)
            default:
                bridge.handle(request)
            }
        }

        // MARK: Navigation

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            // no target frame: a new window, which the panel never opens
            guard let target = action.targetFrame else { return .cancel }
            let allowed = HTMLNavigationPolicy.allows(action.request.url, mode: mode, mainFrame: target.isMainFrame,
                                                      initial: initial, targetDocument: target.request.url)
            if allowed, target.isMainFrame { initial = false }
            return allowed ? .allow : .cancel
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            nil
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            loaded = false
            initial = true
            webView.reload()
        }
    }
}

/// Reports the end of every touch on the web view without taking it from the page.
private final class TouchEndObserver: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let ended: () -> Void

    init(ended: @escaping () -> Void) {
        self.ended = ended
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        if numberOfTouches <= touches.count { ended() }
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        ended()
        state = .failed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Keeps the web view's message handler from holding its coordinator (the content controller retains its handlers).
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
