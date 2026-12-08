// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/pc.js` (`HTML_PRELUDE`, `HTML_KINDS`, `VALUE_GAP`,
// `httpUrl`, `webFrame`, `W.html`).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

/// A Custom HTML widget's options: a web page by address (no bridge), or the user's own HTML (with the bridge).
public struct CustomHTMLOptions: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        /// A plain web page in a web view of its own; it gets nothing from the panel.
        case page(URL)
        /// The user's HTML in an opaque-origin sandboxed frame, with `window.phonebox`.
        case html(String)
    }

    public var content: Content
    /// No card behind it.
    public var transparent: Bool

    public init(options: JSONValue) {
        let raw = options["url"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if raw.range(of: #"^https?://[^\s]+$"#, options: [.regularExpression, .caseInsensitive]) != nil,
           let url = URL(string: raw) {
            content = .page(url)
        } else {
            content = .html(options["html"]?.stringValue ?? "")
        }
        transparent = options["transparent"]?.boolValue == true
    }
}

/// The documents and scripts of a Custom HTML web view.
///
/// The user's HTML runs in an `<iframe sandbox="allow-scripts">` (an opaque origin: no storage, no cookies, no way
/// into the wrapper page) inside a local wrapper page loaded with no base address (no file access). Its prelude
/// defines `window.phonebox` and talks to the wrapper with `postMessage`; only a relay script in an isolated
/// JavaScript world of the wrapper can reach the app, through the one message handler `phonebox`. Nothing of the
/// agent (address, key, pin) is ever in the web view.
public enum CustomHTMLDocument {
    /// The data the page can follow with `phonebox.on(kind, fn)`.
    public static let kinds = ["state", "push", "weather", "work", "quotas"]
    /// The isolated world the relay runs in and the message handler's name.
    public static let worldName = "phonebox"
    public static let handlerName = "phonebox"
    /// At most one value a key every this many milliseconds from the page (the agent takes four a second).
    public static let valueGapMs = 300

    /// `window.phonebox` for the user's page: upstream's prelude, talking over a `MessageChannel` it opens itself as it
    /// starts: it hands the wrapper one end with this load's nonce (`__PB_NONCE__`, replaced per web view). The relay takes
    /// only that end, so another document (one the frame were moved to, a frame the page embeds) can neither receive the
    /// host's data nor ask for anything. Requests made before the relay takes the port wait in it.
    public static let prelude = """
    <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <meta name="color-scheme" content="dark"><style>:root{color-scheme:dark}html,body{margin:0;height:100%;background:transparent;color:#eef2f6;font-family:-apple-system,system-ui,sans-serif;overflow:hidden}</style>
    <script>(function(){var subs={},data={},vals=Object.create(null),last=0,ch=new MessageChannel(),port=ch.port1,post=function(m){port.postMessage(m)};window.phonebox={data:data,
    on:function(k,f){(subs[k]=subs[k]||[]).push(f);if(data[k]!==undefined)try{f(data[k])}catch(e){console.error(e)}},
    run:function(id,v){id=String(id);if(v===undefined||v===null)return post({phonebox:'run',id:id});v=Number(v);if(!isFinite(v))return;
    var now=performance.now(),q=vals[id]||(vals[id]={at:-1e9});q.v=v;q.asked=last=Math.max(performance.timeOrigin+now,last+0.001);if(q.timer)return;var wait=q.at+\(valueGapMs)-now;
    if(wait<=0){q.at=now;return post({phonebox:'run',id:id,value:v,asked:q.asked})}
    q.timer=setTimeout(function(){q.timer=0;q.at=performance.now();post({phonebox:'run',id:id,value:q.v,asked:q.asked})},wait)},
    goto:function(p){post({phonebox:'goto',page:p})}};
    var touched=-1e9,touch=function(){var now=performance.now();if(now-touched<1000)return;touched=now;post({phonebox:'touch'})};
    addEventListener('pointerdown',touch,{capture:true,passive:true});addEventListener('touchstart',touch,{capture:true,passive:true});
    addEventListener('pagehide',function(){for(var id in vals){var q=vals[id];if(q.timer){clearTimeout(q.timer);q.timer=0;post({phonebox:'run',id:id,value:q.v,asked:q.asked})}}});
    port.onmessage=function(ev){var m=ev.data;if(!m||m.phonebox!=='data')return;data[m.kind]=m.value;(subs[m.kind]||[]).forEach(function(f){try{f(m.value)}catch(err){console.error(err)}})};
    parent.postMessage({phonebox:'hello',nonce:'__PB_NONCE__'},'*',[ch.port2]);})();</script>
    """

    /// The wrapper page: one full-size sandboxed frame holding the prelude and the user's HTML.
    public static func wrapper(html: String, nonce: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">\
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">\
        <meta name="referrer" content="no-referrer">\
        <style>html,body{margin:0;height:100%;background:transparent;overflow:hidden}\
        iframe{display:block;border:0;width:100%;height:100%;background:transparent}</style></head>\
        <body><iframe id="pb-frame" sandbox="allow-scripts" referrerpolicy="no-referrer" \
        srcdoc="\(attribute(prelude.replacingOccurrences(of: "__PB_NONCE__", with: nonce) + html))"></iframe></body></html>
        """
    }

    /// A web page by address, like the stock panel's: in a frame of its own (its own origin, forms and scripts), with
    /// no bridge, inside a local wrapper. Its navigations stay in that frame: never the top document, never another app.
    public static func pageWrapper(url: URL) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">\
        <meta name="viewport" content="width=device-width,initial-scale=1">\
        <style>html,body{margin:0;height:100%;background:transparent;overflow:hidden}\
        iframe{display:block;border:0;width:100%;height:100%;background:transparent}</style></head>\
        <body><iframe id="pb-page" sandbox="allow-scripts allow-same-origin allow-forms" allow="fullscreen; autoplay" \
        src="\(attribute(url.absoluteString))"></iframe></body></html>
        """
    }

    /// Escapes text for a double-quoted HTML attribute.
    public static func attribute(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// Runs in the wrapper's isolated world (main frame only; the page cannot see this world or the handler). Takes the
    /// port of the first message from the wrapper's own frame that carries this load's nonce, then passes what arrives
    /// on it to the app as JSON text and tells the app it is `ready`. `pbSend(kind, value)` delivers data on it.
    public static func relayScript(nonce: String) -> String {
        """
        (function(){var handler=window.webkit&&window.webkit.messageHandlers&&window.webkit.messageHandlers.\(handlerName);if(!handler)return;var port=null;
        window.addEventListener('message',function(e){if(port)return;var f=document.getElementById('pb-frame');if(!f||e.source!==f.contentWindow)return;
        var m=e.data;if(!m||m.phonebox!=='hello'||m.nonce!=='\(nonce)'||!e.ports||!e.ports[0])return;port=e.ports[0];
        port.onmessage=function(ev){var r=ev.data;if(!r||typeof r!=='object'||typeof r.phonebox!=='string'||r.phonebox==='ready')return;
        try{var text=JSON.stringify(r);if(text&&text.length<=8192)handler.postMessage(text)}catch(err){}};
        handler.postMessage('{"phonebox":"ready"}')},false);
        window.pbSend=function(kind,value){if(!port)return false;port.postMessage({phonebox:'data',kind:kind,value:JSON.parse(value)});return true};})();
        """
    }

    /// Delivers one kind of data to the frame (run in the isolated world with `kind` and `value`, JSON text).
    public static let deliverScript = "return window.pbSend ? window.pbSend(kind, value) : false;"

    /// A nonce for one web view's page.
    public static func makeNonce() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "") }
}

/// A message from a Custom HTML page, as the relay passes it.
public enum HTMLBridgeMessage: Equatable, Sendable {
    /// `phonebox.run(id)`: a tap on a shortcut.
    case run(id: String)
    /// `phonebox.run(id, value)`: a value for a value key; `asked` orders values across frames.
    case runValue(id: String, value: Double, asked: Double?)
    /// `phonebox.goto(page)`: a page number (1-based), id or title.
    case goto(page: String)
    /// A touch inside the frame (at most one a second): counts for the idle return.
    case touch
    /// The relay holds the page's channel: data can go now.
    case ready

    static let maxText = 256

    /// Reads the relay's JSON text; nil for anything else.
    public init?(json text: String) {
        guard text.utf8.count <= 8192, let data = text.data(using: .utf8),
              let message = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        self.init(message)
    }

    public init?(_ message: JSONValue) {
        switch message["phonebox"]?.stringValue {
        case "run":
            guard let id = message["id"]?.stringValue, !id.isEmpty, id.count <= Self.maxText else { return nil }
            if let value = message["value"] {
                guard let number = value.doubleValue, number.isFinite else { return nil }
                self = .runValue(id: id, value: number, asked: message["asked"]?.doubleValue)
            } else {
                self = .run(id: id)
            }
        case "goto":
            let page: String?
            if let text = message["page"]?.stringValue { page = text }
            else if let number = message["page"]?.doubleValue, number.isFinite, number == number.rounded(),
                    abs(number) < 1_000_000 { page = String(Int(number)) }
            else { page = nil }
            guard let page, !page.isEmpty, page.count <= Self.maxText else { return nil }
            self = .goto(page: page)
        case "touch":
            self = .touch
        case "ready":
            self = .ready
        default:
            return nil
        }
    }
}

/// What the app does with the requests of one Custom HTML widget. Bound to the host whose page shows the widget: its
/// runs go only to that host's `DeckClient`, and only for the shortcut ids in that host's `config.shortcuts` (the
/// allow-list, read on each request). A run is sent once, never again; values go through a pacing runner that does
/// not retry either. The page never reaches the agent itself.
@MainActor
public final class HTMLBridge {
    public enum Outcome: Equatable, Sendable {
        case ran(String)
        case valueQueued(String)
        /// Not a shortcut of this host's configuration.
        case refused(String)
        /// An older value than one already taken for that key.
        case dropped(String)
        case wentTo(String)
        case touched
    }

    public let client: DeckClient
    public nonisolated var hostID: HostID { client.hostID }
    private let allowList: () -> Set<String>
    private let goto: (String) -> Void
    private let touch: () -> Void
    private let values: ValueRuns
    /// Called with a sentence when a run was refused or not answered.
    public var onProblem: ((String) -> Void)?

    /// - Parameters:
    ///   - host: the host whose page shows the widget.
    ///   - allowList: the ids in that host's `config.shortcuts`, read again for every request.
    ///   - goto: shows a page of that host's panel.
    ///   - touch: notes a touch for the idle return.
    public init(host: any DeckHost, allowList: @escaping () -> Set<String>,
                goto: @escaping (String) -> Void, touch: @escaping () -> Void,
                gap: TimeInterval = ShortcutValueRunner.standardGap,
                clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = HostConnection.taskSleep) {
        client = DeckClient(host: host)
        self.allowList = allowList
        self.goto = goto
        self.touch = touch
        values = ValueRuns.of(host: host, client: client, gap: gap, clock: clock, sleep: sleep)
    }

    /// The value runs of one host, shared by its Custom HTML widgets (two widgets may drive one key, and a widget built
    /// again after a turn of the phone takes over its predecessor's): one request per key at a time, the newest value
    /// wins, an older value from another widget is dropped, and a value is sent only if its shortcut is still on the
    /// host's allow-list when it goes out. Kept until the host is forgotten (`forget(_:)`).
    @MainActor
    final class ValueRuns {
        let runner: ShortcutValueRunner
        var asked: [String: Double] = [:]
        /// The last widget that sent a value shows the problems.
        weak var reporter: HTMLBridge?
        /// The host's allow-list, read again as each value goes out (kept when the widget goes).
        var allowList: () -> Set<String> = { [] }

        private init(runner: ShortcutValueRunner) {
            self.runner = runner
            runner.onProblem = { [weak self] message, _ in self?.reporter?.onProblem?(message) }
            runner.allows = { [weak self] id in self?.allowList().contains(id) ?? false }
        }

        private struct Entry {
            weak var host: AnyObject?
            let runs: ValueRuns
        }

        private static var all: [HostID: Entry] = [:]

        static func of(host: any DeckHost, client: DeckClient, gap: TimeInterval,
                       clock: @escaping @Sendable () -> TimeInterval,
                       sleep: @escaping @Sendable (TimeInterval) async throws -> Void) -> ValueRuns {
            if let entry = all[host.id], entry.host === host { return entry.runs }
            let runs = ValueRuns(runner: ShortcutValueRunner(client: client, gap: gap, retriesTooFast: false,
                                                             clock: clock, sleep: sleep))
            all[host.id] = Entry(host: host, runs: runs)
            return runs
        }

        static func forget(_ host: HostID) { all[host] = nil }
    }

    /// Drops a forgotten host's value runs.
    public static func forget(_ host: HostID) { ValueRuns.forget(host) }

    /// The allow-list of a host's configuration.
    public static func allowList(config: JSONValue?) -> Set<String> {
        Set(ShortcutKeys.all(in: config).map(\.id))
    }

    /// Handles one message. Returns what was done (for tests); the run itself completes later.
    @discardableResult
    public func handle(_ message: HTMLBridgeMessage) -> Outcome {
        switch message {
        case let .run(id):
            guard allowList().contains(id) else { return .refused(id) }
            Task { [weak self, client] in
                do { try await client.run(.tap(id: id)) } catch let error as ShortcutRunError {
                    self?.onProblem?(error.message)
                } catch {
                    self?.onProblem?(ShortcutRunError.unknownOutcome.message)
                }
            }
            return .ran(id)
        case let .runValue(id, value, asked):
            guard allowList().contains(id) else { return .refused(id) }
            if let asked, asked.isFinite {
                // a tie (two frames in one clock tick) goes to the value already taken
                if let previous = values.asked[id], asked <= previous { return .dropped(id) }
                values.asked[id] = asked
            }
            values.reporter = self
            values.allowList = allowList
            values.runner.send(value, to: id)
            return .valueQueued(id)
        case let .goto(page):
            goto(page)
            return .wentTo(page)
        case .touch:
            touch()
            return .touched
        case .ready:
            return .touched
        }
    }
}

/// Which loads a Custom HTML web view may make. Both kinds load a local wrapper once; after that the top document
/// never changes (so no navigation can leave the widget or hand off to another app), and frames may load only web
/// content, never files or other apps' links.
public enum HTMLNavigationPolicy {
    public enum Mode: Sendable { case html, page }

    /// - Parameters:
    ///   - mainFrame: the load replaces the web view's top document.
    ///   - initial: the web view's own first load (the wrapper).
    ///   - targetDocument: the address the target frame shows now.
    public static func allows(_ url: URL?, mode: Mode, mainFrame: Bool, initial: Bool, targetDocument: URL? = nil) -> Bool {
        let scheme = url?.scheme?.lowercased() ?? ""
        if mainFrame { return initial && (scheme == "about" || scheme.isEmpty) }
        // the bridged frame keeps its own document: a page it moved to would still be the frame the relay listens to
        if mode == .html, targetDocument?.absoluteString.hasPrefix("about:srcdoc") == true, url?.absoluteString != "about:srcdoc" {
            return false
        }
        return ["about", "http", "https", "data", "blob"].contains(scheme)
    }
}

extension JSONValue {
    /// The value as JSON text (for the Custom HTML bridge).
    public var jsonText: String {
        switch self {
        case .null: return "null"
        case let .bool(b): return b ? "true" : "false"
        case let .number(n):
            guard n.isFinite else { return "null" }
            if n == n.rounded(), abs(n) < 1e15 { return String(Int64(n)) }
            return "\(n)"
        case let .string(s): return Self.quote(s)
        case let .array(items): return "[" + items.map(\.jsonText).joined(separator: ",") + "]"
        case let .object(fields):
            return "{" + fields.keys.sorted().map { Self.quote($0) + ":" + fields[$0]!.jsonText }.joined(separator: ",") + "}"
        }
    }

    private static func quote(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{2028}": out += "\\u2028"
            case "\u{2029}": out += "\\u2029"
            default:
                if scalar.value < 0x20 { out += String(format: "\\u%04x", scalar.value) } else { out.unicodeScalars.append(scalar) }
            }
        }
        return out + "\""
    }
}

/// The data a Custom HTML page gets, as JSON text by kind, from one host's session (and the phone's forecast).
public enum HTMLBridgeData {
    @MainActor
    public static func payload(kind: String, session: HostSession, weather: WeatherReport?) -> String? {
        switch kind {
        case "state": return session.state?.json?.jsonText
        case "push": return session.push.map { JSONValue.object($0.items).jsonText }
        case "weather": return weather?.json
        case "work": return session.work?.jsonText
        case "quotas": return session.quotas?.jsonText
        default: return nil
        }
    }
}
