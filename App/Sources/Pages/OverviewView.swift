import DeskPanelKit
import SwiftUI

/// Every page of one host as a thumbnail (its landscape layout), and the panel's buttons: pause the computer's rules,
/// hold the page shown (no automatic switches), this computer's notifications, the connection screen, and the list of
/// computers, always-on display (S13) and the phone bridge on a macOS agent (S17).
struct OverviewView: View {
    let connection: HostConnection
    let layout: PanelLayout
    let current: Int
    /// The size of the window's page area, so thumbnails use this screen's landscape grid.
    let screen: CGSize
    let select: (Int) -> Void
    let showConnection: () -> Void
    let showComputers: () -> Void
    /// Automatic switching is paused on the page shown.
    var pagePaused = false
    var togglePagePause: () -> Void = {}
    /// The night screen is on until turned off (AOD).
    var aodOn = false
    var toggleAOD: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: 16)], spacing: 16) {
                        ForEach(layout.pages.indices, id: \.self) { index in
                            PageThumbnail(page: layout.pages[index], index: index, selected: index == current,
                                          grid: PanelGrid.design(width: screen.width, height: screen.height,
                                                                 tabletRows: layout.display.tabletRows)) {
                                select(index)
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                    // Clear of the section's rounded corners, which clip the row.
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
                Section {
                    if layout.pages.count > 1 {
                        Button(action: togglePagePause) {
                            OverviewRow(title: pagePaused ? L("Resume Page Switching") : L("Hold This Page"),
                                        symbol: pagePaused ? "play.circle" : "pause.circle", active: pagePaused)
                        }
                        .accessibilityIdentifier("overview-page-pause")
                    }
                    OverviewRulesRow(connection: connection)
                    Button(action: toggleAOD) {
                        OverviewRow(title: aodOn ? L("Always On: On") : L("Always On"), symbol: aodOn ? "moon.fill" : "moon", active: aodOn)
                    }
                    .accessibilityIdentifier("overview-aod")
                }
                Section {
                    NavigationLink {
                        InboxView(events: connection.events)
                    } label: {
                        OverviewRow(title: connection.events.inbox.isEmpty ? L("Notifications")
                                        : L("Notifications (\(connection.events.inbox.entries.count))"), symbol: "tray")
                    }
                    .accessibilityIdentifier("overview-inbox")
                    Button(action: showConnection) { OverviewRow(title: L("Connection"), symbol: "wifi") }
                        .accessibilityIdentifier("overview-connection")
                    if connection.bridge.settings?.supported == true {
                        // The macOS phone bridge's card is on the connection sheet.
                        Button(action: showConnection) { OverviewRow(title: L("Phone Bridge"), symbol: "doc.on.clipboard") }
                            .accessibilityIdentifier("overview-bridge")
                    }
                    Button(action: showComputers) { OverviewRow(title: L("Computers"), symbol: "desktopcomputer") }
                        .accessibilityIdentifier("overview-computers")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("overview-done")
                }
            }
        }
    }
}

/// A page's landscape layout in miniature: one glyph per widget, on this screen's design grid.
private struct PageThumbnail: View {
    let page: PanelPage
    let index: Int
    let selected: Bool
    let grid: GridSpec
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                PanelGridLayout(cols: grid.cols, rows: grid.rows, spacing: 3) {
                    ForEach(page.widgets.indices, id: \.self) { i in
                        let widget = page.widgets[i]
                        if let rect = PanelGrid.landscapePlace(widget, cols: grid.cols, rows: grid.rows) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color(.tertiarySystemFill))
                                .overlay {
                                    Image(systemName: WidgetCatalog.type(widget.type)?.category.symbol ?? "square.dashed")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                                .gridPlace(rect)
                        }
                    }
                }
                .aspectRatio(PanelGrid.phoneAspect * 6 / Double(grid.rows), contentMode: .fit)
                .padding(8)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 3)
                }
                HStack(spacing: 4) {
                    Text(verbatim: "\(index + 1)").foregroundStyle(.secondary).monospacedDigit()
                    if !page.icon.isEmpty { Text(page.icon) }
                    Text(PanelLayout.shownTitle(page)).lineLimit(1)
                }
                .font(.footnote.weight(selected ? .semibold : .regular))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Page \(index + 1), \(PanelLayout.shownTitle(page))"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("overview-tile-\(page.id)")
    }
}

/// One row of the sheet's lists: a tinted symbol and its title.
private struct OverviewRow: View {
    let title: String
    let symbol: String
    /// The switch this row stands for is on.
    var active = false

    var body: some View {
        Label {
            Text(title).foregroundStyle(Color.primary)
        } icon: {
            Image(systemName: symbol).foregroundStyle(active ? AnyShapeStyle(.orange) : AnyShapeStyle(.tint))
        }
    }
}

/// Pauses this computer's rules for an hour or resumes them, while it is online.
private struct OverviewRulesRow: View {
    let connection: HostConnection
    @State private var sending = false
    @State private var answered: Date??
    @State private var failure: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let online = connection.phase(at: context.date) == .online
            let pausedUntil = pausedUntil(now: context.date)
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    toggleRules(resume: pausedUntil != nil)
                } label: {
                    if let pausedUntil {
                        OverviewRow(title: L("Rules paused until \(pausedUntil.formatted(date: .omitted, time: .shortened))"),
                                    symbol: "play.fill", active: true)
                    } else {
                        OverviewRow(title: L("Pause Rules for 1 Hour"), symbol: "pause.fill")
                    }
                }
                .disabled(sending || !online)
                .accessibilityIdentifier("overview-rules")
                if let failure {
                    Text(failure).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: connection.state?.rulesPaused) { answered = nil } // the state has caught up
    }

    /// The pause the agent reported last: the command's own answer until the next state carries it.
    private func pausedUntil(now: Date) -> Date? {
        let fromState = connection.state?.rulesPaused.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
        let until = answered ?? fromState
        guard let until, until > now else { return nil }
        return until
    }

    private func toggleRules(resume: Bool) {
        sending = true
        failure = nil
        Task {
            do {
                answered = .some(try await connection.pauseRules(minutes: resume ? 0 : 60))
            } catch HostCommandError.refused(let status) {
                failure = L("The computer refused (\(status)).")
            } catch {
                failure = L("\(connection.credentials.name) did not answer. Try again.")
            }
            sending = false
        }
    }
}
