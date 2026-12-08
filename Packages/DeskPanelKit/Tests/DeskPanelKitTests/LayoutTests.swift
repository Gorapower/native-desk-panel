import XCTest
@testable import DeskPanelKit

private func layoutFixture(_ path: String) throws -> PanelLayout {
    PanelLayout(try AgentStateDecoder.decode(AgentConfig.self, from: Fixture.data(path)))
}

private func rects(_ arrangement: PageArrangement) -> [String: GridRect] {
    Dictionary(uniqueKeysWithValues: arrangement.items.map { ($0.widget.id, $0.rect) })
}

private func page(_ layout: PanelLayout, _ id: String) throws -> PanelPage {
    try XCTUnwrap(layout.pages.first { $0.id == id }, "page \(id)")
}

/// The 12 × 6 grid, tablet rows and the screen tests (`grid.js` gridForViewport / designGrid).
final class GridSpecTests: XCTestCase {
    func testLandscapePhoneIsTwelveBySix() {
        XCTAssertEqual(PanelGrid.forViewport(width: 780, height: 360, tabletRows: false),
                       GridSpec(cols: 12, rows: 6, tablet: false, portrait: false))
        // A phone never gets tablet rows, even with the setting on.
        XCTAssertEqual(PanelGrid.forViewport(width: 874, height: 402, tabletRows: true),
                       GridSpec(cols: 12, rows: 6, tablet: false, portrait: false))
    }

    func testUprightPhonePacksIntoSixColumns() {
        XCTAssertEqual(PanelGrid.forViewport(width: 402, height: 874, tabletRows: true),
                       GridSpec(cols: 6, rows: 6, tablet: false, portrait: true))
        // Its design grid is still the landscape 12 × 6.
        XCTAssertEqual(PanelGrid.design(width: 402, height: 874, tabletRows: true),
                       GridSpec(cols: 12, rows: 6, tablet: false, portrait: false))
    }

    func testAlmostSquareCountsAsLandscape() {
        XCTAssertFalse(PanelGrid.forViewport(width: 1000, height: 1050, tabletRows: false).portrait)
        XCTAssertTrue(PanelGrid.forViewport(width: 1000, height: 1051, tabletRows: false).portrait)
    }

    func testTabletRowsOnlyWithTheSetting() {
        XCTAssertEqual(PanelGrid.forViewport(width: 1024, height: 768, tabletRows: false),
                       GridSpec(cols: 12, rows: 6, tablet: false, portrait: false))
        // The desktop editor's screen buttons: tablet 12 × 10, wide tablet 12 × 8.
        XCTAssertEqual(PanelGrid.forViewport(width: 1024, height: 768, tabletRows: true),
                       GridSpec(cols: 12, rows: 10, tablet: true, portrait: false))
        XCTAssertEqual(PanelGrid.forViewport(width: 1280, height: 800, tabletRows: true),
                       GridSpec(cols: 12, rows: 8, tablet: true, portrait: false))
        // iPad mini in landscape.
        XCTAssertEqual(PanelGrid.forViewport(width: 1133, height: 744, tabletRows: true).rows, 9)
        // A tablet as wide as a phone keeps 6 rows.
        XCTAssertEqual(PanelGrid.forViewport(width: 1600, height: 700, tabletRows: true),
                       GridSpec(cols: 12, rows: 6, tablet: false, portrait: false))
        // Never more than 18 rows.
        XCTAssertEqual(PanelGrid.forViewport(width: 700, height: 690, tabletRows: true).rows, 13)
        XCTAssertLessThanOrEqual(PanelGrid.forViewport(width: 620, height: 615, tabletRows: true).rows, 18)
    }

    func testUprightTabletUsesTwelveColumnsWithTabletRows() {
        XCTAssertEqual(PanelGrid.forViewport(width: 744, height: 1133, tabletRows: true),
                       GridSpec(cols: 12, rows: 6, tablet: true, portrait: true))
        XCTAssertEqual(PanelGrid.forViewport(width: 744, height: 1133, tabletRows: false),
                       GridSpec(cols: 6, rows: 6, tablet: false, portrait: true))
        XCTAssertEqual(PanelGrid.design(width: 744, height: 1133, tabletRows: true).rows, 9)
    }

    func testDegenerateSizesDoNotCrash() {
        XCTAssertEqual(PanelGrid.forViewport(width: 0, height: 0, tabletRows: true).cols, 12)
        XCTAssertEqual(PanelGrid.forViewport(width: .nan, height: -5, tabletRows: true).cols, 12)
    }
}

/// Landscape placement: clipping, tablet rows on a phone, `landscapeHidden`.
final class LandscapePlacementTests: XCTestCase {
    func testWidgetIsCutToThePageAndOffWhenItStartsOutside() {
        let tall = PanelWidget(id: "m", type: "meters", x: 8, y: 0, w: 4, h: 8)
        XCTAssertEqual(PanelGrid.place(tall, cols: 12, rows: 6), GridRect(x: 8, y: 0, w: 4, h: 6))
        XCTAssertEqual(PanelGrid.place(tall, cols: 12, rows: 10), GridRect(x: 8, y: 0, w: 4, h: 8))
        let tabletRow = PanelWidget(id: "s", type: "sessions", x: 0, y: 8, w: 12, h: 2)
        XCTAssertNil(PanelGrid.place(tabletRow, cols: 12, rows: 6))
        XCTAssertEqual(PanelGrid.place(tabletRow, cols: 12, rows: 10), GridRect(x: 0, y: 8, w: 12, h: 2))
    }

    func testTabletRowsPageFromTheStockAgent() throws {
        let phone = try layoutFixture("stock-0.10.19/config/all-templates.json")
        let tall = try page(phone, "tall")
        let onPhone = rects(PageArrangement(page: tall, width: 874, height: 402, tabletRows: phone.display.tabletRows,
                                            isKnown: WidgetCatalog.isKnown))
        XCTAssertEqual(onPhone, [
            "chart": GridRect(x: 0, y: 0, w: 8, h: 4), "meters": GridRect(x: 8, y: 0, w: 4, h: 6),
            "gauge": GridRect(x: 0, y: 4, w: 4, h: 2), "procs": GridRect(x: 4, y: 4, w: 4, h: 2),
        ], "the 7th to 10th rows are not on a phone")

        let tablet = try layoutFixture("stock-0.10.19/config/all-templates-tablet-rows.json")
        XCTAssertTrue(tablet.display.tabletRows)
        let onIPad = PageArrangement(page: try page(tablet, "tall"), width: 1024, height: 768,
                                     tabletRows: tablet.display.tabletRows, isKnown: WidgetCatalog.isKnown)
        XCTAssertEqual(onIPad.rows, 10)
        XCTAssertEqual(rects(onIPad)["sessions"], GridRect(x: 0, y: 8, w: 12, h: 2))
        XCTAssertEqual(rects(onIPad)["meters"], GridRect(x: 8, y: 0, w: 4, h: 8))
        // The same iPad without the setting keeps the 12 × 6 page.
        let off = PageArrangement(page: try page(tablet, "tall"), width: 1024, height: 768, tabletRows: false,
                                  isKnown: WidgetCatalog.isKnown)
        XCTAssertEqual(off.rows, 6)
        XCTAssertNil(rects(off)["sessions"])
    }

    func testLandscapeHiddenWidgetIsLeftOffLandscapeOnly() throws {
        let layout = try layoutFixture("stock-0.10.19/config/all-templates.json")
        let upright = try page(layout, "upright")
        XCTAssertEqual(upright.widgets.first { $0.id == "note" }?.landscapeHidden, true)
        let landscape = PageArrangement(page: upright, width: 874, height: 402, tabletRows: false, isKnown: WidgetCatalog.isKnown)
        XCTAssertEqual(landscape.mode, .landscape)
        XCTAssertEqual(landscape.items.map(\.widget.id), ["clock", "media", "cpu", "ram", "weather"])
        let portrait = PageArrangement(page: upright, width: 402, height: 874, tabletRows: false, isKnown: WidgetCatalog.isKnown)
        XCTAssertTrue(portrait.items.contains { $0.widget.id == "note" })
    }

    func testEveryTemplateFitsTheTwelveBySixPage() throws {
        let layout = try layoutFixture("stock-0.10.19/config/all-templates.json")
        for page in layout.pages.prefix(31) {
            let arrangement = PageArrangement(page: page, width: 874, height: 402, tabletRows: false, isKnown: WidgetCatalog.isKnown)
            XCTAssertEqual(arrangement.items.count, page.widgets.count, "template \(page.id) loses a widget")
            var cells = Set<Int>()
            for item in arrangement.items {
                for r in item.rect.y..<(item.rect.y + item.rect.h) {
                    for c in item.rect.x..<(item.rect.x + item.rect.w) {
                        XCTAssertTrue(c < 12 && r < 6, "\(page.id)/\(item.widget.id) outside the page")
                        XCTAssertTrue(cells.insert(r * 12 + c).inserted, "\(page.id)/\(item.widget.id) overlaps")
                    }
                }
            }
        }
    }
}

/// Automatic upright packing (`grid.js` portraitSize / portraitLayout).
final class PortraitPackTests: XCTestCase {
    func testHomeTemplatePacksInReadingOrder() throws {
        let layout = try layoutFixture("stock-0.10.19/config/all-templates.json")
        let home = try page(layout, "home")
        let arrangement = PageArrangement(page: home, width: 402, height: 874, tabletRows: false, isKnown: WidgetCatalog.isKnown)
        XCTAssertEqual(arrangement.mode, .autoPortrait)
        XCTAssertEqual(arrangement.cols, 6)
        XCTAssertEqual(arrangement.rows, 12)
        let ids = home.widgets.map(\.id)
        XCTAssertEqual(ids.count, 6)
        XCTAssertEqual(arrangement.items.map(\.rect), [
            GridRect(x: 0, y: 0, w: 6, h: 4), GridRect(x: 0, y: 4, w: 6, h: 4),
            GridRect(x: 0, y: 8, w: 3, h: 2), GridRect(x: 3, y: 8, w: 3, h: 2),
            GridRect(x: 0, y: 10, w: 3, h: 2), GridRect(x: 3, y: 10, w: 3, h: 2),
        ])
    }

    func testTabletWithTabletRowsPacksIntoTwelveColumns() throws {
        let layout = try layoutFixture("stock-0.10.19/config/all-templates-tablet-rows.json")
        let home = try page(layout, "home")
        let arrangement = PageArrangement(page: home, width: 744, height: 1133, tabletRows: true, isKnown: WidgetCatalog.isKnown)
        XCTAssertEqual(arrangement.cols, 12)
        XCTAssertEqual(arrangement.items.map(\.rect), home.widgets.map { GridRect(x: $0.x, y: $0.y, w: $0.w, h: $0.h) },
                       "twelve columns hold the landscape page as drawn")
        XCTAssertEqual(arrangement.rows, 12, "at least 12 rows")
    }

    func testWideWidgetKeepsItsArea() {
        XCTAssertTrue(PanelGrid.portraitSize(PanelWidget(id: "a", type: "chart", w: 12, h: 4), cols: 6) == (6, 8))
        XCTAssertTrue(PanelGrid.portraitSize(PanelWidget(id: "b", type: "chart", w: 8, h: 2), cols: 6) == (6, 3))
        XCTAssertTrue(PanelGrid.portraitSize(PanelWidget(id: "c", type: "chart", w: 4, h: 3), cols: 6) == (4, 3))
        XCTAssertTrue(PanelGrid.portraitSize(PanelWidget(id: "d", type: "chart", w: 0, h: -1), cols: 6) == (1, 1))
    }

    func testFirstFreePlaceFillsGaps() {
        let widgets = [
            PanelWidget(id: "b", type: "chart", x: 4, y: 0, w: 8, h: 2), // listed first, packed second
            PanelWidget(id: "a", type: "clock", x: 0, y: 0, w: 4, h: 2),
            PanelWidget(id: "c", type: "note", x: 0, y: 2, w: 2, h: 2),
        ]
        let packed = PanelGrid.portraitPack(widgets, cols: 6)
        XCTAssertEqual(packed.positions[1], GridRect(x: 0, y: 0, w: 4, h: 2))
        XCTAssertEqual(packed.positions[0], GridRect(x: 0, y: 2, w: 6, h: 3))
        XCTAssertEqual(packed.positions[2], GridRect(x: 4, y: 0, w: 2, h: 2), "the gap beside the first widget")
        XCTAssertEqual(packed.rows, 12)
    }

    func testTallPagesGrowPastTwelveRows() {
        let widgets = (0..<4).map { PanelWidget(id: "w\($0)", type: "chart", x: 0, y: $0 * 3, w: 12, h: 3) }
        let packed = PanelGrid.portraitPack(widgets, cols: 6)
        XCTAssertEqual(packed.rows, 24)
        XCTAssertEqual(packed.positions[3], GridRect(x: 0, y: 18, w: 6, h: 6))
    }

    func testSameRowAndColumnKeepsPageOrder() {
        let widgets = [PanelWidget(id: "x", type: "clock", w: 6, h: 2), PanelWidget(id: "y", type: "clock", w: 6, h: 2)]
        let packed = PanelGrid.portraitPack(widgets, cols: 6)
        XCTAssertEqual(packed.positions[0]?.y, 0)
        XCTAssertEqual(packed.positions[1]?.y, 2)
    }

    func testAutoPortraitIncludesLandscapeHiddenButNotOffGridWidgets() {
        let page = PanelPage(id: "p", title: "P", widgets: [
            PanelWidget(id: "hidden", type: "clock", x: 0, y: 0, w: 6, h: 3, landscapeHidden: true),
            PanelWidget(id: "tablet-only", type: "clock", x: 0, y: 7, w: 6, h: 3),
        ])
        let arrangement = PageArrangement(page: page, width: 402, height: 874, tabletRows: false, isKnown: WidgetCatalog.isKnown)
        XCTAssertEqual(arrangement.items.map(\.widget.id), ["hidden"])
    }
}

/// A page's own upright layout (`grid.js` uprightPlace / hasUprightLayout).
final class UprightLayoutTests: XCTestCase {
    func testCustomUprightPageFromTheStockAgent() throws {
        let layout = try layoutFixture("stock-0.10.19/config/all-templates.json")
        let upright = try page(layout, "upright")
        XCTAssertTrue(upright.upright)
        let arrangement = PageArrangement(page: upright, width: 402, height: 874, tabletRows: false, isKnown: WidgetCatalog.isKnown)
        XCTAssertEqual(arrangement.mode, .upright)
        XCTAssertEqual(arrangement.cols, 6)
        XCTAssertEqual(arrangement.rows, 12)
        XCTAssertEqual(rects(arrangement), [
            "clock": GridRect(x: 0, y: 0, w: 6, h: 4), "media": GridRect(x: 0, y: 4, w: 6, h: 4),
            "cpu": GridRect(x: 0, y: 8, w: 3, h: 4), "note": GridRect(x: 3, y: 8, w: 3, h: 4),
        ], "widgets without an upright place are left off")
        // On an iPad with tablet rows the page's own layout still wins over 12-column packing.
        let iPad = PageArrangement(page: upright, width: 744, height: 1133, tabletRows: true, isKnown: WidgetCatalog.isKnown)
        XCTAssertEqual(iPad.mode, .upright)
    }

    func testPlacesAreRoundedAndKeptInsideTheGrid() throws {
        let layout = try layoutFixture("synthetic/config/edge-cases.json")
        let third = try page(layout, "third")
        let arrangement = PageArrangement(page: third, width: 402, height: 874, tabletRows: false, isKnown: WidgetCatalog.isKnown)
        XCTAssertEqual(arrangement.mode, .upright)
        XCTAssertEqual(rects(arrangement), [
            "clamped": GridRect(x: 2, y: 9, w: 4, h: 3),
            "negative": GridRect(x: 0, y: 0, w: 1, h: 12),
        ])
        let huge = PanelWidget(id: "huge", type: "note", upright: .init(x: 1e300, y: -1e300, w: 1e300, h: 2))
        XCTAssertEqual(PanelGrid.uprightPlace(huge), GridRect(x: 0, y: 0, w: 6, h: 2), "clamped before it becomes an Int")
        XCTAssertNil(PanelGrid.uprightPlace(PanelWidget(id: "nan", type: "note", upright: .init(x: .nan, y: 0, w: 2, h: 2))))
    }

    func testUnusablePlacesOrUnknownTypesFallBackToAutoPacking() throws {
        let layout = try layoutFixture("synthetic/config/edge-cases.json")
        let second = try page(layout, "second")
        XCTAssertTrue(second.upright)
        XCTAssertNil(PanelGrid.uprightPlace(second.widgets[0]), "a place that is not a number is unusable")
        XCTAssertNotNil(PanelGrid.uprightPlace(second.widgets[1]))
        let arrangement = PageArrangement(page: second, width: 402, height: 874, tabletRows: false, isKnown: WidgetCatalog.isKnown)
        XCTAssertEqual(arrangement.mode, .autoPortrait, "only a known widget with a usable place makes an upright layout")
        XCTAssertEqual(arrangement.items.count, 2)
    }

    func testUprightFlagWithoutPlacesUsesAutoPacking() {
        let page = PanelPage(id: "p", title: "P", upright: true, widgets: [PanelWidget(id: "a", type: "clock", w: 6, h: 3)])
        XCTAssertFalse(PanelGrid.hasUprightLayout(page, isKnown: WidgetCatalog.isKnown))
    }
}

/// Reading `/api/config`: enabled pages, per-phone pages and home page, display options.
final class PanelLayoutTests: XCTestCase {
    func testAllTemplatesFromTheStockAgent() throws {
        let layout = try layoutFixture("stock-0.10.19/config/all-templates.json")
        XCTAssertFalse(layout.isFallback)
        XCTAssertEqual(layout.pages.count, 33, "34 pages, one disabled")
        XCTAssertFalse(layout.pages.contains { $0.id == "hidden" })
        let templates = ["home", "ai", "codexbar", "work", "system", "procs", "deck", "music", "clock", "focus", "world",
                         "dashboard", "devops", "feeds", "ambient", "markets", "daily", "status", "calm", "nightstand",
                         "planner", "automation", "weekend", "focuswork", "audio-deck", "stream-deck", "meeting-deck",
                         "development-deck", "music-deck", "system-deck", "desktop"]
        XCTAssertEqual(layout.pages.prefix(31).map(\.id), templates)
        XCTAssertEqual(layout.homeIndex, 0)
        XCTAssertEqual(layout.display, PanelDisplay(idleReturnSec: 90, tabletRows: false, pageBar: .dots, pageBarSide: .bottom))
        XCTAssertEqual(try page(layout, "clock").idleSec, 0)
        XCTAssertEqual(try page(layout, "ai").idleSec, 20)
        XCTAssertNil(try page(layout, "home").idleSec)
        XCTAssertEqual(layout.idleLimit(forPage: 0), 90)
        XCTAssertEqual(layout.idleLimit(forPage: 1), 20)
        let home = try page(layout, "home")
        XCTAssertEqual(home.title, "Home")
        XCTAssertFalse(home.icon.isEmpty)
        XCTAssertEqual(home.widgets.first { $0.id == "stat" }?.options["metric"]?.stringValue, "cpu")
    }

    func testPerPhonePagesAndHomePage() throws {
        let layout = try layoutFixture("stock-0.10.19/config/per-phone.json")
        XCTAssertEqual(layout.pages.map(\.id), ["home", "clock", "upright"])
        XCTAssertEqual(layout.homePageID, "clock")
        XCTAssertEqual(layout.homeIndex, 1)
    }

    func testDockedPageBarAndShortIdleReturn() throws {
        let layout = try layoutFixture("synthetic/config/page-bar-left-idle.json")
        XCTAssertEqual(layout.display.pageBar, .bar)
        XCTAssertEqual(layout.display.pageBarSide, .left)
        XCTAssertNil(layout.display.controlsSide)
        XCTAssertEqual(layout.display.idleReturnSec, 15)
        XCTAssertEqual(layout.homeIndex, 1)
    }

    func testEdgeCases() throws {
        let layout = try layoutFixture("synthetic/config/edge-cases.json")
        XCTAssertEqual(layout.pages.map(\.id), ["first", "second", "third"], "pages without widgets or disabled are dropped")
        XCTAssertEqual(layout.homeIndex, 1, "the home page for every device")
        XCTAssertEqual(layout.display.pageBar, .bar)
        XCTAssertEqual(layout.display.controlsSide, .right)
        XCTAssertEqual(layout.display.pageBarSide, .right, "an unknown side follows the controls")
        XCTAssertEqual(layout.display.idleReturnSec, 30)
        XCTAssertEqual(layout.idleLimit(forPage: 1), 0)
        let first = layout.pages[0]
        XCTAssertEqual(first.widgets.map(\.id), ["future", "string-coords", "defaults"])
        XCTAssertEqual(first.widgets[1].x, 6)
        XCTAssertEqual(first.widgets[2].w, 1)
        XCTAssertEqual(first.widgets[2].h, 1)
        XCTAssertFalse(WidgetCatalog.isKnown(first.widgets[0].type))
        let landscape = PageArrangement(page: first, width: 874, height: 402, tabletRows: true, isKnown: WidgetCatalog.isKnown)
        XCTAssertEqual(landscape.items.count, 3, "an unknown type keeps its place (it shows a neutral card)")
    }

    func testDefaultsAndUnknownValues() {
        let layout = PanelLayout(config: .object([
            "display": .object(["pageBar": .string("ribbon"), "pageBarSide": .string("left"), "idleReturnSec": .null]),
            "pages": .array([]),
        ]))
        XCTAssertTrue(layout.isFallback)
        XCTAssertEqual(layout.pages.map(\.id), ["home"])
        XCTAssertEqual(layout.display.pageBar, .dots)
        XCTAssertEqual(layout.display.pageBarSide, .left)
        XCTAssertEqual(layout.display.idleReturnSec, 90)
        XCTAssertEqual(PanelLayout(config: .null).pages.count, 1)
    }

    func testOwnHomePageWinsAndAMissingOneFallsBackToTheFirstPage() {
        let pages = ["a", "b", "c"].map { PanelPage(id: $0, title: $0.uppercased(), widgets: []) }
        XCTAssertEqual(PanelLayout(pages: pages, homePageID: "c", display: PanelDisplay(homePage: "b")).homeIndex, 2)
        XCTAssertEqual(PanelLayout(pages: pages, display: PanelDisplay(homePage: "b")).homeIndex, 1)
        XCTAssertEqual(PanelLayout(pages: pages, homePageID: "gone").homeIndex, 0)
    }

    func testPageReferences() {
        let pages = ["home", "ai", "music"].map { PanelPage(id: $0, title: "Title \($0)", widgets: []) }
        let layout = PanelLayout(pages: pages)
        XCTAssertEqual(layout.index(ofPage: "2"), 1)
        XCTAssertNil(layout.index(ofPage: "4"))
        XCTAssertNil(layout.index(ofPage: "0"))
        XCTAssertEqual(layout.index(ofPage: "music"), 2)
        XCTAssertEqual(layout.index(ofPage: "title AI"), 1)
        XCTAssertNil(layout.index(ofPage: "nope"))
    }

    @MainActor
    func testSessionReadsTheLayoutWithItsConfig() throws {
        let session = HostSession(hostID: HostID("aa"))
        XCTAssertNil(session.layout)
        XCTAssertTrue(session.apply(.config, body: try Fixture.data("stock-0.10.19/config/per-phone.json"), marker: session.loadMarker()))
        XCTAssertEqual(session.layout?.pages.count, 3)
        XCTAssertEqual(session.layout?.homeIndex, 1)
    }
}

/// Paging, home and the idle return (`PanelScene`).
final class PanelSceneTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func layout(_ ids: [String], home: String? = nil, idle: Int = 90, idleSec: [String: Int] = [:]) -> PanelLayout {
        PanelLayout(pages: ids.map { PanelPage(id: $0, title: $0, idleSec: idleSec[$0], widgets: []) },
                    homePageID: home, display: PanelDisplay(idleReturnSec: idle))
    }

    func testOpensOnHomeAndWrapsAtTheEnds() {
        var scene = PanelScene(hostID: HostID("aa"), now: t0)
        scene.apply(layout(["a", "b", "c"], home: "b"))
        XCTAssertEqual(scene.pageIndex, 1)
        XCTAssertTrue(scene.openedOnHome)
        scene.show(page: scene.nextIndex, at: t0)
        XCTAssertEqual(scene.pageID, "c")
        XCTAssertEqual(scene.nextIndex, 0, "the last page wraps to the first")
        scene.show(page: 0, at: t0)
        XCTAssertEqual(scene.previousIndex, 2, "the first page wraps to the last")
        XCTAssertFalse(scene.openedOnHome)
    }

    func testOnePageDoesNotMove() {
        var scene = PanelScene(hostID: HostID("aa"), now: t0)
        scene.apply(layout(["only"]))
        XCTAssertEqual(scene.nextIndex, 0)
        XCTAssertEqual(scene.previousIndex, 0)
    }

    func testNewLayoutKeepsThePageShownOnceThePanelHasMoved() {
        var scene = PanelScene(hostID: HostID("aa"), now: t0)
        scene.apply(layout(["a", "b", "c"]))
        // Before any move, a new layout opens on its home page.
        scene.apply(layout(["a", "b", "c"], home: "c"))
        XCTAssertEqual(scene.pageID, "c")
        scene.show(page: 1, at: t0)
        XCTAssertEqual(scene.pageID, "b")
        // The page moved to another position: stay on it.
        scene.apply(layout(["x", "a", "b", "c"], home: "c"))
        XCTAssertEqual(scene.pageIndex, 2)
        XCTAssertEqual(scene.pageID, "b")
        // The page is gone: go home.
        XCTAssertTrue(scene.apply(layout(["a", "c"], home: "c")))
        XCTAssertEqual(scene.pageID, "c")
    }

    func testShowClampsAndStayingPutLeavesOpenedOnHome() {
        var scene = PanelScene(hostID: HostID("aa"), now: t0)
        scene.apply(layout(["a", "b"]))
        scene.show(page: 0, at: t0)
        XCTAssertTrue(scene.openedOnHome)
        scene.show(page: 9, at: t0)
        XCTAssertEqual(scene.pageID, "b")
    }

    func testIdleReturnAfterTheLimit() {
        var scene = PanelScene(hostID: HostID("aa"), now: t0)
        scene.apply(layout(["home", "b"], idle: 90))
        scene.show(page: 1, at: t0)
        XCTAssertFalse(scene.idleReturnDue(at: t0.addingTimeInterval(90)))
        XCTAssertTrue(scene.idleReturnDue(at: t0.addingTimeInterval(91)))
        scene.touch(at: t0.addingTimeInterval(60))
        XCTAssertFalse(scene.idleReturnDue(at: t0.addingTimeInterval(120)), "a touch restarts the wait")
        XCTAssertTrue(scene.returnHome(at: t0.addingTimeInterval(200)))
        XCTAssertEqual(scene.pageID, "home")
        XCTAssertFalse(scene.idleReturnDue(at: t0.addingTimeInterval(400)), "already home")
        XCTAssertTrue(scene.idleReturnDue(at: t0.addingTimeInterval(400), overlayOpen: true), "home, but the overview is open")
        XCTAssertFalse(scene.returnHome(at: t0.addingTimeInterval(400)))
        XCTAssertFalse(scene.idleReturnDue(at: t0.addingTimeInterval(450), overlayOpen: true), "the switch restarts the wait")
    }

    func testPageIdleSecOverridesTheDisplaySetting() {
        var scene = PanelScene(hostID: HostID("aa"), now: t0)
        scene.apply(layout(["home", "stay", "quick"], idle: 90, idleSec: ["stay": 0, "quick": 10]))
        scene.show(page: 1, at: t0)
        XCTAssertFalse(scene.idleReturnDue(at: t0.addingTimeInterval(10_000)), "0 stays")
        scene.show(page: 2, at: t0)
        XCTAssertTrue(scene.idleReturnDue(at: t0.addingTimeInterval(11)))
        var never = PanelScene(hostID: HostID("aa"), now: t0)
        never.apply(layout(["home", "b"], idle: 0))
        never.show(page: 1, at: t0)
        XCTAssertFalse(never.idleReturnDue(at: t0.addingTimeInterval(10_000)))
    }
}

/// The widget catalog every slice registers against, and the per-widget keys.
final class WidgetCatalogTests: XCTestCase {
    func testEveryStockTypeOnce() {
        XCTAssertEqual(WidgetCatalog.all.count, 155)
        XCTAssertEqual(Set(WidgetCatalog.all.map(\.type)).count, 155)
        XCTAssertNil(WidgetCatalog.type("hologram"))
        XCTAssertEqual(WidgetCatalog.type("stat")?.slice, .s3)
        XCTAssertEqual(WidgetCatalog.type("trackpad")?.slice, .s7)
    }

    func testIOSExceptionsHaveNoSlice() {
        let exceptions = WidgetCatalog.all.filter { $0.status == .iosException }
        XCTAssertEqual(Set(exceptions.map(\.type)), ["alarm", "phoneapps"])
        XCTAssertTrue(exceptions.allSatisfy { $0.slice == nil })
        XCTAssertTrue(WidgetCatalog.all.filter { $0.status == .supported }.allSatisfy { $0.slice != nil })
    }

    func testEverySliceOwnsTypes() {
        for slice in WidgetSlice.allCases {
            XCTAssertFalse(WidgetCatalog.types(of: slice).isEmpty, "\(slice.rawValue) owns no widget type")
        }
    }

    func testEveryTemplateWidgetIsInTheCatalog() throws {
        let layout = try layoutFixture("stock-0.10.19/config/all-templates.json")
        for page in layout.pages {
            for widget in page.widgets {
                XCTAssertTrue(WidgetCatalog.isKnown(widget.type), "\(page.id)/\(widget.type)")
            }
        }
    }

    func testWidgetKeys() {
        let key = WidgetKey(hostID: HostID("AB12"), pageID: "home", widgetID: "clock")
        XCTAssertEqual(key.agentReference, "home/clock")
        XCTAssertEqual(key.card("c1").agentReference, "home/clock:c1")
        XCTAssertEqual(key.description, "ab12/home/clock")
        XCTAssertNotEqual(key, WidgetKey(hostID: HostID("cd34"), pageID: "home", widgetID: "clock"), "two hosts never share")
    }
}

/// The overview's rules pause: one POST, never retried.
@MainActor
final class RulesPauseTests: XCTestCase {
    func testPauseSendsOnePostAndReadsTheEnd() async throws {
        let body = try Fixture.data("stock-0.10.19/config/rules-pause-200.json")
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in (200, body) }
        let connection = HostConnection(credentials: credentials(hosts: ["10.0.0.2", "10.0.0.3"]),
                                        makeTransport: { _, _ in transport }, identity: .test)
        let until = try await connection.pauseRules(minutes: 60)
        XCTAssertEqual(until, Date(timeIntervalSince1970: 1_796_719_648.698))
        let request = try XCTUnwrap(transport.sentRequests.first)
        XCTAssertEqual(transport.sentRequests.count, 1)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://10.0.0.2:18766/api/rules/pause?minutes=60")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
        XCTAssertNil(request.value(forHTTPHeaderField: "Origin"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-PhoneBox-Device"), ClientIdentity.test.deviceID)

        transport.setHandler { _ in (200, try Fixture.data("stock-0.10.19/config/rules-resume-200.json")) }
        let resumed = try await connection.pauseRules(minutes: 0)
        XCTAssertNil(resumed)
    }

    func testLostAnswerIsNotRetried() async {
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in throw TransportError.timedOut }
        let connection = HostConnection(credentials: credentials(hosts: ["10.0.0.2", "10.0.0.3"]),
                                        makeTransport: { _, _ in transport }, identity: .test)
        do {
            _ = try await connection.pauseRules(minutes: 60)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? HostCommandError, .noAnswer)
        }
        XCTAssertEqual(transport.sentRequests.count, 1, "a command is never sent to a second address")
    }

    func testRefusalIsReported() async {
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in (403, Data()) }
        let connection = HostConnection(credentials: credentials(), makeTransport: { _, _ in transport }, identity: .test)
        do {
            _ = try await connection.pauseRules(minutes: 60)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? HostCommandError, .refused(status: 403))
        }
    }

    func testStateCarriesThePause() throws {
        let state = try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/config/state-rules-paused.json"))
        XCTAssertEqual(state.rulesPaused, 1_796_719_648_698)
        XCTAssertNil(try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/state-200.json")).rulesPaused)
    }
}
