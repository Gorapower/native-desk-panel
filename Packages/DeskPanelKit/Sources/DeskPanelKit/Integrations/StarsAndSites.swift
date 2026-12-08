// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/github-stars.js` and
// `www/widgets/websites.js`.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// GitHub stars (`github-stars`, agent 0.10.9+): `GET /api/github-stars`, read by the agent from api.github.com.
// Website status (`websites`, agent 0.10.14+): `GET /api/websites`, checked by the agent.

public struct GitHubStarsAnswer: Decodable, Equatable, Sendable {
    public var repos: [GitHubStarsRepo]
    /// Agent clock, Unix ms.
    public var at: Int64?

    enum CodingKeys: String, CodingKey { case repos, at }

    public init(repos: [GitHubStarsRepo], at: Int64? = nil) {
        self.repos = repos
        self.at = at
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        repos = c.lenient(.repos) ?? []
        at = c.lenientInt(.at)
    }

    public static let path = "/api/github-stars"
    public static let interval: TimeInterval = 60
}

public struct GitHubStarsRepo: Decodable, Equatable, Sendable {
    public var repo: String
    public var stars: Int?
    public var today: Int?
    public var week: Int?
    public var weekDays: Int?
    /// `notFound`, `rateLimited`, `network`, `other`, `tooMany`.
    public var error: String?
    public var updated: Int64?

    public init(repo: String, stars: Int? = nil, today: Int? = nil, week: Int? = nil, weekDays: Int? = nil,
                error: String? = nil, updated: Int64? = nil) {
        self.repo = repo
        self.stars = stars
        self.today = today
        self.week = week
        self.weekDays = weekDays
        self.error = error
        self.updated = updated
    }

    enum CodingKeys: String, CodingKey { case repo, stars, today, week, weekDays, error, updated }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        repo = c.lenient(.repo) ?? ""
        stars = c.lenientInt(.stars).map(Int.init)
        today = c.lenientInt(.today).map(Int.init)
        week = c.lenientInt(.week).map(Int.init)
        weekDays = c.lenientInt(.weekDays).map(Int.init)
        error = c.lenient(.error, String.self).flatMap { $0.isEmpty ? nil : $0 }
        updated = c.lenientInt(.updated)
    }
}

public enum GitHubStars {
    /// `owner/name` from `owner/name`, a github.com address or one ending in `.git`; nil when it is not one.
    public static func normalize(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://github.com/", "http://github.com/", "https://www.github.com/", "github.com/"]
            where t.lowercased().hasPrefix(prefix) {
            t = String(t.dropFirst(prefix.count))
        }
        while t.hasSuffix("/") { t.removeLast() }
        if t.lowercased().hasSuffix(".git") { t = String(t.dropLast(4)) }
        let parts = t.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ part in
            !part.isEmpty && part.allSatisfy { $0.isLetter || $0.isNumber || "-_.".contains($0) } && part.allSatisfy(\.isASCII)
        }) else { return nil }
        return t
    }

    /// One row of the widget: what it lists (in its order), matched case-insensitively to the agent's answer.
    public struct Row: Equatable, Sendable {
        public var entry: String
        /// nil: not `owner/name`.
        public var repo: String?
        public var found: GitHubStarsRepo?

        public var owner: String { repo.map { String($0.split(separator: "/")[0]) } ?? "" }
        public var name: String { repo.map { String($0.split(separator: "/")[1]) } ?? entry }
    }

    /// The widget's `repos` (an array of strings).
    public static func rows(options: JSONValue, answer: GitHubStarsAnswer?) -> [Row] {
        let entries = (options["repos"]?.arrayValue ?? []).compactMap(\.stringValue)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return entries.map { entry in
            let repo = normalize(entry)
            let found = repo.flatMap { r in answer?.repos.first { $0.repo.lowercased() == r.lowercased() } }
            return Row(entry: entry, repo: repo, found: found)
        }
    }

    /// The line instead of the count: an error (unless only GitHub could not be reached and a count is known).
    public static func problem(_ repo: GitHubStarsRepo) -> String? {
        guard let error = repo.error, repo.stars == nil || error != "network" else { return nil }
        switch error {
        case "notFound": return L("Not found, or not public")
        case "rateLimited": return L("GitHub’s hourly limit is reached; the computer tries again later")
        case "network": return L("GitHub could not be reached")
        case "tooMany": return L("Over 8 repositories in all: not read")
        default: return L("GitHub did not answer as expected")
        }
    }

    /// "+3", "−2" (minus sign), "±0".
    public static func change(_ n: Int) -> String {
        n > 0 ? "+\(n)" : n < 0 ? "\u{2212}\(-n)" : "±0"
    }

    public static var empty: String { L("List repositories (owner/name) in the widget’s settings on the computer.") }
    public static var notARepo: String { L("Not a repository: use owner/name") }
}

public struct WebsitesAnswer: Decodable, Equatable, Sendable {
    public var enabled: Bool
    public var sites: [WebsiteStatus]

    public init(enabled: Bool, sites: [WebsiteStatus]) {
        self.enabled = enabled
        self.sites = sites
    }

    enum CodingKeys: String, CodingKey { case enabled, sites }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.lenient(.enabled) ?? false
        sites = c.lenient(.sites) ?? []
    }

    public static let path = "/api/websites"
    public static let interval: TimeInterval = 15
}

public struct WebsiteStatus: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// `off`, `checking`, `up`, `down`.
    public var state: String
    public var code: Int?
    public var ms: Int?
    /// With `down`: `status`, `word`, `tls`, `dns`, `refused`, `timeout`, `other`.
    public var errorKind: String?
    public var checked: Int64?

    public init(id: String, name: String, state: String, code: Int? = nil, ms: Int? = nil, errorKind: String? = nil,
                checked: Int64? = nil) {
        self.id = id
        self.name = name
        self.state = state
        self.code = code
        self.ms = ms
        self.errorKind = errorKind
        self.checked = checked
    }

    enum CodingKeys: String, CodingKey { case id, name, state, code, ms, errorKind, checked }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(.id) ?? ""
        name = c.lenient(.name) ?? id
        state = c.lenient(.state) ?? "checking"
        code = c.lenientInt(.code).map(Int.init)
        ms = c.lenientInt(.ms).map(Int.init)
        errorKind = c.lenient(.errorKind)
        checked = c.lenientInt(.checked)
    }

    /// The text beside the name.
    public func detail(times: Bool) -> String {
        switch state {
        case "down":
            let reason: String
            switch errorKind ?? "" {
            case "status": reason = L("unexpected status")
            case "word": reason = L("word not found")
            case "tls": reason = L("certificate refused")
            case "dns": reason = L("name not found")
            case "refused": reason = L("connection refused")
            case "timeout": reason = L("no answer")
            default: reason = L("failed")
            }
            return code.map { "\($0) · \(reason)" } ?? reason
        case "up":
            if times, let ms { return "\(ms) ms" }
            return code.map(String.init) ?? L("Up")
        case "off": return L("Not checked")
        default: return L("Checking…")
        }
    }
}

public struct WebsitesOptions: Sendable {
    /// Names or ids, lower-cased; empty shows every site.
    public var sites: [String]
    public var times: Bool
    public var autoHide: Bool

    public init(_ options: JSONValue) {
        let o = DeckOptions(options)
        sites = (o.string("sites") ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        times = o.bool("times") ?? true
        autoHide = o.bool("autoHide") ?? false
    }

    /// The sites shown, in the computer's order: an entry matches an id first, else a name.
    public func shown(_ all: [WebsiteStatus]) -> [WebsiteStatus] {
        guard !sites.isEmpty else { return all }
        var keep = Set<String>()
        for entry in sites {
            if let site = all.first(where: { $0.id.lowercased() == entry }) ?? all.first(where: { $0.name.lowercased() == entry }) {
                keep.insert(site.id)
            }
        }
        return all.filter { keep.contains($0.id) }
    }

    /// `autoHide`: the card steps aside while every shown site is up.
    public func hidden(_ answer: WebsitesAnswer?) -> Bool {
        guard autoHide, let answer, answer.enabled else { return false }
        let shown = shown(answer.sites)
        return !shown.isEmpty && shown.allSatisfy { $0.state == "up" }
    }
}
