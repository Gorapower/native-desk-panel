// Ported from PhoneBox `android/app/src/main/assets/www/grid.js` (gridForViewport, designGrid, placeWidget,
// portraitSize, portraitLayout, uprightPlace, landscapePlace, hasUprightLayout) and `main.js` (pageLayout).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// The cells of a page on one screen.
public struct GridSpec: Equatable, Sendable {
    public var cols: Int
    public var rows: Int
    /// More than 6 rows (a tablet with "More rows on a tablet"), or 12 upright columns on such a tablet.
    public var tablet: Bool
    /// The screen is held upright (taller than 1.05 × its width).
    public var portrait: Bool

    public init(cols: Int, rows: Int, tablet: Bool, portrait: Bool) {
        self.cols = cols
        self.rows = rows
        self.tablet = tablet
        self.portrait = portrait
    }
}

/// The grid rules every page follows. Pages are drawn on the computer for a 12 × 6 landscape phone; a tablet can
/// get extra rows, and upright screens either pack the widgets into columns or use the page's own upright layout.
/// Sizes are in points (the upstream panel uses CSS pixels, which match Android dp and iOS points).
public enum PanelGrid {
    public static let phoneCols = 12
    public static let phoneRows = 6
    /// The desktop editor's canvas (752 × 333): the shape of a 12 × 6 page on a landscape phone.
    public static let phoneAspect = 752.0 / 333.0
    /// The shorter side from which a screen counts as a tablet.
    public static let tabletMinSide = 600.0
    /// The tallest grid a page can be saved as.
    public static let maxRows = 18
    /// Page padding the aspect is measured without: 14 pt each side, 10 pt top, 17 pt bottom.
    public static let padX = 28.0
    public static let padY = 27.0
    /// A page's own upright layout is a 6 × 12 grid.
    public static let uprightCols = 6
    public static let uprightRows = 12

    /// The grid for a page area of `width` × `height` points.
    public static func forViewport(width: Double, height: Double, tabletRows: Bool) -> GridSpec {
        let w = max(1, width.isFinite ? width : 1)
        let h = max(1, height.isFinite ? height : 1)
        let portrait = h > w * 1.05
        let tablet = tabletRows && min(w, h) >= tabletMinSide
        // Upright: columns that keep a cell about as wide as on a landscape phone; a tablet has room for all 12.
        if portrait { return GridSpec(cols: tablet ? phoneCols : 6, rows: phoneRows, tablet: tablet, portrait: true) }
        if !tablet { return GridSpec(cols: phoneCols, rows: phoneRows, tablet: false, portrait: false) }
        let aspect = max(1, w - padX) / max(1, h - padY)
        if aspect >= phoneAspect * 0.92 { return GridSpec(cols: phoneCols, rows: phoneRows, tablet: false, portrait: false) }
        let rows = max(phoneRows, min(maxRows, Int(jsRound(Double(phoneRows) * phoneAspect / aspect))))
        return GridSpec(cols: phoneCols, rows: rows, tablet: rows > phoneRows, portrait: false)
    }

    /// The landscape grid of this screen, also while it is held upright.
    public static func design(width: Double, height: Double, tabletRows: Bool) -> GridSpec {
        let w = max(1, width.isFinite ? width : 1)
        let h = max(1, height.isFinite ? height : 1)
        return forViewport(width: max(w, h), height: min(w, h), tabletRows: tabletRows)
    }

    /// Where a widget sits on a `cols` × `rows` landscape page, cut to the page; nil when it starts outside it (a
    /// tablet row on a phone).
    public static func place(_ widget: PanelWidget, cols: Int, rows: Int) -> GridRect? {
        guard widget.x < cols, widget.y < rows else { return nil }
        return GridRect(x: widget.x, y: widget.y, w: min(widget.w, cols - widget.x), h: min(widget.h, rows - widget.y))
    }

    /// The landscape place, or nil when the widget is left off landscape or off this grid.
    public static func landscapePlace(_ widget: PanelWidget, cols: Int, rows: Int) -> GridRect? {
        widget.landscapeHidden ? nil : place(widget, cols: cols, rows: rows)
    }

    /// A widget's size when packed upright into `cols` columns: one wider than the columns keeps its area, as narrow
    /// as the columns and taller (12 × 4 on six columns becomes 6 × 8).
    public static func portraitSize(_ widget: PanelWidget, cols: Int) -> (w: Int, h: Int) {
        let w = max(1, widget.w), h = max(1, widget.h)
        if w <= cols { return (w, h) }
        return (cols, Int((Double(w * h) / Double(cols)).rounded(.up)))
    }

    /// Packs widgets in reading order (by row, then column) into `cols` columns, each at the first free place.
    /// Returns each placed widget's position by its index in `widgets`, and the rows used (at least 12).
    public static func portraitPack(_ widgets: [PanelWidget], cols: Int) -> (positions: [Int: GridRect], rows: Int) {
        let cols = max(1, cols)
        var occupied: [[Bool]] = []
        var positions: [Int: GridRect] = [:]
        func free(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> Bool {
            for r in y..<(y + h) where r < occupied.count {
                for c in x..<(x + w) where occupied[r][c] { return false }
            }
            return true
        }
        func take(_ x: Int, _ y: Int, _ w: Int, _ h: Int) {
            while occupied.count < y + h { occupied.append(Array(repeating: false, count: cols)) }
            for r in y..<(y + h) { for c in x..<(x + w) { occupied[r][c] = true } }
        }
        let order = widgets.indices.sorted { a, b in
            let wa = widgets[a], wb = widgets[b]
            if wa.y != wb.y { return wa.y < wb.y }
            if wa.x != wb.x { return wa.x < wb.x }
            return a < b // stable, like Array.prototype.sort
        }
        for index in order {
            let size = portraitSize(widgets[index], cols: cols)
            guard size.w <= cols else { continue }
            search: for y in 0..<200 {
                for x in 0...(cols - size.w) where free(x, y, size.w, size.h) {
                    take(x, y, size.w, size.h)
                    positions[index] = GridRect(x: x, y: y, w: size.w, h: size.h)
                    break search
                }
            }
        }
        return (positions, max(12, occupied.count))
    }

    /// Where a widget sits on its page's own 6 × 12 upright layout: rounded and kept inside the grid; nil when it
    /// has no place there or a value is not a number.
    public static func uprightPlace(_ widget: PanelWidget) -> GridRect? {
        guard let u = widget.upright, let x = u.x, let y = u.y, let w = u.w, let h = u.h,
              [x, y, w, h].allSatisfy(\.isFinite) else { return nil }
        func clamp(_ v: Double, _ low: Int, _ high: Int) -> Int { Int(min(Double(high), max(Double(low), jsRound(v)))) }
        let ww = clamp(w, 1, uprightCols), hh = clamp(h, 1, uprightRows)
        return GridRect(x: clamp(x, 0, uprightCols - ww), y: clamp(y, 0, uprightRows - hh), w: ww, h: hh)
    }

    /// The page uses its own upright layout: it is marked upright and at least one widget of a known type has a
    /// usable upright place. Older pages without places keep automatic packing.
    public static func hasUprightLayout(_ page: PanelPage, isKnown: (String) -> Bool) -> Bool {
        page.upright && page.widgets.contains { isKnown($0.type) && uprightPlace($0) != nil }
    }

    /// JavaScript's `Math.round`: halves go up (towards +∞).
    static func jsRound(_ value: Double) -> Double {
        (value + 0.5).rounded(.down)
    }
}

/// Where each widget of one page goes on one screen.
public struct PageArrangement: Equatable, Sendable {
    public enum Mode: String, Equatable, Sendable {
        /// The page as drawn: 12 columns, 6 rows or the tablet's rows.
        case landscape
        /// Upright, packed automatically from the landscape sizes.
        case autoPortrait
        /// Upright, the page's own 6 × 12 layout.
        case upright
    }

    public struct Item: Equatable, Sendable, Identifiable {
        public var widget: PanelWidget
        public var rect: GridRect
        public var id: String { widget.id }
    }

    public var mode: Mode
    public var cols: Int
    public var rows: Int
    /// The widgets shown, in page order. Widgets with no place on this screen are left out.
    public var items: [Item]

    /// Arranges `page` for a page area of `width` × `height` points. `isKnown` tells which widget types exist
    /// (only those count towards a page's own upright layout).
    public init(page: PanelPage, width: Double, height: Double, tabletRows: Bool, isKnown: (String) -> Bool) {
        let viewport = PanelGrid.forViewport(width: width, height: height, tabletRows: tabletRows)
        let designed = PanelGrid.design(width: width, height: height, tabletRows: tabletRows)
        if !viewport.portrait {
            mode = .landscape
            cols = designed.cols
            rows = designed.rows
            items = page.widgets.compactMap { w in
                PanelGrid.landscapePlace(w, cols: designed.cols, rows: designed.rows).map { Item(widget: w, rect: $0) }
            }
        } else if PanelGrid.hasUprightLayout(page, isKnown: isKnown) {
            mode = .upright
            cols = PanelGrid.uprightCols
            rows = PanelGrid.uprightRows
            items = page.widgets.compactMap { w in PanelGrid.uprightPlace(w).map { Item(widget: w, rect: $0) } }
        } else {
            // Automatic upright uses the landscape sizes, including widgets left off landscape on purpose.
            mode = .autoPortrait
            let onGrid = page.widgets.filter { PanelGrid.place($0, cols: designed.cols, rows: designed.rows) != nil }
            let packed = PanelGrid.portraitPack(onGrid, cols: viewport.cols)
            cols = viewport.cols
            rows = packed.rows
            items = onGrid.indices.compactMap { i in packed.positions[i].map { Item(widget: onGrid[i], rect: $0) } }
        }
    }
}
