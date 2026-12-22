import DeskPanelKit
import SwiftUI

/// AI quotas (`quotas`) and CodexBar (`codexbar`): each provider's usage windows with reset times and the pace
/// forecast, a few providers at a time with rotation; CodexBar can lead with the 30-day cost overview.
struct QuotasWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    /// The widget line by line, so that a small card ends on a whole line and scrolls to the others.
    private struct Line: Identifiable {
        enum Kind {
            case provider(QuotaProvider), error(String), limit(QuotaLimit), session(String)
            case overview(QuotaOverview), totals(QuotaOverview), model(QuotaOverview.ModelCost, currency: String)
        }

        let id: String
        let kind: Kind
        /// Starts another provider under the one before.
        var isNext = false
    }

    var body: some View {
        let report = QuotaReport(context.session.quotas)
        let config = context.session.config?.config
        let paging = QuotaPaging(options: context.options, config: config)
        let providers = report.providers(wanted: QuotaReport.wanted(options: context.options, config: config))
        let overview = paging.showOverview ? report.overview : nil
        let count = providers.count + (overview == nil ? 0 : 1)
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let window = paging.window(count: count, at: timeline.date)
            ControlCard(title: context.widget.type == "codexbar" ? "CodexBar" : L("AI quotas"), symbol: "gauge.with.dots.needle.67percent",
                        tint: .green, note: window.count < count ? L("\(window.lowerBound + 1)–\(window.upperBound) of \(count)") : "") {
                if context.session.quotas == nil {
                    WidgetMessage(text: context.session.unavailable.contains(.quotas)
                                  ? L("Not shared by this computer") : L("Quota data arrives once the computer is connected."), symbol: "gauge.with.dots.needle.0percent")
                } else if count == 0 {
                    WidgetMessage(text: L("No quota data from the providers this widget shows"), symbol: "gauge.with.dots.needle.0percent")
                } else {
                    let sections = window.map { index in
                        if let overview, index == 0 { return lines(overview) }
                        return lines(providers[index - (overview == nil ? 0 : 1)], sessionDetails: paging.sessionDetails)
                    }
                    if sections.count > 1, space.isWide, space.size.width / CGFloat(sections.count) >= 170 {
                        HStack(alignment: .top, spacing: 24) {
                            ForEach(Array(sections.enumerated()), id: \.offset) { rows($0.element, now: timeline.date) }
                        }
                    } else {
                        rows(sections.enumerated().flatMap { index, section in
                            section.enumerated().map { Line(id: $1.id, kind: $1.kind, isNext: index > 0 && $0 == 0) }
                        }, now: timeline.date)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.3), value: window)
        }
        .accessibilityIdentifier("ai-\(context.widget.type)")
    }

    private func lines(_ provider: QuotaProvider, sessionDetails: Bool) -> [Line] {
        var lines = [Line(id: provider.id, kind: .provider(provider))]
        if let error = provider.error { lines.append(Line(id: provider.id + "/error", kind: .error(error))) }
        lines += provider.limits.enumerated().map { Line(id: "\(provider.id)/\($0.offset)", kind: .limit($0.element)) }
        if sessionDetails, let codex = provider.codex, codex.model != nil {
            let text = [codex.model, codex.effort, codex.totalTokens.map { L("\(QuotaFormat.tokens($0)) tokens") }].compactMap { $0 }
            lines.append(Line(id: provider.id + "/session", kind: .session(text.joined(separator: " · "))))
        }
        return lines
    }

    private func lines(_ overview: QuotaOverview) -> [Line] {
        [Line(id: "overview", kind: .overview(overview)), Line(id: "overview/totals", kind: .totals(overview))]
            + overview.topModels.prefix(3).map { Line(id: "overview/" + $0.id, kind: .model($0, currency: overview.currencyCode)) }
    }

    private func rows(_ lines: [Line], now: Date) -> some View {
        WidgetRows(data: lines, varies: true) { line in
            Group {
                switch line.kind {
                case let .provider(provider): ProviderTitle(provider: provider)
                case let .error(text): ControlNote(text: text, isWarning: true)
                case let .limit(limit): LimitRow(limit: limit, now: now)
                case let .session(text): Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                case let .overview(overview):
                    HStack(spacing: 8) {
                        Image(systemName: "chart.bar.fill").font(.footnote).foregroundStyle(.orange).frame(width: 22)
                        Text("Overview").font(.subheadline.weight(.semibold))
                        Text(L("\(overview.windowDays)-day spend")).font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .accessibilityIdentifier("quota-overview")
                case let .totals(overview):
                    HStack(alignment: .firstTextBaseline, spacing: 20) {
                        AIStat(value: overview.totalCost.formatted(.currency(code: overview.currencyCode)), label: L("Estimated spend"))
                        AIStat(value: QuotaFormat.tokens(overview.totalTokens), label: L("Tokens"))
                    }
                case let .model(model, currency):
                    HStack {
                        Text(model.model).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(model.cost, format: .currency(code: currency)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                }
            }
            .padding(.top, line.isNext ? 10 : 0)
        }
    }
}

extension QuotaProvider {
    var agent: CodingAgent { CodingAgent(source: family) }
}

private struct ProviderTitle: View {
    let provider: QuotaProvider

    var body: some View {
        HStack(spacing: 8) {
            AgentMark(agent: provider.agent, size: 22)
            Text(provider.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            if !provider.plan.isEmpty { Tag(text: provider.plan) }
            Spacer(minLength: 0)
            if let extra = provider.extra { Text(extra).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("quota-\(provider.id)")
    }
}

/// One usage window: how much is used, against how much of its time has passed.
private struct LimitRow: View {
    let limit: QuotaLimit
    let now: Date

    var body: some View {
        let pace = limit.pace(at: now)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(limit.label).lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: "\(Int(limit.percent.rounded()))%").fontWeight(.semibold).monospacedDigit()
            }
            .font(.footnote)
            MeterBar(fraction: limit.percent / 100, tint: QuotaColor.color(limit.percent))
                .overlay {
                    if let elapsed = pace?.elapsed {
                        GeometryReader { geo in
                            Capsule().fill(.primary).frame(width: 2, height: 10)
                                .position(x: min(max(geo.size.width * elapsed, 1), geo.size.width - 1), y: geo.size.height / 2)
                        }
                    }
                }
            HStack(spacing: 4) {
                Text(AIFormat.reset(limit.resetsAt, now: now) ?? limit.resetDescription ?? "")
                Spacer(minLength: 4)
                if let pace {
                    if pace.kind == .over { Image(systemName: "exclamationmark.triangle.fill").imageScale(.small).foregroundStyle(.red) }
                    Text(pace.text).foregroundStyle(pace.kind == .over ? Color.red : Color.secondary)
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }
}

enum QuotaColor {
    static func color(_ percent: Double) -> Color {
        percent >= 95 ? .red : percent >= 80 ? .orange : .green
    }
}

/// A number over what it counts.
private struct AIStat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }
}

/// Quota ring (`quotaring`): one provider's chosen limit as a ring with the pace marker.
struct QuotaRingWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let choice = QuotaRingChoice(options: context.options)
        let picked = choice.pick(QuotaReport(context.session.quotas))
        let agent = CodingAgent(source: picked?.0.family ?? choice.provider)
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let limit = picked?.1
            let pace = limit?.pace(at: timeline.date)
            let layout = space.isWide ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 6))
            layout {
                Gauge(value: min(1, max(0, (limit?.percent ?? 0) / 100))) { EmptyView() } currentValueLabel: {
                    Text(limit.map { "\(Int($0.percent.rounded()))%" } ?? "—")
                        .font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
                }
                // The mark is the share of the window that has passed.
                .gaugeStyle(RingGaugeStyle(tint: limit.map { QuotaColor.color($0.percent) } ?? .gray, range: pace.map { $0.elapsed...$0.elapsed }))
                .aspectRatio(space.isWide ? 1 : nil, contentMode: .fit)
                VStack(alignment: space.isWide ? .leading : .center, spacing: 1) {
                    HStack(spacing: 4) {
                        AgentMark(agent: agent, size: 16)
                        Text([picked?.0.name ?? choice.provider, space.isCompact ? limit?.label : nil].compactMap { $0 }.joined(separator: " · "))
                            .font((space.isCompact ? Font.caption : .footnote).weight(.semibold))
                    }
                    if !space.isCompact, let label = limit?.label { Text(label).font(.caption) }
                    Text(subtitle(limit: limit, now: timeline.date))
                        .font(.caption).monospacedDigit()
                        .foregroundStyle(pace?.kind == .over ? Color.red : Color.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: space.isWide ? .leading : .center)
            }
        }
        .widgetInsets()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ai-quotaring")
    }

    private func subtitle(limit: QuotaLimit?, now: Date) -> String {
        guard let limit else { return context.session.quotas != nil ? L("No data") : L("Waiting…") }
        return AIFormat.reset(limit.resetsAt, now: now) ?? limit.resetDescription ?? ""
    }
}

/// llama-swap (`llama-swap`): the local LLM router — models loaded, requests in flight, today's requests and tokens,
/// generation speed. Read every 5 s while shown.
struct LlamaSwapWidget: View {
    let context: WidgetContext
    @State private var status: LlamaSwapStatus?
    @State private var problem: String?
    @Environment(\.widgetSpace) private var space

    private enum Row: Identifiable {
        case stats, tokens, none, model(String, isBusy: Bool)

        var id: String {
            switch self {
            case .stats: return "stats"
            case .tokens: return "tokens"
            case .none: return "none"
            case let .model(name, _): return "model/" + name
            }
        }
    }

    var body: some View {
        ControlCard(title: "llama-swap", symbol: "cpu.fill", tint: .indigo, note: status?.version ?? "") {
            if let status, status.connected {
                let models = status.loadedModels.map { model in Row.model(model, isBusy: status.inflightRequests.contains { $0.model == model }) }
                WidgetRows(data: [.stats, .tokens] + (models.isEmpty ? [.none] : models), spacing: space.isCompact ? 3 : 5, varies: true) { row in
                    switch row {
                    case .stats:
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            AIStat(value: "\(status.inflight)", label: L("in flight"))
                            AIStat(value: status.genTps.map { String(format: "%.0f", $0) } ?? "—", label: "tok/s")
                            AIStat(value: status.todayRequests.map(String.init) ?? "—", label: L("today"))
                        }
                    case .tokens:
                        Text(L("Tokens today: \(QuotaFormat.tokens(status.todayInputTokens)) in · \(QuotaFormat.tokens(status.todayOutputTokens)) out"))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    case .none:
                        Text("No model loaded").font(.footnote).foregroundStyle(.secondary)
                    case let .model(name, isBusy):
                        HStack(spacing: 8) {
                            Image(systemName: isBusy ? "bolt.fill" : "cube").foregroundStyle(isBusy ? Color.green : Color.secondary).frame(width: 18)
                            Text(name).fontWeight(.medium).lineLimit(1)
                        }
                        .font(.footnote)
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                WidgetMessage(text: problem ?? note(status), symbol: "cpu", isLoading: problem == nil && status == nil)
            }
        }
        .task(id: context.key.description) {
            while !Task.isCancelled {
                do {
                    status = try await context.connection.read(LlamaSwapStatus.self, LlamaSwapStatus.path)
                    problem = nil
                } catch HostCommandError.refused(let code) where code == 403 || code == 404 {
                    problem = L("Not available on this computer")
                } catch {
                    if status == nil { problem = L("The computer did not answer") }
                }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
        .accessibilityIdentifier("ai-llama-swap")
    }

    private func note(_ s: LlamaSwapStatus?) -> String {
        guard let s else { return L("Loading…") }
        if s.configured == false { return L("Set the llama-swap address on the computer") }
        return s.error ?? (s.configured == true ? L("Connecting to llama-swap…") : L("llama-swap is offline"))
    }
}
