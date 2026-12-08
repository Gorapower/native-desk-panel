// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (paceInfo, quotaProviders,
// providersFor, quotaWanted), `www/widgets/basic.js` (W.quotas, W['llama-swap']), `www/widgets/pc.js` (W.quotaring)
// and the records of `agent/PhoneBox.Agent/QuotaMonitor.cs` and `CodexBar.cs`.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// One usage window of a provider (`QuotaLimit`). `resetsAt` is Unix ms, `windowSec` the window's length.
public struct QuotaLimit: Equatable, Sendable {
    public var label: String
    /// Used, percent.
    public var percent: Double
    public var resetsAt: Int64?
    public var windowSec: Int64?
    /// `ok`, `warn`, `critical`…
    public var severity: String
    public var resetDescription: String?

    public init(label: String, percent: Double, resetsAt: Int64? = nil, windowSec: Int64? = nil, severity: String = "ok",
                resetDescription: String? = nil) {
        self.label = label
        self.percent = percent
        self.resetsAt = resetsAt
        self.windowSec = windowSec
        self.severity = severity
        self.resetDescription = resetDescription
    }

    init?(_ v: JSONValue) {
        guard let percent = v["percent"]?.lenientDouble else { return nil }
        self.init(label: v["label"]?.stringValue ?? "", percent: percent, resetsAt: v["resetsAt"]?.int64Value,
                  windowSec: v["windowSec"]?.int64Value, severity: v["severity"]?.stringValue ?? "ok",
                  resetDescription: v["resetDescription"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 })
    }

    public struct Pace: Equatable, Sendable {
        public enum Kind: String, Sendable { case calm, onPace, ahead, over }
        /// Share of the window elapsed, 0–1 (the ring's marker).
        public var elapsed: Double
        public var kind: Kind
        /// "Limit reached", "Full in 2h 10m", "Ahead of pace", "Plenty left", "On pace".
        public var text: String
    }

    /// Compares the share used with the share of the window elapsed, and forecasts when the limit is reached at the
    /// current rate. Nil without a reset time or window.
    public func pace(at now: Date) -> Pace? {
        guard let resetsAt, let windowSec, windowSec > 0 else { return nil }
        let window = Double(windowSec) * 1000
        let left = Double(resetsAt) - now.timeIntervalSince1970 * 1000
        let elapsed = min(1, max(0, 1 - left / window))
        if percent >= 100 { return Pace(elapsed: elapsed, kind: .over, text: L("Limit reached")) }
        if elapsed < 0.04 || percent < 1 { return Pace(elapsed: elapsed, kind: .calm, text: L("Plenty left")) }
        let rate = percent / (elapsed * window)
        let msTo100 = (100 - percent) / rate
        if msTo100 < left {
            return Pace(elapsed: elapsed, kind: .over, text: L("Full in \(QuotaFormat.duration(ms: msTo100))"))
        }
        let diff = percent - elapsed * 100
        if diff > 10 { return Pace(elapsed: elapsed, kind: .ahead, text: L("Ahead of pace")) }
        if diff < -10 { return Pace(elapsed: elapsed, kind: .calm, text: L("Plenty left")) }
        return Pace(elapsed: elapsed, kind: .onPace, text: L("On pace"))
    }
}

/// Codex's latest local session, carried on the Codex card.
public struct CodexUsage: Equatable, Sendable {
    public var model: String?
    public var effort: String?
    public var totalTokens: Int64?
    public var lastInput: Int64?
    public var contextWindow: Int64?

    init(_ v: JSONValue) {
        model = v["model"]?.stringValue
        effort = v["effort"]?.stringValue
        totalTokens = v["totalTokens"]?.int64Value
        lastInput = v["lastInput"]?.int64Value
        contextWindow = v["contextWindow"]?.int64Value
    }
}

/// One AI subscription's usage (`QuotaProvider`). An extra account's id is `claude@<label>`.
public struct QuotaProvider: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var plan: String
    public var limits: [QuotaLimit]
    public var extra: String?
    public var updatedAt: Int64?
    public var error: String?
    public var codex: CodexUsage?
    /// `local` or `codexbar`.
    public var source: String

    public init(id: String, name: String, plan: String = "", limits: [QuotaLimit] = [], extra: String? = nil,
                updatedAt: Int64? = nil, error: String? = nil, source: String = "local") {
        self.id = id
        self.name = name
        self.plan = plan
        self.limits = limits
        self.extra = extra
        self.updatedAt = updatedAt
        self.error = error
        self.source = source
    }

    init?(_ v: JSONValue) {
        guard let id = v["id"]?.stringValue, !id.isEmpty else { return nil }
        self.init(id: id, name: v["name"]?.stringValue ?? id, plan: v["plan"]?.stringValue ?? "",
                  limits: (v["limits"]?.arrayValue ?? []).compactMap(QuotaLimit.init),
                  extra: v["extra"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 },
                  updatedAt: v["updatedAt"]?.int64Value,
                  error: v["error"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 },
                  source: v["source"]?.stringValue ?? "local")
        if let c = v["codex"], case .object = c { codex = CodexUsage(c) }
    }

    /// The provider family (`claude` for `claude@work`), for its mark and color.
    public var family: String { String(id.split(separator: "@", maxSplits: 1).first ?? Substring(id)) }
}

/// CodexBar's cost overview over a rolling window (`QuotaOverview`).
public struct QuotaOverview: Equatable, Sendable {
    public struct ModelCost: Equatable, Sendable, Identifiable {
        public var id: String { providerID + "/" + model }
        public var model: String
        public var providerID: String
        public var providerName: String
        public var cost: Double
        public var tokens: Int64
    }

    public var totalTokens: Int64
    public var totalCost: Double
    public var currencyCode: String
    public var windowDays: Int
    public var providerCount: Int
    public var updatedAt: Int64?
    public var topModels: [ModelCost]

    init?(_ v: JSONValue?) {
        guard let v, case .object = v else { return nil }
        totalTokens = v["totalTokens"]?.int64Value ?? 0
        totalCost = v["totalCost"]?.lenientDouble ?? 0
        currencyCode = v["currencyCode"]?.stringValue ?? "USD"
        windowDays = v["windowDays"]?.lenientInt ?? 30
        providerCount = v["providerCount"]?.lenientInt ?? 0
        updatedAt = v["updatedAt"]?.int64Value
        topModels = (v["topModels"]?.arrayValue ?? []).compactMap { m in
            guard let name = m["modelName"]?.stringValue else { return nil }
            return ModelCost(model: name, providerID: m["providerId"]?.stringValue ?? "",
                             providerName: m["providerName"]?.stringValue ?? "", cost: m["cost"]?.lenientDouble ?? 0,
                             tokens: m["tokens"]?.int64Value ?? 0)
        }
    }
}

/// `GET /api/quotas` (every 30 s): `{providers, overview}`.
public struct QuotaReport: Equatable, Sendable {
    public var providers: [QuotaProvider]
    public var overview: QuotaOverview?

    public init(providers: [QuotaProvider], overview: QuotaOverview? = nil) {
        self.providers = providers
        self.overview = overview
    }

    public init(_ value: JSONValue?) {
        providers = (value?["providers"]?.arrayValue ?? []).compactMap(QuotaProvider.init)
        overview = QuotaOverview(value?["overview"])
    }

    /// The shared default provider list (Ollama stays off until ticked).
    public static let defaultProviders = ["claude", "codex", "antigravity", "grok", "vibe"]

    /// The providers a widget shows: its own `providers` option, else `config.codexBar.providers`, else the default.
    public static func wanted(options: JSONValue, config: JSONValue?) -> [String] {
        if let list = options["providers"]?.arrayValue { return list.compactMap(\.stringValue) }
        if let list = config?["codexBar"]?["providers"]?.arrayValue { return list.compactMap(\.stringValue) }
        return defaultProviders
    }

    /// Providers in `wanted`, also extra accounts (`claude@work` for `claude`), in the agent's order.
    public func providers(wanted: [String]) -> [QuotaProvider] {
        providers.filter { wanted.contains($0.id) || wanted.contains($0.family) }
    }
}

/// The paging of a quotas or CodexBar widget: cards at a time and rotation.
public struct QuotaPaging: Equatable, Sendable {
    /// Cards at a time (0 = all).
    public var pageSize: Int
    /// Seconds between pages; 0 = no rotation.
    public var interval: TimeInterval
    public var showOverview: Bool
    public var sessionDetails: Bool

    public init(options o: JSONValue, config: JSONValue?) {
        let shared = config?["codexBar"] ?? .null
        let rotate: Bool = o["rotate"]?.boolValue ?? shared["rotate"]?.boolValue ?? true
        if let n = o["pageSize"]?.lenientDouble { pageSize = max(0, min(6, Int(n.rounded(.down)))) }
        else { pageSize = shared["pageSize"]?.lenientInt ?? 2 }
        if !rotate { interval = 0 }
        else if let n = o["rotateInterval"]?.lenientDouble { interval = max(2, min(300, n)) }
        else { interval = shared["rotateInterval"]?.lenientDouble ?? 8 }
        showOverview = o["showOverview"]?.boolValue == true
        sessionDetails = o["sessionDetails"]?.boolValue != false
    }

    /// The cards shown at `date` out of `count`: a window of `pageSize` that moves on every `interval`.
    public func window(count: Int, at date: Date) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        guard pageSize > 0, pageSize < count else { return 0..<count }
        let pages = Int((Double(count) / Double(pageSize)).rounded(.up))
        let page = interval > 0 ? Int(date.timeIntervalSince1970 / interval) % pages : 0
        let start = page * pageSize
        return start..<min(count, start + pageSize)
    }
}

/// The quota ring's choice (`quotaring`): one provider and one of its limits.
public struct QuotaRingChoice: Equatable, Sendable {
    public var provider: String
    public var limitIndex: Int

    public init(options o: JSONValue) {
        provider = o["provider"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? "claude"
        limitIndex = max(0, o["limit"]?.lenientInt ?? 0)
    }

    public func pick(_ report: QuotaReport) -> (QuotaProvider, QuotaLimit?)? {
        guard let p = report.providers.first(where: { $0.id == provider }) else { return nil }
        return (p, p.limits.indices.contains(limitIndex) ? p.limits[limitIndex] : nil)
    }
}

/// `GET /api/llamaswap`: the local LLM router's state.
public struct LlamaSwapStatus: Equatable, Sendable, Decodable {
    public struct Request: Equatable, Sendable, Decodable, Identifiable {
        public var id: String
        public var model: String
        public var elapsedMs: Int
    }

    public var connected: Bool
    /// An address is set on the computer (only meaningful while not connected).
    public var configured: Bool?
    public var error: String?
    public var version: String?
    public var loadedModels: [String]
    public var genTps: Double?
    public var todayRequests: Int?
    public var todayInputTokens: Int64?
    public var todayOutputTokens: Int64?
    public var lastRequestAt: Int64?
    public var inflight: Int
    public var inflightRequests: [Request]

    public static let path = "/api/llamaswap"

    enum CodingKeys: String, CodingKey {
        case connected, configured, error, version, loadedModels, genTps, todayRequests, todayInputTokens,
             todayOutputTokens, lastRequestAt, inflight, inflightRequests
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        connected = (try? c.decodeIfPresent(Bool.self, forKey: .connected)) ?? false
        configured = try? c.decodeIfPresent(Bool.self, forKey: .configured)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        version = try? c.decodeIfPresent(String.self, forKey: .version)
        // models arrive as names; a newer agent may send objects with a name
        if let names = try? c.decodeIfPresent([String].self, forKey: .loadedModels) {
            loadedModels = names
        } else if let values = try? c.decodeIfPresent([JSONValue].self, forKey: .loadedModels) {
            loadedModels = values.compactMap { $0.stringValue ?? $0["name"]?.stringValue ?? $0["id"]?.stringValue }
        } else {
            loadedModels = []
        }
        genTps = try? c.decodeIfPresent(Double.self, forKey: .genTps)
        todayRequests = try? c.decodeIfPresent(Int.self, forKey: .todayRequests)
        todayInputTokens = try? c.decodeIfPresent(Int64.self, forKey: .todayInputTokens)
        todayOutputTokens = try? c.decodeIfPresent(Int64.self, forKey: .todayOutputTokens)
        lastRequestAt = try? c.decodeIfPresent(Int64.self, forKey: .lastRequestAt)
        inflightRequests = (try? c.decodeIfPresent([Request].self, forKey: .inflightRequests)) ?? []
        inflight = (try? c.decodeIfPresent(Int.self, forKey: .inflight)) ?? inflightRequests.count
    }
}

/// Number and time formats for the AI widgets.
public enum QuotaFormat {
    /// `1.2M`, `34.5k`, `812`, or `—`.
    public static func tokens(_ n: Int64?) -> String {
        guard let n else { return "—" }
        let d = Double(n)
        if d >= 1e6 { return String(format: "%.1fM", d / 1e6) }
        if d >= 1e3 { return String(format: "%.1fk", d / 1e3) }
        return String(n)
    }

    /// `2d 3h`, `4h 10m`, `12m`, `<1m`.
    public static func duration(ms: Double) -> String {
        let minutes = Int((max(0, ms) / 60_000).rounded(.down))
        if minutes < 1 { return "<1m" }
        let days = minutes / 1440, hours = (minutes % 1440) / 60, mins = minutes % 60
        if days > 0 { return hours > 0 ? "\(days)d \(hours)h" : "\(days)d" }
        if hours > 0 { return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h" }
        return "\(mins)m"
    }
}
