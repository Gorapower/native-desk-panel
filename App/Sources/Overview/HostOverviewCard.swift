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
            VStack(alignment: .leading, spacing: 14) {
                header(overview)
                freshness(overview, now: context.date)
                metrics(overview, settings: settings)
                    .opacity(overview.isStale ? 0.5 : 1)
                attention(overview)
                Divider()
                actions(overview, settings: settings, now: context.date)
                Button {
                    open(connection.id)
                } label: {
                    Label(L("Open \(overview.name)"), systemImage: "rectangle.grid.2x2")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("overview-open-\(overview.name)")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(overview.isStale ? overview.phase.color.opacity(0.7) : .clear, lineWidth: 2)
            }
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

    // MARK: Header

    private func header(_ overview: HostOverview) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: overview.os == "macos" ? "desktopcomputer" : "pc")
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: overview.name)
                    .font(.title3.bold())
                    .lineLimit(1)
                HStack(spacing: 6) {
                    StatusDot(phase: overview.phase)
                    Text(overview.phase.title)
                    if let route = OverviewText.route(overview.route) {
                        Text(verbatim: "·")
                        Text(route).lineLimit(1)
                    }
                    if let os = Format.osName(overview.os) {
                        Text(verbatim: "· \(os)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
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
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel(L("More for \(overview.name)"))
            }
            .accessibilityIdentifier("overview-menu-\(overview.name)")
        }
    }

    /// Live, or since when the numbers below have not changed.
    private func freshness(_ overview: HostOverview, now: Date) -> some View {
        let text = OverviewText.freshness(overview, now: now)
        return Label {
            Text(text)
        } icon: {
            Image(systemName: overview.isStale ? "exclamationmark.triangle.fill" : "dot.radiowaves.left.and.right")
        }
        .font(.caption.weight(overview.isStale ? .semibold : .regular))
        .foregroundStyle(overview.isStale ? overview.phase.color : .secondary)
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
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10, alignment: .top),
                                    GridItem(.flexible(), spacing: 10, alignment: .top)], spacing: 10) {
                    ForEach(shown) { metric in
                        OverviewMetricTile(metric: metric, metrics: overview.metrics, history: connection.history)
                    }
                }
            }
        }
    }

    // MARK: Attention

    @ViewBuilder
    private func attention(_ overview: HostOverview) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if overview.promptsWaiting > 0 {
                Button {
                    open(connection.id)
                } label: {
                    Label(L("Permission prompts waiting: \(overview.promptsWaiting)"), systemImage: "hand.raised.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("overview-prompts-\(overview.name)")
            }
            ForEach(overview.sessions.waiting.prefix(3)) { session in
                Label {
                    Text(L("\(session.summaryName.isEmpty ? session.agent.name : session.summaryName) · \(session.agent.name) is waiting for input"))
                        .lineLimit(1)
                } icon: {
                    Image(systemName: "bubble.left.and.exclamationmark.bubble.right")
                }
                .font(.footnote)
                .foregroundStyle(.orange)
            }
            if overview.sessions.waiting.count > 3 {
                Text(L("and \(overview.sessions.waiting.count - 3) more"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if overview.attentionCount == 0 {
                Label("Nothing waiting for you", systemImage: "checkmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if overview.sessions.running > 0 || overview.sessions.failed > 0 {
                HStack(spacing: 12) {
                    if overview.sessions.running > 0 {
                        Label(L("Sessions running: \(overview.sessions.running)"), systemImage: "bolt.horizontal")
                    }
                    if overview.sessions.failed > 0 {
                        Label(L("Failed: \(overview.sessions.failed)"), systemImage: "xmark.octagon")
                            .foregroundStyle(.red)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview-attention-\(overview.name)")
    }

    // MARK: Actions

    @ViewBuilder
    private func actions(_ overview: HostOverview, settings: OverviewHostSettings, now: Date) -> some View {
        let all = ShortcutKeys.all(in: connection.session.config?.config)
        let favorites = settings.favoriteKeys(in: all)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Actions on \(overview.name)"))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !favorites.isEmpty {
                    Button("Edit") { customize(connection.id) }
                        .font(.caption)
                }
            }
            if favorites.isEmpty {
                Button {
                    customize(connection.id)
                } label: {
                    Label("Choose Favorite Actions", systemImage: "star")
                }
                .font(.footnote)
                .disabled(all.isEmpty)
                .accessibilityIdentifier("overview-choose-favorites-\(overview.name)")
                if all.isEmpty {
                    Text(connection.session.config == nil ? L("Its shortcuts appear once it has answered.")
                                                          : L("This computer has no shortcuts."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                    ForEach(favorites) { key in
                        favoriteButton(key, overview: overview, now: now)
                    }
                }
                if let latest = latestFeedback(favorites, now: now) {
                    Label {
                        Text(latest.message)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: latest.isError ? "exclamationmark.octagon.fill"
                              : latest.state == .sending ? "paperplane" : "checkmark.circle.fill")
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(latest.isError ? Color.red : latest.state == .sending ? Color.secondary : Color.green)
                    .accessibilityIdentifier("overview-action-result-\(overview.name)")
                }
                if !overview.acceptsActions, latestFeedback(favorites, now: now)?.isError != true {
                    Text(L("\(overview.name) is not answering: actions are not sent until it is back."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
            VStack(spacing: 4) {
                if sending {
                    ProgressView().frame(height: 24)
                } else {
                    Text(verbatim: key.icon.isEmpty ? "▶︎" : key.icon)
                        .font(.title3)
                        .frame(height: 24)
                }
                Text(verbatim: key.spokenName)
                    .font(.caption.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .padding(.horizontal, 4)
            .background(keyColor(key).opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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

struct OverviewMetricTile: View {
    let metric: OverviewMetric
    let metrics: HostOverview.Metrics
    let history: MetricsHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(metric.title, systemImage: metric.systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(verbatim: value)
                .font(.title3.monospacedDigit().weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let fraction {
                ProgressView(value: fraction)
                    .tint(fraction > 0.9 ? .red : fraction > 0.75 ? .orange : .accentColor)
            }
            if metric == .cpu {
                PercentSparkline(values: history.points.suffix(60).compactMap(\.cpu), maximum: 100)
                    .stroke(Color.accentColor, lineWidth: 1.5)
                    .frame(height: 22)
                    .accessibilityHidden(true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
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

    private var fraction: Double? {
        switch metric {
        case .cpu: return metrics.cpu.map { min(max($0 / 100, 0), 1) }
        case .memory: return metrics.memoryFraction
        case .gpu: return metrics.gpu.map { min(max($0 / 100, 0), 1) }
        case .disk: return metrics.diskFraction
        default: return nil
        }
    }
}

/// A small line of recent values, scaled to `maximum`.
struct PercentSparkline: Shape {
    let values: [Double]
    let maximum: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1, maximum > 0 else { return path }
        let step = rect.width / CGFloat(values.count - 1)
        for (index, value) in values.enumerated() {
            let y = rect.maxY - CGFloat(min(max(value / maximum, 0), 1)) * rect.height
            let point = CGPoint(x: rect.minX + CGFloat(index) * step, y: y)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}
