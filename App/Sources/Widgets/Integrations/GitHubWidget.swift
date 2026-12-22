import DeskPanelKit
import SwiftUI

/// GitHub (`github`): review requests, the user's pull requests with CI and review state, and (when the widget
/// asks) the unread notifications, from the host's `work` feed. A tap opens the pull request on the phone (the
/// GitHub app takes it when installed); nothing is sent to the computer.
struct GitHubWidget: View {
    let context: WidgetContext
    @Environment(\.openURL) private var openURL

    private var snapshot: GitHubSnapshot? { GitHubSnapshot.from(work: context.session.work) }
    private var listsNotes: Bool { DeckOptions(context.options).bool("notifications") == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                WidgetHeader(title: "GitHub", symbol: "arrow.triangle.pull")
                Spacer(minLength: 4)
                if let user = snapshot?.user { Text("@" + user).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                if let snapshot {
                    Label(snapshot.notificationText, systemImage: "bell").font(.caption2.weight(.semibold))
                        .foregroundStyle(snapshot.notifications > 0 ? Color.primary : Color.secondary)
                }
            }
            if let snapshot {
                IntegrationTicking(seconds: 60) { now in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            if listsNotes, !snapshot.notificationItems.isEmpty {
                                section(L("Notifications"), count: snapshot.notificationText)
                                ForEach(Array(snapshot.notificationItems.prefix(12).enumerated()), id: \.offset) { _, note in
                                    noteRow(note, now: now)
                                }
                            }
                            section(L("Review requests"), count: "\(snapshot.reviewRequests.count)")
                            if snapshot.reviewRequests.isEmpty {
                                Text("No review requests").font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(Array(snapshot.reviewRequests.enumerated()), id: \.offset) { _, pr in prRow(pr, mine: false) }
                            section(L("My pull requests"), count: "\(snapshot.myPrs.count)")
                            if snapshot.myPrs.isEmpty {
                                Text("No open pull requests").font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(Array(snapshot.myPrs.enumerated()), id: \.offset) { _, pr in prRow(pr, mine: true) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                if let error = snapshot.error {
                    Text("GitHub: " + error).font(.caption2).foregroundStyle(.orange).lineLimit(3)
                }
            } else {
                WidgetMessage(text: L("Waiting for GitHub data…"), symbol: "arrow.triangle.pull")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func section(_ title: String, count: String) -> some View {
        HStack {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            Spacer()
            Text(count).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
        }
    }

    private func prRow(_ pr: GitHubPullRequest, mine: Bool) -> some View {
        Button {
            if let url = pr.url {
                DeckHaptics.tap()
                openURL(url)
            }
        } label: {
            HStack(spacing: 6) {
                if mine {
                    checks(pr.checks)
                } else {
                    Image(systemName: "eye").font(.caption).foregroundStyle(.secondary).frame(width: 16)
                }
                Text(pr.label).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                Text(pr.title).font(.callout).lineLimit(1).opacity(pr.draft ? 0.6 : 1)
                Spacer(minLength: 4)
                if mine, let review = pr.reviewText {
                    Text(review).font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill((review == "approved" ? Color.green : Color.orange).opacity(0.2)))
                        .foregroundStyle(review == "approved" ? Color.green : Color.orange)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(pr.url == nil)
        .accessibilityElement(children: .combine)
        .accessibilityHint(pr.url == nil ? "" : L("Opens the pull request"))
        .accessibilityIdentifier("github-pr-\(pr.label)")
    }

    private func checks(_ checks: GitHubPullRequest.Checks) -> some View {
        let (symbol, color): (String, Color) = {
            switch checks {
            case .passed: return ("checkmark.circle.fill", .green)
            case .failed: return ("xmark.circle.fill", .red)
            case .pending: return ("circle.dotted.circle", .orange)
            case .none: return ("minus.circle", .secondary)
            }
        }()
        return Image(systemName: symbol).font(.caption).foregroundStyle(color).frame(width: 16)
            .accessibilityLabel({
                switch checks {
                case .passed: return L("Checks passed")
                case .failed: return L("Checks failed")
                case .pending: return L("Checks running")
                case .none: return L("No checks")
                }
            }())
    }

    private func noteRow(_ note: GitHubNote, now: Date) -> some View {
        Button {
            if let url = note.url { openURL(url) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: note.type == "PullRequest" ? "arrow.triangle.pull" : note.type == "Issue" ? "smallcircle.filled.circle" : "bell")
                    .font(.caption).foregroundStyle(.secondary).frame(width: 16)
                Text((note.repo.split(separator: "/").last.map(String.init) ?? note.repo) + (note.number > 0 ? "#\(note.number)" : ""))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                Text(note.title).font(.callout).lineLimit(1)
                Spacer(minLength: 4)
                if note.updated > 0 {
                    Text(PushFormat.duration(now.timeIntervalSince1970 - Double(note.updated) / 1000)).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(note.url == nil)
        .accessibilityElement(children: .combine)
    }
}
