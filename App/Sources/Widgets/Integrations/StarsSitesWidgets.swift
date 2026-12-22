import DeskPanelKit
import SwiftUI

/// GitHub stars (`github-stars`): the star count of each repository the widget lists, with today's and the week's
/// change, read by the computer from GitHub.
struct GitHubStarsWidget: View {
    let context: WidgetContext
    @State private var feed: ServiceFeed<GitHubStarsAnswer>

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: ServiceFeed<GitHubStarsAnswer>.for(context.connection, path: GitHubStarsAnswer.path,
                                                                       interval: { _ in GitHubStarsAnswer.interval }))
    }

    @Environment(\.widgetSpace) private var space
    /// The count goes under the name, and "owner/name" takes two lines where there is room.
    private var isNarrow: Bool { space.size.width < 200 }
    private var wrapsName: Bool { isNarrow && space.size.height >= 72 }
    private var changes: Bool { DeckOptions(context.options).bool("changes") ?? true }

    var body: some View {
        ServiceCard(title: DeckOptions(context.options).title ?? L("GitHub stars"), symbol: "star.fill", tint: .yellow, note: { answer in
            answer.repos.compactMap(\.updated).max().map { CalendarText.time(Date(timeIntervalSince1970: Double($0) / 1000)) } ?? ""
        }, feed: feed) { answer in
            let rows = GitHubStars.rows(options: context.options, answer: answer)
            if rows.isEmpty {
                WidgetMessage(text: GitHubStars.empty, symbol: "star")
            } else {
                WidgetRows(data: IndexedRow.rows(rows), scrolls: true, varies: wrapsName) { repoRow($0.value) }.fillsRowCard()
            }
        }
    }

    private func repoRow(_ row: GitHubStars.Row) -> some View {
        let problem = row.repo == nil ? GitHubStars.notARepo : row.found.flatMap(GitHubStars.problem)
        return WidgetRow(title: wrapsName ? row.repo ?? row.name : row.name,
                         titleNote: row.repo == nil || isNarrow ? "" : row.owner, titleLines: wrapsName ? 2 : 1,
                         detail: detail(row, problem: problem)) {
            if problem != nil { StatusMark(tone: .warning) }
        } trailing: {
            if let stars = row.found?.stars, !isNarrow {
                HStack(spacing: 3) {
                    Text(stars.formatted()).font(.subheadline.weight(.semibold))
                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow).accessibilityHidden(true)
                }
                .lineLimit(1)
                .fixedSize()
            }
        }
        .accessibilityValue(isNarrow && !wrapsName && row.repo != nil ? row.owner : "")
    }

    /// Why there is no count, or today's and the week's change. Always there, so that all rows have one height.
    private func detail(_ row: GitHubStars.Row, problem: String?) -> Text {
        if let problem { return Text(problem) }
        guard let found = row.found, found.stars != nil else { return Text("Loading…") }
        var parts: [Text] = []
        if isNarrow, let stars = found.stars {
            parts.append(Text(Image(systemName: "star.fill")).foregroundStyle(.yellow) + Text(" " + stars.formatted()).foregroundStyle(.primary))
        }
        guard changes else { return parts.first ?? Text(verbatim: " ") }
        if let today = found.today { parts.append(change(L("\(GitHubStars.change(today)) today"), today)) }
        if let week = found.week, let days = found.weekDays { parts.append(change(L("\(GitHubStars.change(week)) in \(days) days"), week)) }
        guard let first = parts.first else { return Text(verbatim: " ") }
        return parts.dropFirst().reduce(first) { $0 + Text(verbatim: " · ") + $1 }
    }

    private func change(_ text: String, _ n: Int) -> Text {
        Text(text).foregroundStyle(n > 0 ? Color.green : n < 0 ? Color.red : Color.secondary)
    }
}

/// Website status (`websites`): up or down for the sites the computer checks, with response time. With
/// `autoHide`, no card is drawn while every shown site is up (registered bare: it draws its own card).
struct WebsitesWidget: View {
    let context: WidgetContext
    @State private var feed: ServiceFeed<WebsitesAnswer>

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: ServiceFeed<WebsitesAnswer>.for(context.connection, path: WebsitesAnswer.path,
                                                                    interval: { _ in WebsitesAnswer.interval }))
    }

    private var options: WebsitesOptions { WebsitesOptions(context.options) }

    var body: some View {
        Group {
            if options.hidden(feed.value), feed.lastError == nil {
                Color.clear.watching([feed]).accessibilityHidden(true)
            } else {
                ServiceCard(title: title, symbol: "globe", tint: .blue, note: { down($0) > 0 ? "" : checked($0) }, feed: feed) { answer in
                    if down(answer) > 0 { Tag(text: L("\(down(answer)) down"), tint: .red) }
                } content: { answer in
                    let shown = options.shown(answer.sites)
                    if !answer.enabled {
                        WidgetMessage(text: L("Turn on Website status in the computer’s settings (General)."), symbol: "globe")
                    } else if shown.isEmpty {
                        WidgetMessage(text: L("No sites. Add them in the computer’s settings (General › Website status)."), symbol: "globe")
                    } else {
                        SiteRows(title: title, sites: shown, down: down(answer), checked: checked(answer), times: options.times)
                    }
                }
                .widgetCard()
            }
        }
    }

    private var title: String { DeckOptions(context.options).title ?? L("Websites") }

    private func down(_ answer: WebsitesAnswer) -> Int { options.shown(answer.sites).filter { $0.state == "down" }.count }

    private func checked(_ answer: WebsitesAnswer) -> String {
        answer.sites.compactMap(\.checked).max().map { CalendarText.time(Date(timeIntervalSince1970: Double($0) / 1000)) } ?? ""
    }
}

private struct SiteRows: View {
    let title: String
    let sites: [WebsiteStatus]
    let down: Int
    let checked: String
    let times: Bool
    @Environment(\.widgetSpace) private var space

    private enum Row: Identifiable {
        case summary, site(WebsiteStatus)

        var id: String {
            switch self {
            case .summary: return "summary"
            case let .site(site): return "site/" + site.id
            }
        }
    }

    var body: some View {
        // A card of one row has no header: it starts with what the header says.
        let isRow = space.size.height < 72
        WidgetRows(data: (isRow ? [.summary] : []) + sites.map(Row.site), spacing: 1, scrolls: true) { row in
            switch row {
            case .summary:
                WidgetRow(title: title, note: down > 0 ? L("\(down) down") : checked) { StatusMark(tone: down > 0 ? .bad : .good) }
            case let .site(site):
                WidgetRow(title: site.name, note: site.detail(times: times)) {
                    StatusMark(tone: site.state == "up" ? .good : site.state == "down" ? .bad : .off)
                }
            }
        }
        .fillsRowCard()
    }
}
