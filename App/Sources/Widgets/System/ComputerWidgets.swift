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
    @State private var armed: String?
    @State private var armGeneration = 0
    @State private var busy: String?
    @State private var banner = SystemBannerState()

    var body: some View {
        let options = AppsOptions(context.options)
        VStack(alignment: .leading, spacing: 6) {
            SystemWidgetHeader(title: options.title.uppercased(with: Localization.locale), trailing: count(options), tint: .indigo)
            if options.search, list?.supported == true {
                TextField("Search apps", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .font(.footnote)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("apps-search")
            }
            content(options)
        }
        .padding(10)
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

    private func count(_ options: AppsOptions) -> String {
        guard let all = list?.apps, !all.isEmpty else { return "" }
        let shown = list?.filtered(query: query, pinned: options.pinned).count ?? 0
        return query.isEmpty ? "\(all.count)" : "\(shown)/\(all.count)"
    }

    @ViewBuilder
    private func content(_ options: AppsOptions) -> some View {
        if let list {
            if !list.supported {
                SystemWidgetNote(text: L("The apps list is available on macOS and Linux computers"), symbol: "square.grid.3x3")
            } else {
                let items = list.filtered(query: query, pinned: options.pinned)
                if items.isEmpty {
                    SystemWidgetNote(text: query.isEmpty ? L("No apps found") : L("No apps match \u{201C}\(query)\u{201D}"))
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 6)], spacing: 8) {
                            ForEach(items) { app in tile(app, options: options, canOpen: list.canOpen) }
                        }
                    }
                }
            }
        } else {
            SystemWidgetNote(text: failed ? L("The computer did not answer") : L("Loading…"))
        }
    }

    private func tile(_ app: CatalogApp, options: AppsOptions, canOpen: Bool) -> some View {
        let isArmed = armed == app.id
        return Button {
            tap(app, options: options, canOpen: canOpen)
        } label: {
            VStack(spacing: 3) {
                AppIcon(connection: context.connection, app: app)
                Text(isArmed ? L("Tap again to open") : app.name)
                    .font(.caption2)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(isArmed ? Color.accentColor : .primary)
            }
            .padding(4)
            .frame(maxWidth: .infinity)
            .background(isArmed ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10))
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

struct AppIcon: View {
    let connection: HostConnection
    let app: CatalogApp
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Text(String(app.name.prefix(1)).uppercased())
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9))
            }
        }
        .frame(width: 38, height: 38)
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
            SystemWidgetHeader(title: context.text("title", L("Command")).uppercased(with: Localization.locale), tint: .gray)
            Group {
                if let output {
                    Text(output.displayText)
                        .font(output.isShort ? .system(size: 28, weight: .semibold, design: .monospaced) : .system(.caption, design: .monospaced))
                        .foregroundStyle(output.ok ? Color.primary : Color.red)
                        .lineLimit(output.isShort ? 1 : nil)
                        .minimumScaleFactor(output.isShort ? 0.3 : 0.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: output.isShort ? .center : .topLeading)
                } else {
                    SystemWidgetNote(text: failed ? L("Unavailable") : "…")
                }
            }
            if let output, output.hasRun {
                TimelineView(.periodic(from: .now, by: 5)) { timeline in
                    Text(footer(output, now: timeline.date))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(10)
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
    @State private var list: BatteryList?
    @State private var failed = false

    var body: some View {
        let options = BatteriesOptions(context.options)
        let devices = (list?.devices ?? []) + (options.phone ? thisDevice() : [])
        VStack(alignment: .leading, spacing: 6) {
            SystemWidgetHeader(title: options.title.uppercased(with: Localization.locale), tint: .green)
            if list == nil && devices.isEmpty {
                SystemWidgetNote(text: failed ? L("The computer did not answer") : L("Loading…"))
            } else if devices.isEmpty {
                SystemWidgetNote(text: L("No wireless devices report a battery level"), symbol: "battery.0percent")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(devices) { device in row(device, low: options.low) }
                    }
                }
            }
        }
        .padding(10)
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
        return HStack(spacing: 8) {
            Image(systemName: Self.symbol(d.kind)).frame(width: 20).foregroundStyle(.secondary)
            Text(d.name).font(.caption).lineLimit(1)
            SystemBar(fraction: Double(d.level) / 100, tint: color, height: 5).frame(maxWidth: 80)
            HStack(spacing: 1) {
                if d.charging == true { Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(.yellow) }
                Text(verbatim: "\(d.level)%").font(.caption.monospacedDigit().weight(.semibold))
            }
            .frame(minWidth: 42, alignment: .trailing)
        }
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
    var defaultText: LocalizedText = LT("ON AIR")

    var body: some View {
        let model = OnAirModel(state: context.session.state, push: context.session.push, options: context.options,
                               defaultText: L(defaultText))
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(model.isOn ? Color.white : Color.secondary.opacity(0.4)).frame(width: 9, height: 9)
                Text(model.text)
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
            }
            HStack(spacing: 6) {
                if model.mic { Image(systemName: "mic.fill") }
                if model.camera { Image(systemName: "video.fill") }
                Text(model.caption).lineLimit(2).multilineTextAlignment(.center)
            }
            .font(.caption)
            .minimumScaleFactor(0.7)
        }
        .foregroundStyle(model.isOn ? Color.white : Color.secondary)
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(model.isOn ? Color.red.gradient : Color(.secondarySystemGroupedBackground).gradient,
                    in: RoundedRectangle(cornerRadius: WidgetMetrics.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: WidgetMetrics.cornerRadius, style: .continuous)
                .strokeBorder(model.isOn ? Color.red.opacity(0.6) : Color(.separator), lineWidth: model.isOn ? 2 : 0.5)
        }
        .animation(.easeInOut(duration: 0.3), value: model.isOn)
        .accessibilityElement(children: .combine)
        .accessibilityValue(model.isOn ? L("On") : L("Off"))
        .accessibilityIdentifier("system-onair")
    }
}
