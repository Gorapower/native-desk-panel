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
                            .prominentButton()
                    }
                } else if horizontalSizeClass == .regular && verticalSizeClass == .regular {
                    sideBySide(shown, order: order)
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

    /// iPad: cards side by side, as many columns as fit (at most one per computer), those in a row equally tall.
    private func sideBySide(_ shown: [HostConnection], order: [HostID]) -> some View {
        ScrollView {
            EvenGrid(minimum: 340) {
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
        let rows = VStack(spacing: 0) {
            ForEach(shown) { connection in
                HostOverviewRow(connection: connection, selected: connection.id == focused.id) {
                    focusRaw = connection.id.rawValue
                }
            }
        }
        .padding(6)
        .widgetCard()
        let card = HostOverviewCard(connection: focused, registry: registry, place: place(focused.id, in: order),
                                    open: open, customize: customize)
            .id(ObjectIdentifier(focused))
        if landscape {
            HStack(alignment: .top, spacing: 16) {
                ScrollView { rows.padding(.vertical, 12) }
                    .frame(width: 320)
                ScrollView { card.padding(.vertical, 12) }
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier("overview-compact")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    rows
                    card
                }
                .padding(16)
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

/// One computer in a line: status, what waits for the user, how old the data is, CPU and memory. The numbers keep
/// their columns from row to row, and move under the name at accessibility text sizes.
struct HostOverviewRow: View {
    let connection: HostConnection
    let selected: Bool
    let select: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let overview = connection.overview(at: context.date)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            Button(action: select) {
                layout {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        StatusDot(phase: overview.phase)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(verbatim: overview.name).fontWeight(.semibold).lineLimit(1)
                                if overview.attentionCount > 0 { AttentionCount(count: overview.attentionCount) }
                            }
                            Text(OverviewText.freshness(overview, now: context.date, short: true))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 12) {
                        OverviewMiniValue(title: L("CPU"), value: overview.metrics.cpu.map(Format.percent))
                        OverviewMiniValue(title: L("RAM"), value: overview.metrics.memoryFraction.map { Format.percent($0 * 100) })
                    }
                    .foregroundStyle(overview.isStale ? .secondary : .primary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(minHeight: 52)
                .background(selected ? Color(.tertiarySystemFill) : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("overview-row-\(overview.name)")
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

/// How many things wait for the user on a computer.
struct AttentionCount: View {
    let count: Int
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        Image(systemName: count <= 50 ? "\(count).circle.fill" : "ellipsis.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(prominence == .increased ? AnyShapeStyle(Color("AccentColor")) : AnyShapeStyle(.white),
                             prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(.orange))
            .accessibilityLabel(L("\(count) waiting for you"))
    }
}

private struct OverviewMiniValue: View {
    let title: String
    let value: String?
    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 44

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(verbatim: value ?? "–").font(.subheadline.monospacedDigit().weight(.semibold))
            Text(verbatim: title).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(minWidth: width, alignment: .trailing)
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

    /// The color of its symbol and chart, as on the pages' system widgets.
    var tint: Color {
        switch self {
        case .cpu: return .blue
        case .memory: return .teal
        case .gpu: return .purple
        case .temperature: return .red
        case .network: return .green
        case .disk: return .indigo
        case .uptime: return .gray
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
