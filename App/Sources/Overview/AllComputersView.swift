import DeskPanelKit
import SwiftUI

/// All Computers (P2): every paired computer's live status at once, each card bound to its own `HostConnection`.
///
/// iPad (regular width and height): the cards sit side by side, two to a row for two computers, more rows for more.
/// iPhone: a compact row per computer, and one computer's full card at a time below it (portrait) or beside it
/// (landscape). The overview never fails over: a computer that stops answering keeps its card, marked with the time
/// of its last update, and nothing is shown or sent in its place. Tapping Open shows that computer's own pages.
struct AllComputersView: View {
    let registry: HostRegistry
    /// Shows one computer's pages in this window.
    let open: (HostID) -> Void
    let pair: () -> Void
    /// iPhone: the computer whose full card is shown (navigation state of this window only).
    @SceneStorage("overviewFocus") private var focusRaw: String?
    /// The computer whose overview settings are open.
    @State private var customizing: CustomizedHost?

    private struct CustomizedHost: Identifiable {
        let id: HostID
    }
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let order = registry.overviewOrder
        let shown = order.compactMap { registry.connection(for: $0) }
        GeometryReader { proxy in
            Group {
                if shown.isEmpty {
                    ContentUnavailableView {
                        Label("No Computers Shown", systemImage: "eye.slash")
                    } description: {
                        Text("Every paired computer is hidden from All Computers.")
                    } actions: {
                        Button("Show All") { showAll() }
                            .buttonStyle(.borderedProminent)
                    }
                } else if horizontalSizeClass == .regular && verticalSizeClass == .regular {
                    sideBySide(shown, order: order, width: proxy.size.width)
                } else {
                    compact(shown, order: order, landscape: proxy.size.width > proxy.size.height)
                }
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .sheet(item: $customizing) { host in
            if let connection = registry.connection(for: host.id) {
                OverviewSettingsSheet(connection: connection)
            }
        }
        .navigationTitle("All Computers")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                let hidden = registry.overviewHidden.compactMap { registry.connection(for: $0) }
                if !hidden.isEmpty {
                    Menu {
                        ForEach(hidden) { connection in
                            Button(L("Show \(connection.credentials.name)")) { setHidden(false, connection) }
                        }
                    } label: {
                        Label(L("Hidden: \(hidden.count)"), systemImage: "eye.slash")
                    }
                    .accessibilityIdentifier("overview-hidden-menu")
                }
                Button(action: pair) {
                    Label("Pair a Computer", systemImage: "plus")
                }
            }
        }
    }

    /// iPad: cards side by side, as many columns as fit (at most one per computer).
    private func sideBySide(_ shown: [HostConnection], order: [HostID], width: CGFloat) -> some View {
        let fit = max(1, Int((width - 32) / 340))
        let columns = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: min(shown.count, fit))
        return ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                ForEach(shown) { connection in
                    HostOverviewCard(connection: connection, registry: registry, place: place(connection.id, in: order),
                                     open: open, customize: customize)
                        .id(ObjectIdentifier(connection))
                }
            }
            .padding(16)
        }
        .accessibilityIdentifier("overview-side-by-side")
    }

    /// iPhone: every computer as a compact row, one computer's full card at a time.
    @ViewBuilder
    private func compact(_ shown: [HostConnection], order: [HostID], landscape: Bool) -> some View {
        let focused = shown.first { $0.id.rawValue == focusRaw } ?? shown[0]
        let rows = VStack(spacing: 8) {
            ForEach(shown) { connection in
                HostOverviewRow(connection: connection, selected: connection.id == focused.id) {
                    focusRaw = connection.id.rawValue
                }
            }
        }
        let card = HostOverviewCard(connection: focused, registry: registry, place: place(focused.id, in: order),
                                    open: open, customize: customize)
            .id(ObjectIdentifier(focused))
        if landscape {
            HStack(alignment: .top, spacing: 12) {
                ScrollView { rows.padding(.vertical, 12) }
                    .frame(width: 320)
                ScrollView { card.padding(.vertical, 12) }
            }
            .padding(.horizontal, 12)
            .accessibilityIdentifier("overview-compact")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    rows
                    card
                }
                .padding(12)
            }
            .accessibilityIdentifier("overview-compact")
        }
    }

    private func customize(_ id: HostID) {
        customizing = CustomizedHost(id: id)
    }

    private func place(_ id: HostID, in order: [HostID]) -> HostOverviewCard.Place {
        let index = order.firstIndex(of: id) ?? 0
        return HostOverviewCard.Place(canMoveEarlier: index > 0, canMoveLater: index < order.count - 1)
    }

    private func showAll() {
        for id in registry.overviewHidden {
            if let connection = registry.connection(for: id) { setHidden(false, connection) }
        }
    }

    private func setHidden(_ hidden: Bool, _ connection: HostConnection) {
        var settings = connection.localStore.overviewSettings
        settings.hidden = hidden
        connection.localStore.overviewSettings = settings
    }
}

// MARK: - Compact row (iPhone)

/// One computer in a line: status, CPU and memory, what waits for the user, and how old the data is.
struct HostOverviewRow: View {
    let connection: HostConnection
    let selected: Bool
    let select: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let overview = connection.overview(at: context.date)
            Button(action: select) {
                HStack(spacing: 10) {
                    StatusDot(phase: overview.phase)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: overview.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(OverviewText.freshness(overview, now: context.date, short: true))
                            .font(.caption2)
                            .foregroundStyle(overview.isStale ? overview.phase.color : .secondary)
                            .lineLimit(1)
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 6)
                    if let cpu = overview.metrics.cpu {
                        OverviewMiniValue(title: L("CPU"), value: Format.percent(cpu))
                    }
                    if let memory = overview.metrics.memoryFraction {
                        OverviewMiniValue(title: L("RAM"), value: Format.percent(memory * 100))
                    }
                    if overview.attentionCount > 0 {
                        Text(verbatim: "\(overview.attentionCount)")
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.orange, in: Capsule())
                            .accessibilityLabel(L("\(overview.attentionCount) waiting for you"))
                    }
                }
                .opacity(overview.isStale ? 0.75 : 1)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("overview-row-\(overview.name)")
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

private struct OverviewMiniValue: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(verbatim: value).font(.subheadline.monospacedDigit().weight(.medium))
            Text(verbatim: title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(minWidth: 40, alignment: .trailing)
    }
}

// MARK: - Texts shared by the row and the card

enum OverviewText {
    /// How fresh the card's data is: live, or since when it has not changed, and why.
    static func freshness(_ overview: HostOverview, now: Date, short: Bool = false) -> String {
        let since = overview.updatedAt.map { time($0) }
        let age = overview.updatedAt.map { Format.age(now.timeIntervalSince($0)) }
        switch overview.phase {
        case .connecting:
            return L("Connecting…")
        case .online:
            guard let since else { return L("Live") }
            return short ? L("Live") : L("Live · updated \(since)")
        case .stale, .offline:
            let state = overview.phase.title
            guard let since, let age else { return L("\(state) · no data yet") }
            return short ? L("\(state) · \(since)") : L("\(state) · last update \(since) (\(age) ago)")
        case .unauthorized:
            return L("Not authorized · pair it again")
        }
    }

    static func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .standard).locale(Localization.locale))
    }

    static func route(_ route: HostRoute?) -> String? {
        switch route {
        case .cable: return L("USB cable")
        case let .network(address): return L("Wi-Fi \(address)")
        case nil: return nil
        }
    }
}

extension OverviewMetric {
    var title: String {
        switch self {
        case .cpu: return L("CPU")
        case .memory: return L("Memory")
        case .gpu: return L("GPU")
        case .temperature: return L("Temperature")
        case .network: return L("Network")
        case .disk: return L("Disk")
        case .uptime: return L("Uptime")
        }
    }

    var systemImage: String {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .gpu: return "rectangle.3.group"
        case .temperature: return "thermometer.medium"
        case .network: return "arrow.up.arrow.down"
        case .disk: return "internaldrive"
        case .uptime: return "clock"
        }
    }
}
