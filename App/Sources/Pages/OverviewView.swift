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
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: 14)], spacing: 14) {
                        ForEach(layout.pages.indices, id: \.self) { index in
                            PageThumbnail(page: layout.pages[index], index: index, selected: index == current,
                                          grid: PanelGrid.design(width: screen.width, height: screen.height,
                                                                 tabletRows: layout.display.tabletRows)) {
                                select(index)
                            }
                        }
                    }
                    OverviewButtons(connection: connection, showConnection: showConnection, showComputers: showComputers)
                    HStack(spacing: 10) {
                        if layout.pages.count > 1 {
                            Button(action: togglePagePause) {
                                Label(pagePaused ? L("Resume Page Switching") : L("Hold This Page"),
                                      systemImage: pagePaused ? "play.circle" : "pause.circle")
                            }
                            .tint(pagePaused ? .orange : nil)
                            .accessibilityIdentifier("overview-page-pause")
                        }
                        NavigationLink {
                            InboxView(events: connection.events)
                        } label: {
                            Label(connection.events.inbox.isEmpty ? L("Notifications") : L("Notifications (\(connection.events.inbox.entries.count))"),
                                  systemImage: "tray")
                        }
                        .accessibilityIdentifier("overview-inbox")
                        Button(action: toggleAOD) {
                            Label(aodOn ? L("Always On: On") : L("Always On"), systemImage: aodOn ? "moon.fill" : "moon")
                        }
                        .tint(aodOn ? .indigo : nil)
                        .accessibilityIdentifier("overview-aod")
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
            }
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
                PanelGridLayout(cols: grid.cols, rows: grid.rows, spacing: 2) {
                    ForEach(page.widgets.indices, id: \.self) { i in
                        let widget = page.widgets[i]
                        if let rect = PanelGrid.landscapePlace(widget, cols: grid.cols, rows: grid.rows) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Color(.tertiarySystemFill))
                                .overlay {
                                    Image(systemName: WidgetCatalog.type(widget.type)?.category.symbol ?? "square.dashed")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                }
                                .gridPlace(rect)
                        }
                    }
                }
                .aspectRatio(PanelGrid.phoneAspect * 6 / Double(grid.rows), contentMode: .fit)
                .padding(6)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2)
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

private struct OverviewButtons: View {
    let connection: HostConnection
    let showConnection: () -> Void
    let showComputers: () -> Void
    @State private var sending = false
    @State private var answered: Date??
    @State private var failure: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let online = connection.phase(at: context.date) == .online
            let pausedUntil = pausedUntil(now: context.date)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    if online {
                        Button {
                            toggleRules(resume: pausedUntil != nil)
                        } label: {
                            if let pausedUntil {
                                Label(L("Rules paused until \(pausedUntil.formatted(date: .omitted, time: .shortened))"),
                                      systemImage: "play.fill")
                            } else {
                                Label("Pause Rules for 1 Hour", systemImage: "pause.fill")
                            }
                        }
                        .disabled(sending)
                        .tint(pausedUntil != nil ? .orange : nil)
                        .accessibilityIdentifier("overview-rules")
                    }
                    Button(action: showConnection) {
                        Label("Connection", systemImage: "wifi")
                    }
                    .accessibilityIdentifier("overview-connection")
                    if connection.bridge.settings?.supported == true {
                        // The macOS phone bridge's card is on the connection sheet.
                        Button(action: showConnection) {
                            Label("Phone Bridge", systemImage: "doc.on.clipboard")
                        }
                        .accessibilityIdentifier("overview-bridge")
                    }
                    Button(action: showComputers) {
                        Label("Computers", systemImage: "desktopcomputer")
                    }
                    .accessibilityIdentifier("overview-computers")
                }
                .buttonStyle(.bordered)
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
