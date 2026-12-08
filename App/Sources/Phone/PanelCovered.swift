import SwiftUI

private struct PanelCoveredKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The night screen covers this host's pages: widgets that use the microphone (or a camera) stop, since a view
    /// under an overlay still counts as on screen.
    var panelCovered: Bool {
        get { self[PanelCoveredKey.self] }
        set { self[PanelCoveredKey.self] = newValue }
    }
}
