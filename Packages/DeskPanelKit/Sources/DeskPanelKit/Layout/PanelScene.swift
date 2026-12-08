// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (buildLayout's kept page, goPage,
// the edge-swipe wrap, idleLimit/idleDue and the idle return in tick).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// Which page one window shows of one host's layout, and when it was last touched. Navigation state only: a window
/// owns its scene, and the scene names the host it belongs to. Phase 1 has one window; a second window or split
/// view gets a scene of its own, for the same or another host.
public struct PanelScene: Equatable, Sendable {
    public let hostID: HostID
    /// The page shown, an index into `layout.pages`.
    public private(set) var pageIndex = 0
    /// The id of the page shown, kept so a new layout can stay on it.
    public private(set) var pageID: String?
    /// True until the panel first leaves the page it opened on: until then a new layout opens on the home page
    /// (the first layout may be an older one, and the computer's may name another home page).
    public private(set) var openedOnHome = true
    /// The last touch anywhere on the panel.
    public private(set) var lastTouch: Date
    /// The last automatic switch (idle return); the idle timer counts from the later of the two.
    public private(set) var lastAutomaticSwitch: Date
    public private(set) var layout: PanelLayout?

    public init(hostID: HostID, now: Date = Date()) {
        self.hostID = hostID
        lastTouch = now
        lastAutomaticSwitch = now
    }

    public var page: PanelPage? {
        guard let layout, layout.pages.indices.contains(pageIndex) else { return nil }
        return layout.pages[pageIndex]
    }

    /// Takes a new layout from the host. The page shown stays when it still exists and the panel has left its
    /// opening page; otherwise the panel goes to the home page. Returns true when the page shown changed.
    @discardableResult
    public mutating func apply(_ newLayout: PanelLayout) -> Bool {
        let previous = pageID
        layout = newLayout
        let kept = openedOnHome ? nil : newLayout.pages.firstIndex { $0.id == previous }
        pageIndex = kept ?? newLayout.homeIndex
        pageID = newLayout.pages[pageIndex].id
        return pageID != previous
    }

    /// Shows page `index` (clamped to the pages there are). A move by the user (a swipe, a dot, a tile in the
    /// overview) counts as a touch.
    public mutating func show(page index: Int, byUser: Bool = true, at now: Date = Date()) {
        guard let layout, !layout.pages.isEmpty else { return }
        let target = min(max(0, index), layout.pages.count - 1)
        if byUser { lastTouch = now }
        guard target != pageIndex || pageID != layout.pages[target].id else { return }
        pageIndex = target
        pageID = layout.pages[target].id
        openedOnHome = false
    }

    /// The page after `pageIndex`, wrapping from the last page to the first.
    public var nextIndex: Int {
        guard let count = layout?.pages.count, count > 0 else { return 0 }
        return (pageIndex + 1) % count
    }

    /// The page before `pageIndex`, wrapping from the first page to the last.
    public var previousIndex: Int {
        guard let count = layout?.pages.count, count > 0 else { return 0 }
        return (pageIndex - 1 + count) % count
    }

    public mutating func touch(at now: Date = Date()) {
        lastTouch = now
    }

    /// Whether the idle return is due: the page's idle limit (its own `idleSec`, else `display.idleReturnSec`) has
    /// passed since the last touch or automatic switch, and the panel is away from home or shows an overlay.
    public func idleReturnDue(at now: Date, overlayOpen: Bool = false) -> Bool {
        guard let layout else { return false }
        let limit = layout.idleLimit(forPage: pageIndex)
        guard limit > 0 else { return false }
        let since = max(lastTouch, lastAutomaticSwitch)
        return now.timeIntervalSince(since) > TimeInterval(limit) && (pageIndex != layout.homeIndex || overlayOpen)
    }

    /// Returns home after the idle limit. Returns true when the page changed. The caller closes any overlay.
    @discardableResult
    public mutating func returnHome(at now: Date = Date()) -> Bool {
        guard let layout else { return false }
        lastAutomaticSwitch = now
        let home = layout.homeIndex
        guard home != pageIndex else { return false }
        show(page: home, byUser: false, at: now)
        return true
    }
}
