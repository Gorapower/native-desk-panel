import Foundation

/// The Computers widget (`pcswitch`): the computers this phone is paired with, one tap to show another one in this
/// window (like the computer menu in the title). Switching is offered only with two or more computers, as upstream
/// (`www/widgets/pc.js` `W.pcswitch`). The widget only changes the window's `HostPicker`; it sends nothing.
public struct ComputerSwitchOptions: Equatable, Sendable {
    public enum Title: Equatable, Sendable {
        /// No `title` option: the stock default, "Computers".
        case standard
        /// `title` is empty: no title line.
        case none
        /// The title the computer's editor saved (user content, shown as written).
        case custom(String)
    }

    public var title: Title

    public init(_ options: JSONValue) {
        switch options["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case nil: title = .standard
        case ""?: title = .none
        case let text?: title = .custom(text)
        }
    }

    /// Whether the widget's cells are too few for the titled list (the stock minimum is 2 × 1): it then shows a single
    /// menu button (or the pairing button) instead.
    public static func isCompact(_ place: GridRect) -> Bool { place.h < 2 || place.w < 3 }

    /// Whether the widget shows buttons to switch, for these paired computers.
    public static func offersSwitching(_ choices: [HostPicker.Choice]) -> Bool { choices.count >= 2 }
}
