import DeskPanelKit
import SwiftUI
import UIKit

/// All apps (`apps`): the computer's installed applications (macOS and Linux agents), with search. A tap opens one
/// on the computer (with "Ask before opening", the first tap selects and a second within 4 s opens).
struct AppsWidget: View {
    let context: WidgetContext
    @State private var list: AppCatalogList?
    @State private var failed = false
    @State private var query = ""
    @FocusState private var searching: Bool
    @State private var armed: String?
    @State private var armGeneration = 0
    @State private var busy: String?
    @State private var banner = SystemBannerState()
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let options = AppsOptions(context.options)
        let searches = options.search && list?.supported == true
        // A short card keeps its height for the apps: the search field takes the place of the count.
        let inline = searches && space.size.height < 150 && space.size.width >= 220
        VStack(alignment: .leading, spacing: space.isCompact ? 4 : 10) {
            WidgetHeader(title: options.title, symbol: "square.grid.3x3.fill", tint: .indigo, note: inline ? "" : count(options)) {
                if inline { search.frame(maxWidth: space.size.width / 2) }
            }
            if searches, !inline { search }
            content(options)
        }
        .widgetInsets()
        .overlay(alignment: .bottom) {
            if let message = banner.message { SystemActionBanner(text: message.text, isError: message.isError).padding(6) }
        }
        .systemPolling(every: AppCatalogList.refreshInterval, id: context.key.description) {
            do {
                list = try await context.connection.read(AppCatalogList.self, AppCatalogList.path)
                failed = false
                return nil
            } catch {
                failed = true
                return 5 // the stock panel tries again after 5 s
            }
        }
        .accessibilityIdentifier("system-apps")
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search apps", text: $query)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($searching)
                .accessibilityIdentifier("apps-search")
        }
        .font(space.isCompact ? .footnote : .subheadline)
        .padding(.horizontal, 10)
        .frame(minHeight: space.isCompact ? 24 : 36)
        .background(Color(.tertiarySystemFill), in: Capsule())
        // A tap anywhere on the field, or just above or below the short one, starts typing.
        .contentShape(Rectangle().inset(by: space.isCompact ? -10 : -4))
        .onTapGesture { searching = true }
    }

    private func count(_ options: AppsOptions) -> String {
        guard let all = list?.apps, !all.isEmpty else { return "" }
        let shown = list?.filtered(query: query, pinned: options.pinned).count ?? 0
        return query.isEmpty ? "\(all.count)" : "\(shown)/\(all.count)"
    }

    @ViewBuilder
    private func content(_ options: AppsOptions) -> some View {
        if let list {
            if !list.supported {
                WidgetMessage(text: L("The apps list is available on macOS and Linux computers"), symbol: "square.grid.3x3")
            } else {
                let items = list.filtered(query: query, pinned: options.pinned)
                if items.isEmpty {
                    WidgetMessage(text: query.isEmpty ? L("No apps found") : L("No apps match \u{201C}\(query)\u{201D}"), symbol: "magnifyingglass")
                } else {
                    let columns = max(1, Int((space.size.width - space.insets.leading - space.insets.trailing + 8) / 80))
                    WidgetRows(data: AppRow.rows(items, columns: columns), scrolls: true) { row in
                        HStack(alignment: .top, spacing: 8) {
                            ForEach(row.apps) { app in tile(app, options: options, canOpen: list.canOpen) }
                            // The last row keeps the columns of the others.
                            ForEach(row.apps.count..<columns, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                        }
                    }
                }
            }
        } else {
            WidgetMessage(text: failed ? L("The computer did not answer") : L("Loading…"), symbol: "wifi.exclamationmark",
                          isLoading: !failed)
        }
    }

    private func tile(_ app: CatalogApp, options: AppsOptions, canOpen: Bool) -> some View {
        let isArmed = armed == app.id
        return Button {
            tap(app, options: options, canOpen: canOpen)
        } label: {
            VStack(spacing: space.isCompact ? 2 : 5) {
                AppIcon(connection: context.connection, app: app, size: space.isCompact ? 32 : 44)
                Text(isArmed ? L("Tap again to open") : app.name)
                    .font(.caption)
                    .lineLimit(space.isCompact ? 1 : 2, reservesSpace: true)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(isArmed ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            }
            .padding(space.isCompact ? 0 : 4)
            .frame(maxWidth: .infinity)
            .background(isArmed ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(busy == app.id ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("app-\(app.name)")
    }

    private func tap(_ app: CatalogApp, options: AppsOptions, canOpen: Bool) {
        guard canOpen else {
            banner.show(L("Opening apps needs an All apps widget saved on a page"), isError: true)
            return
        }
        if options.confirm, armed != app.id {
            armed = app.id
            armGeneration += 1
            let mine = armGeneration
            Task {
                try? await Task.sleep(nanoseconds: UInt64(AppsOptions.confirmWindow * 1_000_000_000))
                if armGeneration == mine { armed = nil }
            }
            return
        }
        armed = nil
        busy = app.id
        Task {
            defer { busy = nil }
            do {
                try await context.connection.openApp(id: app.id)
                banner.show(L("Opening \(app.name)"))
            } catch {
                banner.show((error as? SystemActionError)?.message ?? L("Could not open \(app.name)"), isError: true)
            }
        }
    }
}

/// One line of the apps grid.
private struct AppRow: Identifiable {
    let apps: [CatalogApp]
    var id: String { apps[0].id }

    static func rows(_ apps: [CatalogApp], columns: Int) -> [AppRow] {
        stride(from: 0, to: apps.count, by: columns).map { AppRow(apps: Array(apps[$0..<min($0 + columns, apps.count)])) }
    }
}

struct AppIcon: View {
    let connection: HostConnection
    let app: CatalogApp
    var size: CGFloat = 44
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Text(String(app.name.prefix(1)).uppercased())
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .frame(width: size, height: size)
        .task(id: app.id) {
            // The first conversion of an icon can outlast the request on a busy computer: try once more later.
            for attempt in 0..<2 where image == nil {
                if attempt > 0 { try? await Task.sleep(nanoseconds: 15_000_000_000) }
                if let data = try? await connection.read(CatalogApp.iconPath(app.id)) { image = UIImage(data: data) }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Command (`command`): the output of a command the computer runs on its own schedule. A tap asks for a run now.
struct CommandWidget: View {
    let context: WidgetContext
    @State private var output: CommandOutput?
    @State private var failed = false
    @State private var forcing = false
    /// Bumped by each forced run's answer: a poll that started before it carries an older output and is dropped.
    @State private var answers = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(title: context.text("title", L("Command")), symbol: "apple.terminal", tint: .secondary)
            Group {
                if let output {
                    if output.isShort {
                        WidgetValue(value: output.displayText)
                            .foregroundStyle(output.ok ? AnyShapeStyle(.primary) : AnyShapeStyle(.red))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    } else {
                        Text(output.displayText)
                            .font(.caption)
                            .fontDesign(.monospaced)
                            .foregroundStyle(output.ok ? AnyShapeStyle(.primary) : AnyShapeStyle(.red))
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                } else {
                    WidgetMessage(text: failed ? L("Unavailable") : L("Loading…"), symbol: "exclamationmark.triangle", isLoading: !failed)
                }
            }
            if let output, output.hasRun {
                TimelineView(.periodic(from: .now, by: 5)) { timeline in
                    Text(footer(output, now: timeline.date))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .widgetInsets()
        .contentShape(Rectangle())
        .onTapGesture { runNow() }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Runs the command again on the computer")
        .systemPolling(every: 5, id: context.key.description) {
            let started = answers
            do {
                let answer = try await context.connection.read(
                    CommandOutput.self, CommandOutput.path(page: context.page.id, widget: context.widget.id))
                if started == answers { output = answer }
                failed = false
            } catch {
                failed = true
            }
            return CommandOutput.pollInterval(after: output)
        }
        .accessibilityIdentifier("system-command")
    }

    /// `?force=true` makes the computer run the command: sent once, one route, never repeated.
    private func runNow() {
        guard !forcing else { return }
        forcing = true
        Task {
            defer { forcing = false }
            if let answer = try? await context.connection.readOnce(
                CommandOutput.self, CommandOutput.path(page: context.page.id, widget: context.widget.id, force: true)) {
                answers += 1
                output = answer
                failed = false
            }
        }
    }

    private func footer(_ output: CommandOutput, now: Date) -> String {
        let age = max(0, now.timeIntervalSince1970 - Double(output.at) / 1000)
        let ago = age < 60 ? L("\(Int(age)) s ago") : age < 3600 ? L("\(Int(age / 60)) min ago") : L("\(Int(age / 3600)) h ago")
        return (output.running ? L("refreshing") + " · " : "") + ago + (output.durationMs > 0 ? " · \(Int(output.durationMs.rounded())) ms" : "")
    }
}

/// Device batteries (`batteries`): wireless devices on the computer that report a level, and this device.
struct BatteriesWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space
    @State private var list: BatteryList?
    @State private var failed = false

    var body: some View {
        let options = BatteriesOptions(context.options)
        let devices = (list?.devices ?? []) + (options.phone ? thisDevice() : [])
        VStack(alignment: .leading, spacing: space.isCompact ? 6 : 12) {
            WidgetHeader(title: options.title, symbol: "battery.100percent", tint: .green)
            if list == nil && devices.isEmpty {
                WidgetMessage(text: failed ? L("The computer did not answer") : L("Loading…"), symbol: "wifi.exclamationmark",
                              isLoading: !failed)
            } else if devices.isEmpty {
                WidgetMessage(text: L("No wireless devices report a battery level"), symbol: "battery.0percent")
            } else {
                WidgetRows(data: devices, spacing: space.isCompact ? 5 : 12, scrolls: true) { row($0, low: options.low) }
            }
        }
        .widgetInsets()
        .systemPolling(every: BatteryList.refreshInterval, id: context.key.description) {
            do {
                list = try await context.connection.read(BatteryList.self, BatteryList.path)
                failed = false
            } catch {
                failed = true
            }
            return nil
        }
        .accessibilityIdentifier("system-batteries")
    }

    private func row(_ d: DeviceBattery, low: Int) -> some View {
        let color: Color = switch d.level(low: low) {
        case .low: .red
        case .middle: .orange
        case .good: .green
        }
        return MeterRow(title: d.name, value: "\(d.level)%", fraction: Double(d.level) / 100, tint: color,
                        symbol: d.charging == true ? "bolt.fill" : Self.symbol(d.kind))
            .accessibilityElement(children: .combine)
    }

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "headphones": return "headphones"
        case "mouse": return "computermouse"
        case "keyboard": return "keyboard"
        case "controller": return "gamecontroller"
        case "laptop": return "laptopcomputer"
        case "pen": return "applepencil"
        case "phone": return "iphone"
        default: return "battery.75percent"
        }
    }

    /// This iPhone or iPad, when iOS reports its level (not in the Simulator).
    private func thisDevice() -> [DeviceBattery] {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        guard device.batteryLevel >= 0 else { return [] }
        let charging = device.batteryState == .charging || device.batteryState == .full
        return [DeviceBattery(name: device.userInterfaceIdiom == .pad ? L("This iPad") : L("This iPhone"),
                              level: Int((device.batteryLevel * 100).rounded()), kind: "phone", charging: charging)]
    }
}

/// On air (`onair`) and Meeting status (`meeting-status`): lit while the computer's microphone or camera is in use,
/// OBS streams or records, or a pushed value is on.
struct OnAirWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let model = OnAirModel(state: context.session.state, push: context.session.push, options: context.options,
                               defaultText: L("On Air"))
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if !model.isOn {
                    Image(systemName: "dot.radiowaves.left.and.right")
                } else {
                    if model.mic { Image(systemName: "mic.fill") }
                    if model.camera { Image(systemName: "video.fill") }
                    if !model.mic, !model.camera { Image(systemName: "dot.radiowaves.left.and.right") }
                }
            }
            .font(space.isCompact ? .title3 : .largeTitle)
            .accessibilityHidden(true)
            Spacer(minLength: 0)
            Text(model.text)
                .font(space.isCompact ? .headline : .title.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text(model.caption)
                .font(.caption)
                .opacity(model.isOn ? 0.9 : 1)
                .lineLimit(space.isCompact ? 1 : 2)
        }
        .foregroundStyle(model.isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
        .widgetInsets()
        .widgetCard(signal: model.isOn ? .red : nil)
        .animation(.easeInOut(duration: 0.3), value: model.isOn)
        .accessibilityElement(children: .combine)
        .accessibilityValue(model.isOn ? L("On") : L("Off"))
        .accessibilityIdentifier("system-onair")
    }
}
