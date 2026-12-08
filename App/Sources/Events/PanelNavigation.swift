import SwiftUI

/// What a widget may do to the panel it is on: see which page is shown and move to another one, as a tap would.
/// Given by `HostPanelView` to its own pages through the environment, so it always acts on the panel (and host)
/// that shows the widget. Navigation state only.
struct PanelNavigation {
    /// The page shown, an index into the layout's pages.
    var current: Int
    /// Shows page `index` (a tap: it counts as a touch).
    var go: (Int) -> Void

    static let none = PanelNavigation(current: 0, go: { _ in })
}

private struct PanelNavigationKey: EnvironmentKey {
    static let defaultValue = PanelNavigation.none
}

extension EnvironmentValues {
    var panelNavigation: PanelNavigation {
        get { self[PanelNavigationKey.self] }
        set { self[PanelNavigationKey.self] = newValue }
    }
}
