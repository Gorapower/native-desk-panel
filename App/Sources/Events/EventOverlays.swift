import DeskPanelKit
import SwiftUI

/// The panel's event overlays for one host: the page-switch countdown card or waiting chip, the notification toast,
/// and the page pause badge. Drawn above the pages by `HostPanelView`.
struct EventOverlays: View {
    let controller: PanelEventsController
    /// Nil while the host's pages load.
    let layout: PanelLayout?

    var body: some View {
        ZStack {
            VStack(spacing: 8) {
                if let toast = controller.toast {
                    NotificationToast(notification: toast.notification) { controller.dismissToast() }
                        .id(toast.id)
                        .floatingTransition(from: .top)
                }
                if controller.isPagePaused {
                    PagePauseBadge { controller.togglePagePause() }
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
                switch controller.notice {
                case let .countdown(request, until, total, more)?:
                    SwitchCountdownCard(request: request, target: label(request), until: until, total: total, more: more,
                                        stay: { controller.stay(request) }, go: { controller.go(request) })
                        .floatingTransition(from: .bottom)
                case let .waiting(request, reason, more)?:
                    SwitchWaitingChip(request: request, target: label(request), reason: reason, more: more,
                                      dismiss: { controller.stay(request) }, go: { controller.go(request) })
                        .transition(.opacity)
                case nil:
                    EmptyView()
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .frame(maxWidth: 560)
            if let feedback = controller.pauseFeedback {
                Image(systemName: feedback.paused ? "pause.fill" : "play.fill")
                    .font(.largeTitle.weight(.semibold))
                    .frame(width: 96, height: 96)
                    .floatingSurface(in: Circle())
                    .id(feedback.id)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: controller.toast?.id)
        .animation(.easeInOut(duration: 0.25), value: controller.notice)
        .animation(.easeInOut(duration: 0.2), value: controller.isPagePaused)
        .animation(.easeInOut(duration: 0.2), value: controller.pauseFeedback)
    }

    /// The page a request goes to, with its icon.
    private func label(_ request: PageSwitcher.Request) -> String {
        guard let layout, !layout.pages.isEmpty else { return request.pageID }
        let id = request.kind == .home ? layout.pages[layout.homeIndex].id : request.pageID
        guard let page = layout.pages.first(where: { $0.id == id }) else { return id }
        return [page.icon, page.title].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

extension PageSwitcher.Request {
    /// The request's own name, or what kind of switch it is.
    var title: String {
        if let name { return name }
        switch kind {
        case .home: return L("Nobody around")
        case .back: return L("Done")
        case .goto: return L("Page switch")
        }
    }
}

/// "Switching to AI in 3…" with Stay and Go now.
private struct SwitchCountdownCard: View {
    let request: PageSwitcher.Request
    let target: String
    let until: Date
    let total: Double
    let more: Int
    let stay: () -> Void
    let go: () -> Void
    @Environment(\.panelLook) private var look

    private var line: String { request.kind == .goto || request.kind == .home ? L("Switching to \(target)") : L("Back to \(target)") }

    private var detail: String? {
        if !request.detail.isEmpty, request.detail != "test" { return request.detail }
        return more > 0 ? L("\(more) more waiting") : nil
    }

    private func summary(left: TimeInterval) -> some View {
        HStack(spacing: 14) {
            Gauge(value: total > 0 ? min(left / total, 1) : 0) { EmptyView() } currentValueLabel: {
                Text(verbatim: "\(max(1, Int(left.rounded(.up))))").font(.headline.monospacedDigit())
            }
            .gaugeStyle(RingGaugeStyle(tint: look.accentColor, animates: false))
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(request.title).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                Text(line).font(.headline).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button("Stay", action: stay)
                .neutralButton()
                .accessibilityIdentifier("switch-stay")
            Button("Go Now", action: go)
                .prominentButton()
                .accessibilityIdentifier("switch-go")
        }
        .buttonBorderShape(.capsule)
        .fixedSize()
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1)) { context in
            let left = max(0, until.timeIntervalSince(context.date))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    summary(left: left)
                    Spacer(minLength: 8)
                    buttons
                }
                VStack(alignment: .leading, spacing: 10) {
                    summary(left: left)
                    HStack {
                        Spacer()
                        buttons
                    }
                }
            }
            .padding(16)
            .floatingSurface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("switch-countdown")
    }
}

/// A request that has to wait: what it is, why, Go and dismiss.
private struct SwitchWaitingChip: View {
    let request: PageSwitcher.Request
    let target: String
    let reason: PageSwitcher.WaitReason
    let more: Int
    let dismiss: () -> Void
    let go: () -> Void

    private var why: String {
        switch reason {
        case .prompt: return L("after the permission prompt")
        case .paused: return L("page paused")
        case .busy: return L("waits until you are done")
        case let .dwell(seconds): return L("in \(seconds) s")
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.right.square").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(request.title) → \(target)" + (more > 0 ? " +\(more)" : "")).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(why).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Go", action: go)
                .accessibilityIdentifier("switch-chip-go")
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .accessibilityLabel("Dismiss")
            .accessibilityIdentifier("switch-chip-dismiss")
        }
        .neutralButton()
        .buttonBorderShape(.capsule)
        .padding(.vertical, 8)
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .floatingSurface()
        .frame(maxWidth: 460)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("switch-waiting")
    }
}

/// A notification from the computer: level, title and text. A tap dismisses it.
struct NotificationToast: View {
    let notification: PanelNotification
    let dismiss: () -> Void

    var body: some View {
        Button(action: dismiss) {
            FloatingBanner(symbol: notification.level.symbol, tint: notification.level.color,
                           title: notification.title, message: notification.text)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("notify-toast")
    }
}

/// While automatic switching is paused on this page; a tap resumes it.
private struct PagePauseBadge: View {
    let resume: () -> Void

    var body: some View {
        Button(action: resume) {
            Label("Page held", systemImage: "pause.circle.fill")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .floatingSurface(interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Resumes automatic page switching")
        .accessibilityIdentifier("page-pause-badge")
    }
}

extension PanelNotification.Level {
    var symbol: String {
        switch self {
        case .info: return "info.circle.fill"
        case .ok: return "checkmark.circle.fill"
        case .warn: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    var color: Color {
        switch self {
        case .info: return .blue
        case .ok: return .green
        case .warn: return .orange
        case .error: return .red
        }
    }
}

/// One computer's notifications on this phone, newest first.
struct InboxView: View {
    let events: HostEvents

    var body: some View {
        List {
            if events.inbox.isEmpty {
                ContentUnavailableView("No Notifications", systemImage: "tray",
                                       description: Text("Notifications from this computer appear here."))
            }
            ForEach(events.inbox.entries) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: entry.shownLevel.symbol)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(entry.shownLevel.color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title.isEmpty ? entry.text : entry.title).font(.headline)
                        if !entry.title.isEmpty, !entry.text.isEmpty {
                            Text(entry.text).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text(entry.at, style: .relative).font(.footnote).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .navigationTitle("Notifications")
        .toolbar {
            if !events.inbox.isEmpty {
                Button("Clear") { events.clearInbox() }
                    .accessibilityIdentifier("inbox-clear")
            }
        }
        .accessibilityIdentifier("inbox")
    }
}
