import DeskPanelKit
import SwiftUI

/// Live status and metrics of one paired computer. Everything here reads and controls the `connection` it was
/// given, never a shared "current host".
struct HostDetailView: View {
    let connection: HostConnection
    /// The panel's display behavior, when this screen was opened from the panel.
    var display: PanelDisplayController? = nil
    let forget: () -> Void
    @State private var confirmForget = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let phase = connection.phase(at: context.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HostHeader(connection: connection, phase: phase, now: context.date)
                    StatusBanner(connection: connection, phase: phase, now: context.date)
                    AgentUpdateNoticeView(notice: connection.state?.readings.update)
                    BridgeCard(connection: connection)
                    if let display { DisplayStatusCard(display: display) }
                    if let pc = connection.state?.pc {
                        MetricsGrid(pc: pc, history: connection.history)
                            .opacity(phase == .online ? 1 : 0.55)
                            .saturation(phase == .online ? 1 : 0.2)
                            .animation(.easeInOut(duration: 0.3), value: phase)
                    } else if phase == .connecting || phase == .online || phase == .stale {
                        ProgressView(phase == .connecting ? L("Connecting…") : L("Waiting for the first sample…"))
                            .frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
        }
        .navigationTitle(connection.credentials.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { connection.refreshNow() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        connection.refreshNow()
                    } label: {
                        Label("Refresh Now", systemImage: "arrow.clockwise")
                    }
                    Button(role: .destructive) {
                        confirmForget = true
                    } label: {
                        Label("Forget This Computer", systemImage: "trash")
                    }
                } label: {
                    Label("Options", systemImage: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog(L("Forget \(connection.credentials.name)?"), isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Forget", role: .destructive, action: forget)
        } message: {
            Text("Its key is deleted from this device. You can pair it again from the computer's settings.")
        }
    }
}

struct HostHeader: View {
    let connection: HostConnection
    let phase: HostPhase
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(connection.credentials.name)
                    .font(.largeTitle.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer()
                PhaseBadge(phase: phase)
            }
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            TransportStatus(connection: connection, phase: phase)
            LinkStatus(connection: connection, phase: phase, now: now)
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let os = Format.osName(connection.state?.os) { parts.append(os) }
        if let cpu = connection.state?.pc?.cpuName, !cpu.isEmpty { parts.append(cpu) }
        if let uptime = connection.state?.pc?.uptimeSec { parts.append(L("up \(Format.uptime(uptime))")) }
        if connection.activeRoute == .cable {
            parts.append(L("USB cable"))
        } else if let address = connection.activeAddress ?? connection.credentials.hosts.first {
            parts.append("\(address):\(connection.credentials.port)")
        }
        return parts.joined(separator: " · ")
    }
}

/// Which way this computer is reached: the USB cable, Wi-Fi (or Tailscale), or not at all.
struct TransportStatus: View {
    let connection: HostConnection
    let phase: HostPhase

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(text)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("transport-status")
    }

    private var reachable: Bool { phase == .online || phase == .stale }

    private var icon: String {
        if !reachable { return "bolt.horizontal.circle" }
        return connection.activeRoute == .cable ? "cable.connector" : "wifi"
    }

    private var tint: Color {
        guard reachable else { return .secondary }
        return connection.activeRoute == .cable ? .accentColor : .green
    }

    private var text: String {
        let cable = connection.isCableConnected ? L("USB cable: Connected") : L("USB cable: Not connected")
        switch phase {
        case .connecting:
            return connection.isCableConnected ? L("Connecting over the USB cable…") : L("Connecting…")
        case .unauthorized:
            return L("The computer refused this device's key · \(cable)")
        case .offline:
            return connection.isCableConnected ? L("\(cable) · no answer from the computer") : L("No answer over Wi-Fi · \(cable)")
        case .online, .stale:
            switch connection.activeRoute {
            case .cable: return cable
            case let .network(address): return L("Wi-Fi: \(address) · \(cable)")
            case nil: return cable
            }
        }
    }
}

/// How the data arrives: the live event stream, or the once-a-second poll that stands in while the stream is down.
struct LinkStatus: View {
    let connection: HostConnection
    let phase: HostPhase
    let now: Date

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(text)
            if let event = connection.session.recentEvents.last {
                Text(L("· Last event: \(EventSummary.text(event))"))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("link-status")
    }

    private var streaming: Bool { connection.isStreaming(at: now) }

    private var icon: String {
        if streaming { return "dot.radiowaves.left.and.right" }
        return phase == .offline || phase == .unauthorized ? "pause.circle" : "arrow.triangle.2.circlepath"
    }

    private var text: String {
        if streaming { return L("Live stream") }
        switch phase {
        case .offline, .unauthorized: return L("Not connected")
        default:
            return connection.streamStatus == .connecting ? L("Polling every second, stream reconnecting") : L("Polling every second")
        }
    }
}

enum EventSummary {
    static func text(_ event: PanelEvent) -> String {
        let title = event.data?["title"]?.stringValue ?? event.data?["text"]?.stringValue
        switch event.kind {
        case "notify": return title.map { "“\($0)”" } ?? L("notification")
        case "goto": return event.data?["page"]?.stringValue.map { L("go to page \($0)") } ?? L("page switch")
        default: return event.kind
        }
    }
}

struct PhaseBadge: View {
    let phase: HostPhase

    var body: some View {
        HStack(spacing: 6) {
            StatusDot(phase: phase)
            Text(phase.title)
                .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(phase.color.opacity(0.15), in: Capsule())
        .accessibilityIdentifier("phase-badge")
    }
}

/// Explains stale and offline data and when the next attempt happens.
struct StatusBanner: View {
    let connection: HostConnection
    let phase: HostPhase
    let now: Date

    var body: some View {
        if let content {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: content.icon)
                    .font(.title3)
                    .foregroundStyle(phase.color)
                VStack(alignment: .leading, spacing: 4) {
                    Text(content.title).font(.headline)
                    Text(content.message).font(.subheadline).foregroundStyle(.secondary)
                    if phase != .unauthorized {
                        Button("Retry Now") { connection.refreshNow() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .padding(.top, 4)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding()
            .background(phase.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityIdentifier("status-banner")
        }
    }

    /// Also what the panel shows while its pages wait for the computer.
    var content: (icon: String, title: String, message: String)? {
        let lastSeen = connection.health.lastSuccessAt.map { L("Last update \(Format.age(now.timeIntervalSince($0))) ago.") } ?? L("No answer yet.")
        switch phase {
        case .online, .connecting:
            return nil
        case .stale:
            let age = connection.health.lastFreshSampleAt.map { Format.age(now.timeIntervalSince($0)) } ?? "–"
            return ("clock.badge.exclamationmark", L("Data is \(age) old"),
                    [connection.lastError, L("Showing the last sample while waiting for a new one.")].compactMap { $0 }.joined(separator: " "))
        case .offline:
            var message = [connection.lastError, lastSeen].compactMap { $0 }.joined(separator: " ")
            if let next = connection.nextAttemptAt, next > now {
                message += " " + L("Retrying in \(Format.age(next.timeIntervalSince(now))).")
            }
            return ("wifi.exclamationmark", L("\(connection.credentials.name) is offline"), message)
        case .unauthorized:
            return ("lock.slash", L("Not authorized"), connection.lastError ?? L("The computer refused this device's key."))
        }
    }
}
