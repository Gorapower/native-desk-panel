import DeskPanelKit
import SwiftUI

/// AI quotas (`quotas`) and CodexBar (`codexbar`): each provider's usage windows with reset times and the pace
/// forecast, a few cards at a time with rotation; CodexBar can lead with the 30-day cost overview.
struct QuotasWidget: View {
    let context: WidgetContext

    var body: some View {
        let report = QuotaReport(context.session.quotas)
        let config = context.session.config?.config
        let paging = QuotaPaging(options: context.options, config: config)
        let providers = report.providers(wanted: QuotaReport.wanted(options: context.options, config: config))
        let overview = paging.showOverview ? report.overview : nil
        let count = providers.count + (overview == nil ? 0 : 1)
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let window = paging.window(count: count, at: timeline.date)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(context.widget.type == "codexbar" ? "CODEXBAR" : L("AI QUOTAS"))
                        .font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    Spacer()
                    if window.count < count {
                        Text(L("\(window.lowerBound + 1)–\(window.upperBound) of \(count)"))
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                if context.session.quotas == nil {
                    AIWidgetNote(text: context.session.unavailable.contains(.quotas)
                                 ? L("Not shared by this computer") : L("Quota data arrives once the computer is connected."))
                } else if count == 0 {
                    AIWidgetNote(text: L("No quota data from the providers this widget shows"))
                } else {
                    let layout = context.place.w >= context.place.h * 2
                        ? AnyLayout(HStackLayout(alignment: .top, spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
                    // the cards scroll when the widget's cells are too small for them
                    ScrollView {
                        layout {
                            ForEach(Array(window), id: \.self) { index in
                                if let overview, index == 0 {
                                    OverviewCard(overview: overview)
                                } else {
                                    ProviderCard(provider: providers[index - (overview == nil ? 0 : 1)], now: timeline.date,
                                                 sessionDetails: paging.sessionDetails)
                                }
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .padding(10)
            .animation(.easeInOut(duration: 0.3), value: window)
        }
        .aiWidgetFill()
        .accessibilityIdentifier("ai-\(context.widget.type)")
    }
}

extension QuotaProvider {
    var agent: CodingAgent { CodingAgent(source: family) }
}

private struct ProviderCard: View {
    let provider: QuotaProvider
    let now: Date
    let sessionDetails: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                AgentMark(agent: provider.agent, size: 20)
                Text(provider.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                if !provider.plan.isEmpty {
                    Text(provider.plan).font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                }
                Spacer(minLength: 0)
                if let extra = provider.extra { Text(extra).font(.caption2).foregroundStyle(.secondary) }
            }
            if let error = provider.error {
                Text(error).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            ForEach(Array(provider.limits.enumerated()), id: \.offset) { _, limit in
                LimitRow(limit: limit, now: now)
            }
            if sessionDetails, let codex = provider.codex, codex.model != nil {
                Text([codex.model, codex.effort, codex.totalTokens.map { L("\(QuotaFormat.tokens($0)) tokens") }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(provider.agent.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("quota-\(provider.id)")
    }
}

private struct LimitRow: View {
    let limit: QuotaLimit
    let now: Date

    var body: some View {
        let pace = limit.pace(at: now)
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(limit.label).font(.caption.weight(.medium)).lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: "\(Int(limit.percent.rounded()))%").font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(QuotaColor.color(limit.percent))
            }
            QuotaBar(percent: limit.percent, marker: pace?.elapsed)
            HStack {
                Text(AIFormat.reset(limit.resetsAt, now: now) ?? limit.resetDescription ?? "")
                Spacer(minLength: 4)
                if let pace { Text(pace.text).foregroundStyle(pace.kind == .over ? Color.red : Color.secondary) }
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }
}

enum QuotaColor {
    static func color(_ percent: Double) -> Color {
        percent >= 95 ? .red : percent >= 80 ? .orange : .green
    }
}

/// The used share as a bar, with the elapsed share of the window as a marker.
private struct QuotaBar: View {
    let percent: Double
    let marker: Double?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(QuotaColor.color(percent))
                    .frame(width: geo.size.width * min(1, max(0, percent / 100)))
                if let marker {
                    Rectangle().fill(Color.primary.opacity(0.7))
                        .frame(width: 2)
                        .offset(x: geo.size.width * marker - 1)
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private struct OverviewCard: View {
    let overview: QuotaOverview

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "chart.bar.fill").foregroundStyle(.orange)
                Text("Overview").font(.subheadline.weight(.semibold))
                Text(L("\(overview.windowDays)-day spend")).font(.caption2).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                VStack(alignment: .leading) {
                    Text("Estimated spend").font(.caption2).foregroundStyle(.secondary)
                    Text(overview.totalCost, format: .currency(code: overview.currencyCode)).font(.title3.weight(.bold))
                }
                VStack(alignment: .leading) {
                    Text("Tokens").font(.caption2).foregroundStyle(.secondary)
                    Text(QuotaFormat.tokens(overview.totalTokens)).font(.title3.weight(.bold))
                }
            }
            ForEach(overview.topModels.prefix(3)) { model in
                HStack {
                    Text(model.model).font(.caption).lineLimit(1)
                    Spacer()
                    Text(model.cost, format: .currency(code: overview.currencyCode)).font(.caption.monospacedDigit())
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityIdentifier("quota-overview")
    }
}

/// Quota ring (`quotaring`): one provider's chosen limit as a ring with the pace marker.
struct QuotaRingWidget: View {
    let context: WidgetContext

    var body: some View {
        let choice = QuotaRingChoice(options: context.options)
        let report = QuotaReport(context.session.quotas)
        let picked = choice.pick(report)
        let agent = CodingAgent(source: picked?.0.family ?? choice.provider)
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let limit = picked?.1
            let pace = limit?.pace(at: timeline.date)
            GeometryReader { geo in
                let ring = max(0, min(geo.size.width, geo.size.height - 40) * 0.82)
                VStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(Color.primary.opacity(0.1), lineWidth: ring * 0.11)
                        Circle()
                            .trim(from: 0, to: min(1, (limit?.percent ?? 0) / 100))
                            .stroke(limit.map { QuotaColor.color($0.percent) } ?? .gray,
                                    style: StrokeStyle(lineWidth: ring * 0.11, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        if let elapsed = pace?.elapsed {
                            // the share of the window gone: a tick across the ring
                            Capsule().fill(Color.primary)
                                .frame(width: 3, height: ring * 0.15)
                                .offset(y: -ring / 2)
                                .rotationEffect(.degrees(elapsed * 360))
                        }
                        Text(limit.map { "\(Int($0.percent.rounded()))%" } ?? "—")
                            .font(.system(size: max(12, ring * 0.25), weight: .bold).monospacedDigit())
                    }
                    .frame(width: ring, height: ring)
                    .frame(maxWidth: .infinity)
                    HStack(spacing: 4) {
                        AgentMark(agent: agent, size: 14)
                        Text([picked?.0.name ?? choice.provider, limit?.label].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption.weight(.semibold)).lineLimit(1)
                    }
                    Text(subtitle(limit: limit, pace: pace, now: timeline.date, hasReport: context.session.quotas != nil))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(pace?.kind == .over ? Color.red : Color.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(8)
        }
        .aiWidgetFill()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ai-quotaring")
    }

    private func subtitle(limit: QuotaLimit?, pace: QuotaLimit.Pace?, now: Date, hasReport: Bool) -> String {
        guard let limit else { return hasReport ? L("No data") : L("Waiting…") }
        return AIFormat.reset(limit.resetsAt, now: now) ?? limit.resetDescription ?? ""
    }
}

/// llama-swap (`llama-swap`): the local LLM router — models loaded, requests in flight, today's requests and tokens,
/// generation speed. Read every 5 s while shown.
struct LlamaSwapWidget: View {
    let context: WidgetContext
    @State private var status: LlamaSwapStatus?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("LLAMA-SWAP").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Spacer()
                if let v = status?.version { Text(v).font(.caption2).foregroundStyle(.secondary) }
            }
            if let status, status.connected {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    stat("\(status.inflight)", L("in flight"))
                    stat(status.genTps.map { String(format: "%.0f", $0) } ?? "—", "tok/s")
                    stat(status.todayRequests.map(String.init) ?? "—", L("today"))
                }
                Text(L("Tokens today: \(QuotaFormat.tokens(status.todayInputTokens)) in · \(QuotaFormat.tokens(status.todayOutputTokens)) out"))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                if status.loadedModels.isEmpty {
                    Text("No model loaded").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(status.loadedModels, id: \.self) { model in
                        let busy = status.inflightRequests.contains { $0.model == model }
                        Label(model, systemImage: busy ? "bolt.fill" : "cube")
                            .font(.caption).lineLimit(1)
                            .foregroundStyle(busy ? Color.green : Color.primary)
                    }
                }
                Spacer(minLength: 0)
            } else {
                AIWidgetNote(text: problem ?? note(status))
            }
        }
        .padding(10)
        .aiWidgetFill()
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

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title3.weight(.bold).monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}
