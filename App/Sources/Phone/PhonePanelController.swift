import DeskPanelKit
import SwiftUI

/// One host's phone extras on the panel showing it: the panel size its battery report carries, and the battery
/// reminder card (DS-22) from that host's `config.charge`, kept in that host's `HostLocalStore`.
@MainActor
@Observable
final class PhonePanelController {
    private(set) var reminder: BatteryReminder
    @ObservationIgnored let connection: HostConnection
    @ObservationIgnored private var lastRefresh: Date?

    init(connection: HostConnection) {
        self.connection = connection
        let stored = connection.localStore.value(BatteryReminder.Stored.self, for: BatteryReminder.storageKey)
        reminder = BatteryReminder(stored: stored ?? BatteryReminder.Stored())
    }

    /// The panel's size in points, for the computer's layout editor.
    func setViewport(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        connection.phone.setViewport(PanelViewport(width: Int(size.width.rounded()), height: Int(size.height.rounded())))
    }

    func leave() {
        connection.phone.setViewport(nil)
    }

    /// Every second; the reminder is recomputed every 10 s, its auto-dismiss checked every second.
    func tick(at now: Date, canPresent: Bool) {
        var next = reminder
        if canPresent { next.expire(at: now) }
        // before the host's config arrives nothing is known: the stored session, snooze and mute stay as they are
        if let config = connection.session.config,
           lastRefresh.map({ now.timeIntervalSince($0) >= BatteryReminder.refreshInterval }) ?? true {
            lastRefresh = now
            let charge = ChargeSettings(config.config["charge"])
            next.update(charge, route: route(at: now), battery: connection.phone.device?.battery(), now: now,
                        canPresent: canPresent)
        }
        store(next)
    }

    func snooze() {
        var next = reminder
        next.snooze(at: Date())
        store(next)
    }

    func mute() {
        var next = reminder
        next.mute()
        store(next)
    }

    private func store(_ next: BatteryReminder) {
        guard next != reminder else { return }
        if next.stored != reminder.stored, !connection.isInvalidated {
            connection.localStore.set(next.stored, for: BatteryReminder.storageKey)
        }
        reminder = next
    }

    private func route(at now: Date) -> BatteryReminder.Route {
        guard connection.isAnswering(at: now) else { return .none }
        return connection.isCableConnected ? .usb : .wifi
    }
}

/// The reminder card: "Unplug the phone · 81%" with Snooze (15 min) and Mute (until the next cable session).
struct BatteryReminderCard: View {
    let controller: PhonePanelController

    var body: some View {
        if let card = controller.reminder.card {
            HStack(spacing: 10) {
                Image(systemName: card.kind == .unplug ? "powerplug" : "battery.25percent")
                    .font(.title3)
                    .foregroundStyle(card.kind == .unplug ? .orange : .red)
                Text(card.message)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("battery-reminder-text")
                Spacer(minLength: 4)
                Button("Snooze") { controller.snooze() }
                    .buttonStyle(.bordered)
                Button("Mute") { controller.mute() }
                    .buttonStyle(.bordered)
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .frame(maxWidth: 480)
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Battery reminder")
            .accessibilityIdentifier("battery-reminder")
        }
    }
}
