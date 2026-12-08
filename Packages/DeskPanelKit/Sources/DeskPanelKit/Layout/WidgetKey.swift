import Foundation

/// Identifies one widget of one host: `HostID / pageID / widgetID`, with `:cardID` for a Smart Stack card. Keys every
/// piece of phone-local widget state (timers, counters, inbox, the selected player) so two computers, or two pages
/// of one computer, never share it.
public struct WidgetKey: Hashable, Sendable, CustomStringConvertible {
    public let hostID: HostID
    public let pageID: String
    public let widgetID: String
    /// The card inside a Smart Stack, when the widget is one.
    public let cardID: String?

    public init(hostID: HostID, pageID: String, widgetID: String, cardID: String? = nil) {
        self.hostID = hostID
        self.pageID = pageID
        self.widgetID = widgetID
        self.cardID = cardID
    }

    /// A Smart Stack card of this widget.
    public func card(_ id: String) -> WidgetKey {
        WidgetKey(hostID: hostID, pageID: pageID, widgetID: widgetID, cardID: id)
    }

    /// `<pageId>/<widgetId>` or `<pageId>/<stackId>:<cardId>`: the agent's `widget=` parameter for per-widget calls.
    public var agentReference: String {
        "\(pageID)/\(widgetID)" + (cardID.map { ":\($0)" } ?? "")
    }

    /// A stable string for storage keys (`UserDefaults`, file names).
    public var description: String {
        "\(hostID.rawValue)/\(agentReference)"
    }
}
