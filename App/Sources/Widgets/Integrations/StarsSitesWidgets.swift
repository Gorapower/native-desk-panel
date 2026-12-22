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

    private var changes: Bool { DeckOptions(context.options).bool("changes") ?? true }

    var body: some View {
        IntegrationCard(title: DeckOptions(context.options).title ?? L("GitHub stars"), symbol: "star", feed: feed) { answer in
            if let updated = answer.repos.compactMap(\.updated).max() {
                Text(CalendarText.time(Date(timeIntervalSince1970: Double(updated) / 1000)))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        } content: { answer in
            let rows = GitHubStars.rows(options: context.options, answer: answer)
            if rows.isEmpty {
                WidgetMessage(text: GitHubStars.empty, symbol: "star")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in repoRow(row) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    @ViewBuilder
    private func repoRow(_ row: GitHubStars.Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                if row.repo != nil {
                    Text(row.owner + "/").font(.caption).foregroundStyle(.secondary)
                }
                Text(row.name).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 6)
                if let stars = row.found?.stars {
                    Label(stars.formatted(), systemImage: "star.fill").font(.callout.weight(.semibold)).monospacedDigit()
                        .labelStyle(.titleAndIcon)
                }
            }
            if row.repo == nil {
                Text(GitHubStars.notARepo).font(.caption2).foregroundStyle(.orange)
            } else if let found = row.found, let problem = GitHubStars.problem(found) {
                Text(problem).font(.caption2).foregroundStyle(.orange).lineLimit(2)
            } else if row.found?.stars == nil {
                Text("Loading…").font(.caption2).foregroundStyle(.secondary)
            } else if changes, let found = row.found {
                HStack(spacing: 6) {
                    if let today = found.today { chip(L("\(GitHubStars.change(today)) today"), today) }
                    if let week = found.week, let days = found.weekDays { chip(L("\(GitHubStars.change(week)) in \(days) days"), week) }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func chip(_ text: String, _ n: Int) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold)).monospacedDigit()
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill((n > 0 ? Color.green : n < 0 ? Color.red : Color.gray).opacity(0.18)))
            .foregroundStyle(n > 0 ? Color.green : n < 0 ? Color.red : Color.secondary)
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
                IntegrationCard(title: DeckOptions(context.options).title ?? L("Websites"), symbol: "globe", feed: feed) { answer in
                    let down = options.shown(answer.sites).filter { $0.state == "down" }.count
                    if down > 0 {
                        Text(L("\(down) down")).font(.caption2.weight(.semibold)).foregroundStyle(.red)
                    } else if let checked = answer.sites.compactMap(\.checked).max() {
                        Text(CalendarText.time(Date(timeIntervalSince1970: Double(checked) / 1000)))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                } content: { answer in
                    let shown = options.shown(answer.sites)
                    if !answer.enabled {
                        WidgetMessage(text: L("Turn on Website status in the computer’s settings (General)."), symbol: "globe")
                    } else if shown.isEmpty {
                        WidgetMessage(text: L("No sites. Add them in the computer’s settings (General › Website status)."), symbol: "globe")
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(shown) { site in
                                    HStack(spacing: 8) {
                                        IntegrationDot(color: site.state == "up" ? IntegrationTone.good
                                                : site.state == "down" ? IntegrationTone.bad : IntegrationTone.off)
                                        Text(site.name).font(.callout.weight(.medium)).lineLimit(1)
                                        Spacer(minLength: 4)
                                        Text(site.detail(times: options.times)).font(.caption).monospacedDigit()
                                            .foregroundStyle(site.state == "down" ? Color.red : Color.secondary).lineLimit(1)
                                    }
                                    .accessibilityElement(children: .combine)
                                }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                }
                .widgetCard()
            }
        }
    }
}
