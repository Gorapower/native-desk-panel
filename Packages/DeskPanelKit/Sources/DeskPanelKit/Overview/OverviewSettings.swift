import Foundation

/// How one computer appears in the All Computers overview: its favorite actions, the metric tiles shown, whether it
/// is hidden and its place among the cards. Phone-side settings, never sent to the agent, kept in that host's own
/// `HostLocalStore` (so they go when the computer is forgotten and two computers never share them).
public struct OverviewHostSettings: Codable, Equatable, Sendable {
    /// The host local store key.
    public static let storeKey = "overview.settings"
    /// At most this many favorite actions per computer.
    public static let maxFavorites = 6

    /// Shortcut ids (`config.shortcuts[].id`) in the order the user added them. Empty until the user picks some: the
    /// overview never offers a computer's shortcuts as actions on its own.
    public var favorites: [String]
    /// The metric tiles, in `OverviewMetric` order.
    public var metrics: [OverviewMetric]
    /// Left out of the overview (still paired and running).
    public var hidden: Bool
    /// The card's place among the shown cards; nil keeps pairing order.
    public var position: Int?

    public init(favorites: [String] = [], metrics: [OverviewMetric] = OverviewMetric.standard, hidden: Bool = false,
                position: Int? = nil) {
        self.favorites = favorites
        self.metrics = metrics
        self.hidden = hidden
        self.position = position
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        favorites = (try? c.decodeIfPresent([String].self, forKey: .favorites)) ?? []
        // a metric a later build adds and this one does not know is dropped, not the whole record
        let raw = (try? c.decodeIfPresent([String].self, forKey: .metrics)) ?? nil
        metrics = raw.map { $0.compactMap(OverviewMetric.init(rawValue:)) } ?? OverviewMetric.standard
        hidden = (try? c.decodeIfPresent(Bool.self, forKey: .hidden)) ?? false
        position = (try? c.decodeIfPresent(Int.self, forKey: .position)) ?? nil
    }

    /// The favorite keys the computer still offers, in the user's order (a shortcut removed on the computer drops
    /// out; its id stays in case it comes back).
    public func favoriteKeys(in all: [PanelShortcut]) -> [PanelShortcut] {
        favorites.compactMap { id in all.first { $0.id == id } }
    }

    public func isFavorite(_ id: String) -> Bool { favorites.contains(id) }

    /// Adds a shortcut to the favorites (at the end) or removes it. Returns false when the list is full. With
    /// `offered` (the computer's shortcut ids), favorites it no longer offers are dropped first, so they do not keep
    /// slots the user cannot see.
    @discardableResult
    public mutating func toggleFavorite(_ id: String, offered: [String]? = nil) -> Bool {
        if let offered { favorites.removeAll { !offered.contains($0) } }
        if let index = favorites.firstIndex(of: id) {
            favorites.remove(at: index)
            return true
        }
        guard favorites.count < Self.maxFavorites else { return false }
        favorites.append(id)
        return true
    }

    /// Shows or hides one metric tile; the tiles keep `OverviewMetric`'s order.
    public mutating func toggleMetric(_ metric: OverviewMetric) {
        var set = Set(metrics)
        if set.contains(metric) { set.remove(metric) } else { set.insert(metric) }
        metrics = OverviewMetric.allCases.filter(set.contains)
    }
}

extension HostLocalStore {
    /// This host's overview settings (defaults until the user changes something).
    public var overviewSettings: OverviewHostSettings {
        get { value(OverviewHostSettings.self, for: OverviewHostSettings.storeKey) ?? OverviewHostSettings() }
        set { set(newValue, for: OverviewHostSettings.storeKey) }
    }
}

/// The order of the overview's cards. Each host keeps only its own place (`OverviewHostSettings.position`); this puts
/// them together: placed cards by place, the rest after them in pairing order.
public enum OverviewArrangement {
    /// The shown hosts in card order (`hosts` in pairing order).
    public static func order(_ hosts: [(id: HostID, settings: OverviewHostSettings)]) -> [HostID] {
        hosts.enumerated()
            .filter { !$0.element.settings.hidden }
            .sorted { a, b in
                let pa = a.element.settings.position ?? Int.max, pb = b.element.settings.position ?? Int.max
                return pa != pb ? pa < pb : a.offset < b.offset
            }
            .map(\.element.id)
    }

    /// The places that move `id` by `offset` cards (−1 earlier, +1 later) among the shown hosts: every shown host
    /// gets its place in the new order, so each one's own record is enough to restore it. Empty when it cannot move.
    public static func move(_ id: HostID, by offset: Int,
                            in hosts: [(id: HostID, settings: OverviewHostSettings)]) -> [HostID: Int] {
        var ids = order(hosts)
        guard let from = ids.firstIndex(of: id) else { return [:] }
        let to = from + offset
        guard ids.indices.contains(to), to != from else { return [:] }
        ids.remove(at: from)
        ids.insert(id, at: to)
        return Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
    }
}

extension HostRegistry {
    /// The hosts the overview shows, in card order, each from its own store.
    public var overviewOrder: [HostID] {
        OverviewArrangement.order(connections.map { ($0.id, $0.localStore.overviewSettings) })
    }

    /// Paired hosts the user hid from the overview, in pairing order.
    public var overviewHidden: [HostID] {
        connections.filter { $0.localStore.overviewSettings.hidden }.map(\.id)
    }

    /// Moves one card earlier (−1) or later (+1); each shown host's place is written to its own store.
    public func moveInOverview(_ id: HostID, by offset: Int) {
        let places = OverviewArrangement.move(id, by: offset, in: connections.map { ($0.id, $0.localStore.overviewSettings) })
        for (host, place) in places {
            guard let store = connection(for: host)?.localStore else { continue }
            var settings = store.overviewSettings
            settings.position = place
            store.overviewSettings = settings
        }
    }
}
