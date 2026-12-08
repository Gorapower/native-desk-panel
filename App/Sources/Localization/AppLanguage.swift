import DeskPanelKit
import SwiftUI

// The language the window shows (DS-21). The app follows the system's language (or the one chosen for this app in
// iOS Settings) until it shows a computer whose config selects one (`display.language`, as the PhoneBox panel does);
// then the whole window follows that computer's language, and it follows the system again when it shows none.
// SwiftUI's own texts (`Text("…")`) take it from the environment's locale (`panelLanguage(_:)`), `L(_:)` from
// `Localization.setOverrideLanguage(_:)`; RootView sets both.

enum AppLanguage {
    /// Reads the launch options. Called once at launch.
    static func configure() {
        // `-NDPPseudoLanguage YES`: the pseudo-language truncation check for `L(_:)` texts (AGENTS.md › Localization)
        Localization.pseudoLanguage = UserDefaults.standard.bool(forKey: "NDPPseudoLanguage")
    }
}

extension View {
    /// Shows this view in `language` (an app localization) instead of the system's: its texts, number and date
    /// formats and, for Arabic, right-to-left layout. Nil is the app's own language. The same modifiers either way,
    /// so a change of language keeps the views below and their state.
    func panelLanguage(_ language: String?) -> some View {
        let shown = language ?? Bundle.main.preferredLocalizations.first ?? "en"
        return environment(\.locale, language.map { Locale(identifier: $0) } ?? .autoupdatingCurrent)
            .environment(\.layoutDirection, Localization.isRightToLeft(shown) ? .rightToLeft : .leftToRight)
    }
}
