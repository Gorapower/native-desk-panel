// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/basic.js` (`W.github`) and
// `www/main.js` (`prRow`), with the records of `agent/PhoneBox.Agent/GitHubMonitor.cs`.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// GitHub (`github`, agent 0.6.2 or earlier): review requests, the user's pull requests with CI and review state, and
// unread notifications, from the `github` part of the host's `GET /api/work` (read by the agent with the `gh` CLI).
// No command: a tap opens the pull request on the phone.

public struct GitHubSnapshot: Decodable, Equatable, Sendable {
    public var user: String?
    /// Unread notifications (at most 50 counted).
    public var notifications: Int
    public var reviewRequests: [GitHubPullRequest]
    public var myPrs: [GitHubPullRequest]
    public var updatedAt: Int64?
    /// The `gh` error ("gh auth login"…), shown as it is.
    public var error: String?
    /// Only while a GitHub widget on the computer lists the notifications.
    public var notificationItems: [GitHubNote]

    enum CodingKeys: String, CodingKey { case user, notifications, reviewRequests, myPrs, updatedAt, error, notificationItems }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        user = c.lenient(.user, String.self).flatMap { $0.isEmpty ? nil : $0 }
        notifications = Int(c.lenientInt(.notifications) ?? 0)
        reviewRequests = c.lenient(.reviewRequests) ?? []
        myPrs = c.lenient(.myPrs) ?? []
        updatedAt = c.lenientInt(.updatedAt)
        error = c.lenient(.error, String.self).flatMap { $0.isEmpty ? nil : $0 }
        notificationItems = c.lenient(.notificationItems) ?? []
    }

    /// The `github` part of the host's `work` feed.
    public static func from(work: JSONValue?) -> GitHubSnapshot? {
        guard let github = work?["github"], github != .null else { return nil }
        return try? JSONDecoder().decode(GitHubSnapshot.self, from: Data(PushFormat.json(github).utf8))
    }

    /// "7", "50+".
    public var notificationText: String { notifications >= 50 ? "50+" : "\(notifications)" }
}

public struct GitHubPullRequest: Decodable, Equatable, Sendable {
    public var repo: String
    public var number: Int
    public var title: String
    public var author: String?
    public var draft: Bool
    /// `APPROVED`, `CHANGES_REQUESTED`, `REVIEW_REQUIRED`, or nil.
    public var review: String?
    /// The last commit's checks: `SUCCESS`, `FAILURE`, `ERROR`, `PENDING`, `EXPECTED`, or nil.
    public var ci: String?

    enum CodingKeys: String, CodingKey { case repo, number, title, author, draft, review, ci }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        repo = c.lenient(.repo) ?? ""
        number = Int(c.lenientInt(.number) ?? 0)
        title = c.lenient(.title) ?? ""
        author = c.lenient(.author)
        draft = c.lenient(.draft) ?? false
        review = c.lenient(.review)
        ci = c.lenient(.ci)
    }

    public enum Checks: Equatable, Sendable { case passed, failed, pending, none }

    public var checks: Checks {
        switch ci?.uppercased() {
        case "SUCCESS": return .passed
        case "FAILURE", "ERROR": return .failed
        case "PENDING", "EXPECTED": return .pending
        default: return .none
        }
    }

    /// "approved", "changes", or nil.
    public var reviewText: String? {
        switch review {
        case "APPROVED": return L("approved")
        case "CHANGES_REQUESTED": return L("changes")
        default: return nil
        }
    }

    /// `name#123`.
    public var label: String { (repo.split(separator: "/").last.map(String.init) ?? repo) + "#\(number)" }

    /// `https://github.com/<owner>/<name>/pull/<n>`, built here from the repository and number (nil when either is not
    /// one). iOS hands it to the GitHub app when it is installed.
    public var url: URL? { GitHubLink.pullRequest(repo: repo, number: number) }
}

public struct GitHubNote: Decodable, Equatable, Sendable {
    public var repo: String
    public var title: String
    /// `PullRequest`, `Issue`, `Release`, `CheckSuite`, `Discussion`, `Commit`…
    public var type: String
    public var reason: String?
    public var number: Int
    /// Unix ms.
    public var updated: Int64

    enum CodingKeys: String, CodingKey { case repo, title, type, reason, number, updated }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        repo = c.lenient(.repo) ?? ""
        title = c.lenient(.title) ?? ""
        type = c.lenient(.type) ?? ""
        reason = c.lenient(.reason)
        number = Int(c.lenientInt(.number) ?? 0)
        updated = c.lenientInt(.updated) ?? 0
    }

    public var url: URL? { type == "PullRequest" ? GitHubLink.pullRequest(repo: repo, number: number) : nil }
}

public enum GitHubLink {
    public static func pullRequest(repo: String, number: Int) -> URL? {
        guard number > 0, let repo = GitHubStars.normalize(repo) else { return nil }
        return URL(string: "https://github.com/\(repo)/pull/\(number)")
    }
}
