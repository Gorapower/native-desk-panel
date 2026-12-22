import DeskPanelKit
import SwiftUI

/// GitHub (`github`): review requests, the user's pull requests with CI and review state, and (when the widget
/// asks) the unread notifications, from the host's `work` feed. A tap opens the pull request on the phone (the
/// GitHub app takes it when installed); nothing is sent to the computer.
struct GitHubWidget: View {
    let context: WidgetContext
    @Environment(\.openURL) private var openURL
    @Environment(\.widgetSpace) private var space

    /// The repository goes under the title.
    private var isNarrow: Bool { space.size.width < 300 }

    private var snapshot: GitHubSnapshot? { GitHubSnapshot.from(work: context.session.work) }
    private var listsNotes: Bool { DeckOptions(context.options).bool("notifications") == true }

    private enum Row: Identifiable {
        case section(String, count: String)
        case empty(String)
        case note(Int, GitHubNote)
        case pull(Int, GitHubPullRequest, mine: Bool)

        var id: String {
            switch self {
            case let .section(title, _): return "section/" + title
            case let .empty(text): return "empty/" + text
            case let .note(index, _): return "note/\(index)"
            case let .pull(index, _, mine): return "pull/\(mine)/\(index)"
            }
        }
    }

    private func rows(_ s: GitHubSnapshot) -> [Row] {
        var rows: [Row] = []
        if listsNotes, !s.notificationItems.isEmpty {
            rows.append(.section(L("Notifications"), count: s.notificationText))
            rows += s.notificationItems.prefix(12).enumerated().map { .note($0.offset, $0.element) }
        }
        rows.append(.section(L("Review requests"), count: "\(s.reviewRequests.count)"))
        rows += s.reviewRequests.isEmpty ? [.empty(L("No review requests"))]
            : s.reviewRequests.enumerated().map { .pull($0.offset, $0.element, mine: false) }
        rows.append(.section(L("My pull requests"), count: "\(s.myPrs.count)"))
        rows += s.myPrs.isEmpty ? [.empty(L("No open pull requests"))] : s.myPrs.enumerated().map { .pull($0.offset, $0.element, mine: true) }
        return rows
    }

    var body: some View {
        ControlCard(title: "GitHub", symbol: "arrow.triangle.pull", tint: .purple, note: snapshot?.user.map { "@" + $0 } ?? "") {
            if let snapshot {
                Label(snapshot.notificationText, systemImage: snapshot.notifications > 0 ? "bell.fill" : "bell")
                    .labelStyle(.titleAndIcon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(snapshot.notifications > 0 ? Color.primary : Color.secondary)
                    .fixedSize()
            }
        } content: {
            if let snapshot {
                VStack(alignment: .leading, spacing: 6) {
                    IntegrationTicking(seconds: 60) { now in
                        WidgetRows(data: rows(snapshot), spacing: isNarrow ? 6 : 3, varies: true) { row in
                            switch row {
                            case let .section(title, count):
                                HStack {
                                    Text(title)
                                    Spacer(minLength: 4)
                                    Text(count).monospacedDigit()
                                }
                                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.top, row.id == rows(snapshot).first?.id ? 0 : 6)
                            case let .empty(text): Text(text).font(.footnote).foregroundStyle(.secondary)
                            case let .note(_, note): noteRow(note, now: now)
                            case let .pull(_, pull, mine): prRow(pull, mine: mine)
                            }
                        }
                    }
                    if let error = snapshot.error { ControlNote(text: "GitHub: " + error, isWarning: true) }
                }
            } else {
                WidgetMessage(text: L("Waiting for GitHub data…"), symbol: "arrow.triangle.pull")
            }
        }
    }

    private func prRow(_ pr: GitHubPullRequest, mine: Bool) -> some View {
        Button {
            if let url = pr.url {
                DeckHaptics.tap()
                openURL(url)
            }
        } label: {
            WidgetRow(title: pr.title, titleNote: isNarrow ? "" : pr.label, detail: isNarrow ? Text(pr.label) : nil) {
                if mine {
                    checks(pr.checks)
                } else {
                    Image(systemName: "eye.fill").font(.footnote).foregroundStyle(.secondary).frame(minWidth: 18).accessibilityHidden(true)
                }
            } trailing: {
                if mine, let review = pr.reviewText { Tag(text: review, tint: review == "approved" ? .green : .orange) }
            }
            .opacity(pr.draft ? 0.6 : 1)
        }
        .buttonStyle(PressedStyle())
        .disabled(pr.url == nil)
        .accessibilityHint(pr.url == nil ? "" : L("Opens the pull request"))
        .accessibilityIdentifier("github-pr-\(pr.label)")
    }

    private func checks(_ checks: GitHubPullRequest.Checks) -> some View {
        let (tone, label): (StatusMark.Tone, String) = {
            switch checks {
            case .passed: return (.good, L("Checks passed"))
            case .failed: return (.bad, L("Checks failed"))
            case .pending: return (.busy, L("Checks running"))
            case .none: return (.off, L("No checks"))
            }
        }()
        return StatusMark(tone: tone).accessibilityHidden(false).accessibilityLabel(label)
    }

    private func noteRow(_ note: GitHubNote, now: Date) -> some View {
        Button {
            if let url = note.url { openURL(url) }
        } label: {
            let label = (note.repo.split(separator: "/").last.map(String.init) ?? note.repo) + (note.number > 0 ? "#\(note.number)" : "")
            WidgetRow(title: note.title, titleNote: isNarrow ? "" : label, detail: isNarrow ? Text(label) : nil,
                      note: note.updated > 0 ? PushFormat.duration(now.timeIntervalSince1970 - Double(note.updated) / 1000) : "") {
                Image(systemName: note.type == "PullRequest" ? "arrow.triangle.pull" : note.type == "Issue" ? "smallcircle.filled.circle" : "bell")
                    .font(.footnote).foregroundStyle(.secondary).frame(minWidth: 18).accessibilityHidden(true)
            }
        }
        .buttonStyle(PressedStyle())
        .disabled(note.url == nil)
    }
}
