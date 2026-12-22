import DeskPanelKit
import SwiftUI

/// One computer's card in All Computers: connection status, key metrics, what waits for the user, its favorite
/// actions, and the way to its own pages. Everything on it reads and acts on `connection` only; its actions go
/// through this card's own `TargetedActionRunner`, which can reach no other computer.
struct HostOverviewCard: View {
    let connection: HostConnection
    let registry: HostRegistry
    let place: Place
    let open: (HostID) -> Void
    /// Opens this computer's overview settings (held by the overview, which outlives a card replaced meanwhile).
    let customize: (HostID) -> Void

    struct Place {
        var canMoveEarlier: Bool
        var canMoveLater: Bool
    }

    /// The host's own runner (`HostConnection.actions`): it outlives this card, which the iPhone redraws per selection.
    private var runner: TargetedActionRunner { connection.actions }
    /// The favorite waiting for the user's confirmation, with the computer it was tapped for.
    @State private var confirming: Pending?
    /// Two metrics side by side on an iPhone, one under the other at the largest text sizes; favorites the same.
    @ScaledMetric(relativeTo: .title3) private var metricWidth: CGFloat = 112
    @ScaledMetric(relativeTo: .subheadline) private var favoriteWidth: CGFloat = 130
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    private struct Pending: Identifiable {
        let action: TargetedAction
        let label: String
        let computer: String
        var id: String { action.id }
    }

    init(connection: HostConnection, registry: HostRegistry, place: Place, open: @escaping (HostID) -> Void,
         customize: @escaping (HostID) -> Void) {
        self.connection = connection
        self.registry = registry
        self.place = place
        self.open = open
        self.customize = customize
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let overview = connection.overview(at: context.date)
            let settings = connection.localStore.overviewSettings
            VStack(alignment: .leading, spacing: 0) {
                header(overview, now: context.date)
                    .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 6))
                metrics(overview, settings: settings)
                    .opacity(overview.isStale ? 0.75 : 1)
                    .saturation(overview.isStale ? 0.2 : 1)
                    .padding([.horizontal, .bottom], 16)
                separator
                attention(overview)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                separator
                actions(overview, settings: settings, now: context.date)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                Spacer(minLength: 0)
                separator
                openRow(overview)
            }
            .widgetCard()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("overview-card-\(overview.name)")
        }
        .confirmationDialog(confirming.map { L("Run “\($0.label)” on \($0.computer)?") } ?? "",
                            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible, presenting: confirming) { pending in
            Button(L("Run on \(pending.computer)")) {
                let action = pending.action
                Task { await runner.run(action) }
            }
            .accessibilityIdentifier("overview-confirm-run")
            Button("Cancel", role: .cancel) {}
        } message: { pending in
            Text(L("It runs once on \(pending.computer) only. If \(pending.computer) does not answer, it is not sent anywhere else."))
        }
    }

    /// Between two parts of the card, as between two rows of a list.
    private var separator: some View { Divider().padding(.leading, 16) }

    /// The way to this computer's pages: the card's last row.
    private func openRow(_ overview: HostOverview) -> some View {
        Button {
            open(connection.id)
        } label: {
            HStack {
                Label(L("Open \(overview.name)"), systemImage: "rectangle.grid.2x2").foregroundStyle(.tint)
                Spacer(minLength: 8)
                disclosure
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("overview-open-\(overview.name)")
    }

    private var disclosure: some View {
        Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    // MARK: Header

    private func header(_ overview: HostOverview, now: Date) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // The name needs the room at accessibility text sizes.
            if !typeSize.isAccessibilitySize {
                Image(systemName: overview.os == "macos" ? "desktopcomputer" : "pc")
                    .font(.title)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint)
                    .frame(minWidth: 40)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: overview.name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                freshness(overview, now: now)
                let facts = [OverviewText.route(overview.route), Format.osName(overview.os)].compactMap { $0 }
                if !facts.isEmpty {
                    Text(verbatim: facts.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
            }
            Spacer(minLength: 4)
            Menu {
                Button {
                    open(connection.id)
                } label: {
                    Label("Open Pages", systemImage: "rectangle.grid.2x2")
                }
                if supportsMultipleWindows {
                    Button {
                        openWindow(id: ComputerWindow.id, value: connection.id.rawValue)
                    } label: {
                        Label("Open in New Window", systemImage: "macwindow.badge.plus")
                    }
                }
                Button {
                    customize(connection.id)
                } label: {
                    Label("Customize…", systemImage: "slider.horizontal.3")
                }
                .accessibilityIdentifier("overview-customize-\(overview.name)")
                if place.canMoveEarlier {
                    Button {
                        registry.moveInOverview(connection.id, by: -1)
                    } label: {
                        Label("Move Earlier", systemImage: "arrow.backward")
                    }
                }
                if place.canMoveLater {
                    Button {
                        registry.moveInOverview(connection.id, by: 1)
                    } label: {
                        Label("Move Later", systemImage: "arrow.forward")
                    }
                }
                Button {
                    var settings = connection.localStore.overviewSettings
                    settings.hidden = true
                    connection.localStore.overviewSettings = settings
                } label: {
                    Label("Hide from All Computers", systemImage: "eye.slash")
                }
            } label: {
                Image(systemName: "ellipsis.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel(L("More for \(overview.name)"))
            }
            .accessibilityIdentifier("overview-menu-\(overview.name)")
        }
    }

    /// Live, or since when the numbers below have not changed.
    private func freshness(_ overview: HostOverview, now: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if overview.isStale {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(overview.phase.color).accessibilityHidden(true)
            } else {
                StatusDot(phase: overview.phase)
            }
            Text(OverviewText.freshness(overview, now: now))
                .fontWeight(overview.isStale ? .medium : .regular)
                .foregroundStyle(overview.isStale ? .primary : .secondary)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("overview-freshness-\(overview.name)")
    }

    // MARK: Metrics

    private func metrics(_ overview: HostOverview, settings: OverviewHostSettings) -> some View {
        let shown = settings.metrics.filter(overview.metrics.has)
        return Group {
            if shown.isEmpty {
                Text(overview.updatedAt == nil ? L("No data yet.") : L("No metrics chosen."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                EvenGrid(minimum: metricWidth, spacing: 16, fillsLastRow: true) {
                    ForEach(shown) { metric in
                        OverviewMetricTile(metric: metric, metrics: overview.metrics, history: connection.history)
                    }
                }
            }
        }
    }

    // MARK: Attention

    private func attention(_ overview: HostOverview) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if overview.promptsWaiting > 0 {
                Button {
                    open(connection.id)
                } label: {
                    HStack {
                        attentionLabel(L("Permission prompts waiting: \(overview.promptsWaiting)"), symbol: "hand.raised.fill", tint: .orange)
                            .fontWeight(.semibold)
                        Spacer(minLength: 8)
                        disclosure
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("overview-prompts-\(overview.name)")
            }
            ForEach(overview.sessions.waiting.prefix(3)) { session in
                attentionLabel(L("\(session.summaryName.isEmpty ? session.agent.name : session.summaryName) · \(session.agent.name) is waiting for input"),
                               symbol: "bubble.left.and.exclamationmark.bubble.right.fill", tint: .orange)
                    .frame(minHeight: 32)
            }
            if overview.sessions.waiting.count > 3 {
                Text(L("and \(overview.sessions.waiting.count - 3) more"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            }
            if overview.attentionCount == 0 {
                attentionLabel(L("Nothing waiting for you"), symbol: "checkmark.circle", tint: .secondary)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 32)
            }
            if overview.sessions.running > 0 {
                attentionLabel(L("Sessions running: \(overview.sessions.running)"), symbol: "bolt.horizontal", tint: .secondary)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 32)
            }
            if overview.sessions.failed > 0 {
                attentionLabel(L("Failed: \(overview.sessions.failed)"), symbol: "xmark.octagon.fill", tint: .red)
                    .frame(minHeight: 32)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview-attention-\(overview.name)")
    }

    private func attentionLabel(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(tint).frame(minWidth: 24).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    // MARK: Actions

    @ViewBuilder
    private func actions(_ overview: HostOverview, settings: OverviewHostSettings, now: Date) -> some View {
        let all = ShortcutKeys.all(in: connection.session.config?.config)
        let favorites = settings.favoriteKeys(in: all)
        VStack(alignment: .leading, spacing: 4) {
            if !favorites.isEmpty {
                HStack {
                    Text(L("Actions on \(overview.name)"))
                        .fontWeight(.semibold)
                    Spacer()
                    Button { customize(connection.id) } label: {
                        Text("Edit")
                            .foregroundStyle(.tint)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                }
                .font(.subheadline)
            }
            if favorites.isEmpty {
                Button {
                    customize(connection.id)
                } label: {
                    Label("Choose Favorite Actions", systemImage: "star")
                        .foregroundStyle(all.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .font(.subheadline)
                .disabled(all.isEmpty)
                .accessibilityIdentifier("overview-choose-favorites-\(overview.name)")
                if all.isEmpty {
                    Text(connection.session.config == nil ? L("Its shortcuts appear once it has answered.")
                                                          : L("This computer has no shortcuts."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                EvenGrid(minimum: favoriteWidth, spacing: 8) {
                    ForEach(favorites) { key in
                        favoriteButton(key, overview: overview, now: now)
                    }
                }
                .padding(.bottom, 10)
                if let latest = latestFeedback(favorites, now: now) {
                    attentionLabel(latest.message, symbol: latest.isError ? "exclamationmark.octagon.fill"
                                       : latest.state == .sending ? "paperplane" : "checkmark.circle.fill",
                                   tint: latest.isError ? .red : latest.state == .sending ? .secondary : .green)
                    .padding(.top, 6)
                    .accessibilityIdentifier("overview-action-result-\(overview.name)")
                }
                if !overview.acceptsActions, latestFeedback(favorites, now: now)?.isError != true {
                    Text(L("\(overview.name) is not answering: actions are not sent until it is back."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                }
            }
        }
    }

    private func favoriteButton(_ key: PanelShortcut, overview: HostOverview, now: Date) -> some View {
        let sending = runner.visibleFeedback(for: key.id, at: now)?.state == .sending
        return Button {
            // bound now, to this card's computer and this key; the dialog names the computer
            confirming = Pending(action: TargetedAction(hostID: connection.id, shortcutID: key.id),
                                 label: key.spokenName, computer: overview.name)
        } label: {
            HStack(spacing: 10) {
                Group {
                    if sending {
                        ProgressView()
                    } else {
                        Text(verbatim: key.icon.isEmpty ? "▶︎" : key.icon)
                    }
                }
                .frame(width: 34, height: 34)
                .background(keyColor(key).opacity(0.25), in: Circle())
                Text(verbatim: key.spokenName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52, maxHeight: .infinity)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(sending)
        .accessibilityLabel(L("\(key.spokenName) on \(overview.name)"))
        .accessibilityIdentifier("overview-action-\(overview.name)-\(key.id)")
    }

    private func keyColor(_ key: PanelShortcut) -> Color {
        key.rgb.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? .gray
    }

    /// The newest outcome among this card's favorites that is still shown.
    private func latestFeedback(_ keys: [PanelShortcut], now: Date) -> TargetedActionRunner.Feedback? {
        keys.compactMap { runner.visibleFeedback(for: $0.id, at: now) }.max { $0.at < $1.at }
    }
}

// MARK: - Metric tile

/// One metric of the card: name, value and what it did lately. Every tile has the same three lines, so the ones
/// beside each other line up.
struct OverviewMetricTile: View {
    let metric: OverviewMetric
    let metrics: HostOverview.Metrics
    let history: MetricsHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetHeader(title: metric.title, symbol: metric.systemImage, tint: metric.tint)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    WidgetValue(value: value, style: .title3)
                    if let detail { note(detail) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    WidgetValue(value: value, style: .title3)
                    if let detail { note(detail) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    WidgetValue(value: value, style: .title3)
                    if let shortDetail { note(shortDetail) }
                }
            }
            Spacer(minLength: 0)
            if let lines {
                TrendChart(lines: lines, showsGrid: false).frame(height: 26)
            } else if let fraction = metric == .disk ? metrics.diskFraction : nil {
                MeterBar(fraction: fraction, tint: fraction > 0.9 ? .red : metric.tint).frame(height: 26)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text).font(.footnote).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
    }

    private var value: String {
        switch metric {
        case .cpu: return metrics.cpu.map(Format.percent) ?? "–"
        case .memory: return metrics.memoryFraction.map { Format.percent($0 * 100) } ?? "–"
        case .gpu: return metrics.gpu.map(Format.percent) ?? "–"
        case .temperature: return metrics.temperature.map(Format.temperature) ?? "–"
        case .network: return "↓ " + Format.rate(metrics.netDownBps ?? 0)
        case .disk: return metrics.diskFraction.map { Format.percent($0 * 100) } ?? "–"
        case .uptime: return metrics.uptimeSec.map(Format.uptime) ?? "–"
        }
    }

    private var detail: String? {
        switch metric {
        case .memory:
            guard let used = metrics.memoryUsedGb, let total = metrics.memoryTotalGb else { return nil }
            return L("\(Format.gigabytes(used)) of \(Format.gigabytes(total))")
        case .network: return "↑ " + Format.rate(metrics.netUpBps ?? 0)
        case .disk: return metrics.disk?.name
        default: return nil
        }
    }

    /// For a narrow tile: the used memory alone rather than a cut-off text.
    private var shortDetail: String? {
        metric == .memory ? metrics.memoryUsedGb.map(Format.gigabytes) : detail
    }

    /// The last minute, for the metrics this phone keeps a history of.
    private var lines: [TrendLine]? {
        switch metric {
        case .cpu: return [.percent(\.cpu, in: recent, tint: metric.tint)]
        case .memory: return [.percent(\.memory, in: recent, tint: metric.tint)]
        case .gpu: return [.percent(\.gpu, in: recent, tint: metric.tint)]
        case .network: return TrendLine.network(recent)
        default: return nil
        }
    }

    private var recent: [MetricPoint] { Array(history.points.suffix(60)) }
}

extension TrendLine {
    /// A 0–100 % series of the metrics history.
    static func percent(_ value: KeyPath<MetricPoint, Double?>, in points: [MetricPoint], tint: Color) -> TrendLine {
        series("percent", value, in: points, maximum: 100, tint: tint)
    }

    /// Download and upload on one scale, whose top is the busiest moment shown.
    static func network(_ points: [MetricPoint]) -> [TrendLine] {
        let top = max(points.flatMap { [$0.netDownBps, $0.netUpBps] }.compactMap { $0 }.max() ?? 0, 1)
        return [series("down", \.netDownBps, in: points, maximum: top, tint: .green),
                series("up", \.netUpBps, in: points, maximum: top, tint: .orange)]
    }

    private static func series(_ id: String, _ value: KeyPath<MetricPoint, Double?>, in points: [MetricPoint],
                               maximum: Double, tint: Color) -> TrendLine {
        TrendLine(id: id, points: points.compactMap { p in p[keyPath: value].map { Point(date: p.date, value: $0) } },
                  maximum: maximum, tint: tint)
    }
}
