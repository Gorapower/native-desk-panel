import DeskPanelKit
import SwiftUI

/// "Wake the computer" while this host does not answer: sends Wake-on-LAN magic packets for its recorded MAC
/// addresses, only on one of its own networks (MC-5). Shown only when that is possible; it can send again after 10 s
/// and says so when the computer still does not answer after 3 minutes. The computer answering resets it.
struct WakeButton: View {
    let connection: HostConnection
    var compact = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let phone = connection.phone
            let phase = connection.phase(at: context.date)
            if phase == .offline, phone.canWake(at: context.date) {
                content(phone: phone, now: context.date)
            }
        }
    }

    @ViewBuilder
    private func content(phone: HostPhone, now: Date) -> some View {
        let waking = phone.wake.isWaking(at: now)
        VStack(alignment: compact ? .trailing : .center, spacing: 4) {
            Button {
                Haptics.phone.tap()
                Task { await phone.sendWake() }
            } label: {
                Label(waking ? L("Waking…") : L("Wake \(connection.credentials.name)"), systemImage: "power")
                    .font(compact ? .caption.weight(.semibold) : .body.weight(.semibold))
            }
            .prominentButton()
            .controlSize(compact ? .small : .regular)
            .disabled(!phone.wake.canSend(at: now))
            .accessibilityIdentifier("wake-button")
            if let note = note(phone: phone, now: now) {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(compact ? .trailing : .center)
                    .frame(maxWidth: 260, alignment: compact ? .trailing : .center)
                    .accessibilityIdentifier("wake-note")
            }
        }
        .modifier(CompactSurface(enabled: compact))
    }

    private func note(phone: HostPhone, now: Date) -> String? {
        if phone.wake.failed(at: now) { return L("\(connection.credentials.name) didn't wake up.") }
        guard let outcome = phone.wake.outcome else { return nil }
        if outcome.total == 0 { return L("The wake packets could not be sent on this network.") }
        if outcome.broadcastBlocked {
            // INV-3: iOS refuses broadcasts without Apple's multicast entitlement; only the direct packets went out.
            return L("Only direct packets were sent: iOS allows broadcasts with a permission this app does not have yet.")
        }
        return nil
    }
}

/// Over the pages the button and its note float together; in the waiting view they stand in the page.
private struct CompactSurface: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.padding(8).floatingSurface(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            content
        }
    }
}
