// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (buildLayout, resolvePage, homeIndex,
// pageBarMode) and `agent/PhoneBox.Agent/Config.cs` (PageConfig, WidgetConfig, DisplayConfig).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// A rectangle of cells on a page grid, zero-based (`x` columns from the left, `y` rows from the top).
public struct GridRect: Equatable, Hashable, Sendable {
    public var x: Int
    public var y: Int
    public var w: Int
    public var h: Int

    public init(x: Int, y: Int, w: Int, h: Int) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }
}

/// One widget of a page as `/api/config` sends it. `options` and `appearance` stay raw: each widget slice reads its
/// own options.
public struct PanelWidget: Equatable, Sendable {
    public var id: String
    public var type: String
    /// The landscape place on the 12-column grid (6 rows on a phone, up to 18 with tablet rows).
    public var x: Int
    public var y: Int
    public var w: Int
    public var h: Int
    /// The place on the page's own 6 × 12 upright layout, as sent (validated by `PanelGrid.uprightPlace`).
    public var upright: RawPlace?
    /// Left off landscape while keeping its upright place.
    public var landscapeHidden: Bool
    public var options: JSONValue
    public var appearance: JSONValue?

    public init(id: String, type: String, x: Int = 0, y: Int = 0, w: Int = 1, h: Int = 1, upright: RawPlace? = nil,
                landscapeHidden: Bool = false, options: JSONValue = .null, appearance: JSONValue? = nil) {
        self.id = id
        self.type = type
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.upright = upright
        self.landscapeHidden = landscapeHidden
        self.options = options
        self.appearance = appearance
    }

    /// An upright place as numbers; any of them may be missing or not a number, which makes the place unusable.
    public struct RawPlace: Equatable, Sendable {
        public var x: Double?
        public var y: Double?
        public var w: Double?
        public var h: Double?

        public init(x: Double?, y: Double?, w: Double?, h: Double?) {
            self.x = x
            self.y = y
            self.w = w
            self.h = h
        }
    }

    init?(json: JSONValue) {
        guard case .object = json, let type = json["type"]?.stringValue else { return nil }
        id = json["id"]?.stringValue ?? type
        self.type = type
        x = json["x"]?.lenientInt ?? 0
        y = json["y"]?.lenientInt ?? 0
        w = json["w"]?.lenientInt ?? 1
        h = json["h"]?.lenientInt ?? 1
        if let place = json["upright"], case .object = place {
            upright = RawPlace(x: place["x"]?.lenientDouble, y: place["y"]?.lenientDouble,
                               w: place["w"]?.lenientDouble, h: place["h"]?.lenientDouble)
        }
        landscapeHidden = json["landscapeHidden"]?.boolValue == true
        options = json["options"] ?? .null
        appearance = json["appearance"].flatMap { $0 == .null ? nil : $0 }
    }
}

/// One page of the layout.
public struct PanelPage: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// An emoji or short text chosen on the computer.
    public var icon: String
    public var enabled: Bool
    /// Seconds without a touch before this page returns home; nil follows `display.idleReturnSec`, 0 stays.
    public var idleSec: Int?
    /// The page has its own upright layout (each widget's `upright` place).
    public var upright: Bool
    public var widgets: [PanelWidget]

    public init(id: String, title: String, icon: String = "", enabled: Bool = true, idleSec: Int? = nil,
                upright: Bool = false, widgets: [PanelWidget]) {
        self.id = id
        self.title = title
        self.icon = icon
        self.enabled = enabled
        self.idleSec = idleSec
        self.upright = upright
        self.widgets = widgets
    }

    /// Nil unless the page has a `widgets` array (the agent always sends one).
    init?(json: JSONValue) {
        guard case .object = json, let widgets = json["widgets"]?.arrayValue else { return nil }
        id = json["id"]?.stringValue ?? ""
        title = json["title"]?.stringValue ?? ""
        icon = json["icon"]?.stringValue ?? ""
        enabled = json["enabled"]?.boolValue != false
        idleSec = json["idleSec"]?.lenientInt
        upright = json["upright"]?.boolValue == true
        self.widgets = widgets.compactMap(PanelWidget.init(json:))
    }
}

/// How the page indicator is shown (Settings › Display › Page navigation on the computer).
public enum PageBarMode: String, Equatable, Sendable {
    /// Small dots (the default).
    case dots
    /// Dots that open into the page bar while they are being used.
    case auto
    /// The page bar with each page's icon and name, always, with its own space.
    case bar
    /// Nothing; swipes still turn the page.
    case hidden
}

public enum PanelEdge: String, Equatable, Sendable {
    case bottom
    case left
    case right
}

/// The display settings the layout engine reads. Later slices (display behavior, themes) read the rest of
/// `config.display` themselves.
public struct PanelDisplay: Equatable, Sendable {
    /// Seconds without a touch before a page returns home (default 90, 0 = never).
    public var idleReturnSec: Int
    /// "More rows on a tablet" (off by default).
    public var tabletRows: Bool
    public var pageBar: PageBarMode
    /// Where the page bar sits: left or right when chosen, otherwise the controls' side, otherwise the bottom.
    public var pageBarSide: PanelEdge
    /// The edge the dots and approval buttons are stacked on (`left`, `right`), or nil for the bottom.
    public var controlsSide: PanelEdge?
    /// The home page for every device (a device's own home page comes first).
    public var homePage: String?

    public init(idleReturnSec: Int = 90, tabletRows: Bool = false, pageBar: PageBarMode = .dots,
                pageBarSide: PanelEdge = .bottom, controlsSide: PanelEdge? = nil, homePage: String? = nil) {
        self.idleReturnSec = idleReturnSec
        self.tabletRows = tabletRows
        self.pageBar = pageBar
        self.pageBarSide = pageBarSide
        self.controlsSide = controlsSide
        self.homePage = homePage
    }

    init(json: JSONValue?) {
        let d = json ?? .null
        idleReturnSec = d["idleReturnSec"]?.lenientInt ?? 90
        tabletRows = d["tabletRows"]?.boolValue == true
        pageBar = d["pageBar"]?.stringValue.flatMap(PageBarMode.init(rawValue:)) ?? .dots
        let controls = d["controlsSide"]?.stringValue.flatMap(PanelEdge.init(rawValue:))
        controlsSide = controls == .bottom ? nil : controls
        let side = d["pageBarSide"]?.stringValue.flatMap(PanelEdge.init(rawValue:))
        pageBarSide = side == .left || side == .right ? side! : (controlsSide ?? .bottom)
        homePage = d["homePage"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// The pages one host's `/api/config` gives this device, ready to show: the enabled pages in order, the home page
/// and the display options. The agent has already picked this device's pages (`X-PhoneBox-Device`).
public struct PanelLayout: Equatable, Sendable {
    /// Enabled pages; the built-in fallback page when the config has none.
    public var pages: [PanelPage]
    /// True when `pages` is the fallback (the config had no enabled page).
    public var isFallback: Bool
    /// This device's own home page (`config.homePage`), else `display.homePage`.
    public var homePageID: String?
    public var display: PanelDisplay

    public init(pages: [PanelPage], homePageID: String? = nil, display: PanelDisplay = PanelDisplay()) {
        let enabled = pages.filter(\.enabled)
        self.pages = enabled.isEmpty ? Self.fallbackPages : enabled
        isFallback = enabled.isEmpty
        self.homePageID = homePageID ?? display.homePage
        self.display = display
    }

    /// Reads the `config` object of `GET /api/config`.
    public init(config: JSONValue) {
        let pages = (config["pages"]?.arrayValue ?? []).compactMap(PanelPage.init(json:))
        let display = PanelDisplay(json: config["display"])
        let own = config["homePage"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
        self.init(pages: pages, homePageID: own, display: display)
    }

    public init(_ config: AgentConfig) {
        self.init(config: config.config)
    }

    /// The page the panel opens on and returns to; the first page when the home page is not shown.
    public var homeIndex: Int {
        guard let id = homePageID, let index = pages.firstIndex(where: { $0.id == id }) else { return 0 }
        return index
    }

    /// A page named by a rule, an event or a link: a 1-based number, its id, or its title (any case).
    public func index(ofPage reference: String) -> Int? {
        let trimmed = reference.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty, trimmed.allSatisfy(\.isASCIIDigit), let number = Int(trimmed) {
            return number >= 1 && number <= pages.count ? number - 1 : nil
        }
        return pages.firstIndex { $0.id == reference || $0.title.lowercased() == reference.lowercased() }
    }

    /// Seconds without a touch before page `index` returns home; 0 or less = never.
    public func idleLimit(forPage index: Int) -> Int {
        guard pages.indices.contains(index) else { return display.idleReturnSec }
        return pages[index].idleSec ?? display.idleReturnSec
    }

    /// The fallback page's title is the app's own text, shown translated; a computer's page titles are its own.
    /// (The title itself stays "Home", which is what page references match.)
    public static func shownTitle(_ page: PanelPage) -> String {
        page.id == "home" && page.title == "Home" && page.widgets == fallbackPages[0].widgets ? L("Home") : page.title
    }

    /// Shown before a computer's first layout arrives with no page enabled, like the upstream panel.
    public static var fallbackPages: [PanelPage] { [
        PanelPage(id: "home", title: "Home", icon: "🏠", widgets: [
            PanelWidget(id: "clock", type: "clock", x: 0, y: 0, w: 6, h: 4, options: .object([:])),
            PanelWidget(id: "media", type: "media", x: 6, y: 0, w: 6, h: 4, options: .object([:])),
            PanelWidget(id: "cpu", type: "stat", x: 0, y: 4, w: 3, h: 2, options: .object(["metric": .string("cpu")])),
            PanelWidget(id: "gpu", type: "stat", x: 3, y: 4, w: 3, h: 2, options: .object(["metric": .string("gpu")])),
            PanelWidget(id: "ram", type: "stat", x: 6, y: 4, w: 3, h: 2, options: .object(["metric": .string("ram")])),
            PanelWidget(id: "net", type: "stat", x: 9, y: 4, w: 3, h: 2, options: .object(["metric": .string("net")])),
        ]),
    ] }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}

extension JSONValue {
    /// A number, or a string holding one (JavaScript's `Number()` for the shapes the agent sends).
    var lenientDouble: Double? {
        switch self {
        case let .number(n): return n.isFinite ? n : nil
        case let .string(s): return Double(s.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite ? $0 : nil }
        default: return nil
        }
    }

    /// A whole number (rounded like JavaScript's `Math.round`), or nil.
    var lenientInt: Int? {
        guard let d = lenientDouble, abs(d) < 1e9 else { return nil }
        return Int(PanelGrid.jsRound(d))
    }
}
