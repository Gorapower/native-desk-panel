import DeskPanelKit
import SwiftUI

/// The process list of one host (`GET /api/procs?top=200`), read every 2 s while a widget shows it.
@MainActor
@Observable
final class ProcessFeed {
    private(set) var list: ProcessList?
    private(set) var failed = false

    func load(from connection: HostConnection) async -> TimeInterval? {
        do {
            list = try await connection.read(ProcessList.self, ProcessList.path)
            failed = false
        } catch {
            failed = true
        }
        return nil
    }
}

/// Top processes (`topprocs`): the few heaviest apps, compact. A tap opens that app's instances.
struct TopProcessesWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space
    @State private var feed = ProcessFeed()
    @State private var selected: ProcessGroup?

    private var sort: ProcessList.Sort { context.options["sort"]?.stringValue == "mem" ? .mem : .cpu }

    var body: some View {
        let pc = context.session.state?.pc
        VStack(alignment: .leading, spacing: space.isCompact ? 6 : 10) {
            WidgetHeader(title: sort == .mem ? L("Top Memory") : L("Top CPU"), symbol: "list.number", tint: .pink, note: note(pc))
            if let list = feed.list, !list.groups.isEmpty {
                WidgetRows(data: list.top(20, by: sort), spacing: space.isCompact ? 4 : 6) { group in
                    Button { selected = group } label: { row(group) }.buttonStyle(.plain)
                }
            } else if feed.failed, feed.list == nil {
                WidgetMessage(text: L("The computer did not answer"), symbol: "wifi.exclamationmark")
            } else {
                WidgetMessage(text: L("Measuring…"), isLoading: true)
            }
        }
        .widgetInsets()
        .systemPolling(every: 2, id: context.key.description) { await feed.load(from: context.connection) }
        .sheet(item: $selected) { group in
            ProcessSheet(connection: context.connection, group: group,
                         canEnd: ProcessKillPolicy.allowed(in: context.session.layout))
        }
        .accessibilityIdentifier("system-topprocs")
    }

    private func row(_ group: ProcessGroup) -> some View {
        HStack(spacing: 8) {
            ProcessIcon(connection: context.connection, group: group, size: space.isCompact ? 20 : 28)
            Text(group.title).lineLimit(1)
            if group.count > 1 { Text(verbatim: "×\(group.count)").font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 4)
            Text(sort == .mem ? SystemFormat.memory(megabytes: group.memMb) : String(format: "%.1f%%", group.cpu))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .font(.footnote)
        .frame(minHeight: space.isCompact ? 22 : 38)
        .contentShape(Rectangle())
    }

    private func note(_ pc: PCSnapshot?) -> String {
        if sort == .mem {
            guard let used = pc?.ramUsedGb, let total = pc?.ramTotalGb, total > 0 else { return "" }
            return "\(Int((used / total * 100).rounded()))% · \(SystemFormat.whole(used)) / \(SystemFormat.whole(total)) GB"
        }
        return pc?.cpu.map { "\(Int($0.rounded()))%" } ?? ""
    }
}

/// Processes (`processes`): the heaviest apps with load bars; a tap opens the app's instances, where they can be ended
/// when this widget allows it.
struct ProcessesWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space
    @State private var feed = ProcessFeed()
    @State private var selected: ProcessGroup?

    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 44

    private var sortKey: String { "system.processes.sort.\(context.key.agentReference)" }
    private var sort: ProcessList.Sort { context.localStore.value(ProcessList.Sort.self, for: sortKey) ?? .cpu }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(title: L("Processes"), symbol: "list.bullet.rectangle", tint: .pink, note: summary) {
                Picker("Sort", selection: Binding(get: { sort }, set: { context.localStore.set($0, for: sortKey) })) {
                    Text("CPU").tag(ProcessList.Sort.cpu)
                    Text("RAM").tag(ProcessList.Sort.mem)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .padding(.leading, 6)
                .accessibilityIdentifier("processes-sort")
            }
            if let list = feed.list, !list.groups.isEmpty {
                GeometryReader { geo in grid(list, size: geo.size) }
            } else if feed.failed, feed.list == nil {
                WidgetMessage(text: L("The computer did not answer"), symbol: "wifi.exclamationmark")
            } else {
                WidgetMessage(text: L("Measuring…"), isLoading: true)
            }
        }
        .widgetInsets()
        .systemPolling(every: 2, id: context.key.description) { await feed.load(from: context.connection) }
        .sheet(item: $selected) { group in
            ProcessSheet(connection: context.connection, group: group, canEnd: ProcessKillPolicy.allowed(by: context.options))
        }
        .accessibilityIdentifier("system-processes")
    }

    private var summary: String {
        guard let list = feed.list else { return "" }
        let pc = context.session.state?.pc
        var load = ""
        if sort == .cpu, let cpu = pc?.cpu { load = "CPU \(Int(cpu.rounded()))% · " }
        if sort == .mem, let used = pc?.ramUsedGb, let total = pc?.ramTotalGb, total > 0 {
            load = "RAM \(Int((used / total * 100).rounded()))% · "
        }
        return space.size.width > 420 ? load + L("\(list.total) processes, \(list.groupCount ?? list.groups.count) apps") : load + "\(list.total)"
    }

    private func grid(_ list: ProcessList, size: CGSize) -> some View {
        let cols = size.width > 560 ? 2 : 1
        let rows = max(1, Int((size.height + 4) / (rowHeight + 4)))
        let shown = list.top(cols * rows, by: sort)
        let top = max(0.1, shown.map { sort == .cpu ? $0.cpu : $0.memMb }.max() ?? 0.1)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24), count: cols), spacing: 4) {
            ForEach(shown) { group in
                Button { selected = group } label: { row(group, top: top) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("process-\(group.name)")
            }
        }
    }

    private func row(_ g: ProcessGroup, top: Double) -> some View {
        HStack(spacing: 10) {
            ProcessIcon(connection: context.connection, group: g, size: 28)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(g.title).font(.subheadline).lineLimit(1)
                    if g.count > 1 { Text(verbatim: "×\(g.count)").font(.caption).foregroundStyle(.secondary) }
                    if g.locked { Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary) }
                }
                MeterBar(fraction: (sort == .cpu ? g.cpu : g.memMb) / top, tint: .pink)
            }
            VStack(alignment: .trailing, spacing: 1) {
                Text(sort == .cpu ? String(format: "%.1f%%", g.cpu) : SystemFormat.memory(megabytes: g.memMb))
                    .font(.subheadline.weight(.medium))
                Text(sort == .cpu ? SystemFormat.memory(megabytes: g.memMb) : String(format: "%.1f%%", g.cpu))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .frame(minWidth: 60, alignment: .trailing)
        }
        .frame(height: rowHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The app's icon from the computer, or its initial.
struct ProcessIcon: View {
    let connection: HostConnection
    let group: ProcessGroup
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Text(String(group.title.prefix(1)).uppercased())
                    .font(.system(size: size * 0.55, weight: .semibold))
                    .frame(width: size, height: size)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
            }
        }
        .frame(width: size, height: size)
        .task(id: group.name) {
            guard group.hasIcon, image == nil else { return }
            if let data = try? await connection.read(ProcessGroup.iconPath(group.name)) { image = UIImage(data: data) }
        }
        .accessibilityHidden(true)
    }
}

/// One app's instances on the host whose widget opened it, with End buttons when ending is allowed. Every end is one
/// POST, sent after a confirmation and never repeated.
struct ProcessSheet: View {
    let connection: HostConnection
    let group: ProcessGroup
    let canEnd: Bool
    @State private var detail: ProcessDetail?
    @State private var confirmPID: ProcessInstance?
    @State private var confirmAll = false
    @State private var sending = false
    @State private var banner = SystemBannerState()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let detail {
                        if detail.instances.isEmpty {
                            Text("No instances are running.").foregroundStyle(.secondary)
                        }
                        ForEach(detail.instances) { instance in instanceRow(instance, detail: detail) }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                } header: {
                    Text(subtitle)
                } footer: {
                    if detail?.locked == true {
                        Text("The computer does not let this app be ended from a phone.")
                    } else if !canEnd {
                        Text("Ending processes is off: turn on \u{201C}Allow ending processes\u{201D} in a Processes widget on the computer.")
                    }
                }
            }
            .navigationTitle(group.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .destructiveAction) {
                    Button(role: .destructive) { confirmAll = true } label: {
                        Text((detail?.instances.count ?? 0) > 1 ? L("End All") : L("End"))
                    }
                    .disabled(!canEnd || sending || detail?.locked != false || detail?.instances.isEmpty != false)
                    .accessibilityIdentifier("process-end-all")
                }
            }
            .overlay(alignment: .bottom) {
                if let message = banner.message {
                    SystemActionBanner(text: message.text, isError: message.isError).padding()
                }
            }
            .confirmationDialog(L("End \(group.title)?"), isPresented: $confirmAll, titleVisibility: .visible) {
                Button(L("End \(detail?.instances.count ?? 0) on \(connection.credentials.name)"), role: .destructive) {
                    Task { await endAll() }
                }
            } message: {
                Text("Unsaved work in it is lost.")
            }
            .confirmationDialog(L("End PID \(confirmPID?.pid ?? 0)?"), isPresented: Binding(
                get: { confirmPID != nil }, set: { if !$0 { confirmPID = nil } }), titleVisibility: .visible) {
                Button(L("End on \(connection.credentials.name)"), role: .destructive) {
                    if let instance = confirmPID { Task { await end(instance) } }
                }
            }
        }
        .systemPolling(every: 2, id: "detail-\(group.name)") {
            if let d = try? await connection.read(ProcessDetail.self, ProcessGroup.detailPath(group.name)), d.name == group.name {
                detail = d
            }
            return nil
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("process-sheet")
    }

    private var subtitle: String {
        guard let detail else { return connection.credentials.name }
        let n = detail.instances.count
        return (n == 1 ? L("1 instance") : L("\(n) instances")) + " · CPU \(String(format: "%.1f", detail.totalCPU))% · \(SystemFormat.memory(megabytes: detail.totalMemMb))"
    }

    private func instanceRow(_ i: ProcessInstance, detail: ProcessDetail) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(i.label(appTitle: detail.title)).font(.subheadline).lineLimit(1)
                Text(secondary(i)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(String(format: "%.1f%%", i.cpu)).font(.caption.monospacedDigit())
                Text(SystemFormat.memory(megabytes: i.memMb)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Button("End", role: .destructive) { confirmPID = i }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!canEnd || i.locked || sending)
                .accessibilityIdentifier("process-end-\(i.pid)")
        }
    }

    private func secondary(_ i: ProcessInstance) -> String {
        var parts = ["PID \(i.pid)"]
        if i.session != nil || i.window != nil, let args = i.args, !args.isEmpty { parts.append(args) }
        if let started = i.startedAt {
            let age = Date().timeIntervalSince1970 - Double(started) / 1000
            parts.append(age < 60 ? L("just started") : L("started \(Self.duration(age)) ago"))
        }
        return parts.joined(separator: " · ")
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let m = Int(seconds / 60)
        if m < 60 { return L("\(m) min") }
        if m < 1440 { return L("\(m / 60) h \(m % 60) min") }
        return L("\(m / 1440) d")
    }

    private func end(_ instance: ProcessInstance) async {
        sending = true
        defer { sending = false }
        do {
            _ = try await connection.endProcess(pid: instance.pid)
            banner.show(L("Ended PID \(instance.pid)"))
        } catch {
            banner.show((error as? SystemActionError)?.message ?? L("The computer did not end it"), isError: true)
        }
    }

    private func endAll() async {
        sending = true
        defer { sending = false }
        do {
            let result = try await connection.endProcesses(named: group.name)
            banner.show(L("Ended \(result.killed) of \(group.title)") + (result.failed > 0 ? L(", \(result.failed) could not be ended") : ""))
        } catch {
            banner.show((error as? SystemActionError)?.message ?? L("The computer did not end them"), isError: true)
        }
    }
}
