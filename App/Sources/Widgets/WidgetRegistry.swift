import DeskPanelKit
import SwiftUI

/// Everything a widget view is given. A widget acts on `connection` (its host) and nothing else: there is no
/// "current host". Phone-local state is keyed by `key`, so two hosts, or two copies of a widget, never share it.
struct WidgetContext {
    /// The host whose page shows this widget.
    let connection: HostConnection
    let page: PanelPage
    let widget: PanelWidget
    /// `HostID / pageID / widgetID`.
    let key: WidgetKey
    /// The widget's cells on this screen and how the page is arranged (landscape, packed upright, own upright).
    let place: GridRect
    let mode: PageArrangement.Mode

    /// The host's live data: `state`, `config`, `push`, `work`, `approvals`, `quotas`, events.
    @MainActor var session: HostSession { connection.session }
    /// Phone-local state of this host (timers, counters, inbox, selected player), removed when the host is forgotten.
    /// Store this widget's values under `key.agentReference`.
    @MainActor var localStore: HostLocalStore { connection.localStore }
    /// The widget's options as the computer saved them (`widgets[].options`).
    var options: JSONValue { widget.options }
    var catalogEntry: WidgetType? { WidgetCatalog.type(widget.type) }
}

/// How one widget type renders. A slice adds one per type it builds, in its own file under `Registry/`.
struct WidgetRegistration {
    let type: String
    /// The widget draws its own background and shape instead of the standard card.
    let bare: Bool
    let makeView: @MainActor (WidgetContext) -> AnyView

    init<Content: View>(_ type: String, bare: Bool = false,
                        @ViewBuilder view: @escaping @MainActor (WidgetContext) -> Content) {
        self.type = type
        self.bare = bare
        makeView = { AnyView(view($0)) }
    }
}

/// The registrations of one slice. Each slice owns one group, declared in its own file under `Registry/`.
struct WidgetRegistryGroup {
    let slice: WidgetSlice
    let entries: [WidgetRegistration]
}

/// Looks up how a widget type renders. A type with no registration yet renders as a placeholder card; a type the
/// catalog does not know (a newer agent) renders as "not supported yet".
enum WidgetRegistry {
    /// One group per widget slice. S2 owns this list; slices edit only their own group's file.
    static let groups: [WidgetRegistryGroup] = [
        .systemWidgets,           // S3  Registry/System.swift
        .timeAndPersonalWidgets,  // S4  Registry/TimeAndPersonal.swift
        .mediaWidgets,            // S5  Registry/Media.swift
        .deckWidgets,             // S6  Registry/Deck.swift
        .trackpadWidgets,         // S7  Registry/Trackpad.swift
        .aiWidgets,               // S8  Registry/AI.swift
        .integrationWidgets,      // S9  Registry/Integrations.swift
        .streamingWidgets,        // S10 Registry/Streaming.swift
        .webWidgets,              // S11 Registry/Web.swift
        .stackWidgets,            // S12 Registry/Stack.swift
        .computerWidgets,         // S14 Registry/Computers.swift
        .phoneWidgets,            // S16 Registry/Phone.swift
    ]

    static let byType: [String: WidgetRegistration] = {
        var all: [String: WidgetRegistration] = [:]
        for group in groups {
            for entry in group.entries where all[entry.type] == nil { all[entry.type] = entry }
        }
        return all
    }()

    static func registration(for type: String) -> WidgetRegistration? { byType[type] }
}
