import AVFoundation
import DeskPanelKit
import Observation
import SwiftUI
import UIKit

// Shared parts of the time and personal widgets (S4).

extension WidgetContext {
    /// How this host writes clock times (`display.hour12`, `showSeconds`, `weekStart`).
    @MainActor var clockSettings: ClockSettings { ClockSettings(config: session.config?.config) }

    /// 12-hour times for this host, given the phone's own setting for "auto".
    @MainActor var twelveHour: Bool { clockSettings.hourCycle.uses12Hours() }

    /// The text of a string option, nil when missing or empty.
    func optionText(_ key: String) -> String? {
        options[key]?.stringValue.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
    }

    /// A `color` option (`#rrggbb`).
    func optionColor(_ key: String, default fallback: String) -> Color {
        let rgb = optionText(key).flatMap(RGBColor.init(hex:)) ?? RGBColor(hex: fallback)
        return rgb.map(Color.init) ?? .accentColor
    }

    /// The widget's phone-local value in its host's store (observed: the view redraws when it changes).
    @MainActor func localValue<Value: Decodable>(_ type: Value.Type, _ storeKey: String) -> Value? {
        localStore.value(type, for: storeKey)
    }

    @MainActor func setLocalValue<Value: Encodable>(_ value: Value?, _ storeKey: String) {
        localStore.set(value, for: storeKey)
    }
}

/// The small upper-case heading most cards start with.
struct TimeCardTitle: View {
    let text: String
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text.uppercased(with: Localization.locale)).font(.caption.weight(.bold)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// A round button of the timer widgets (▶, ↺, ⏭…).
struct TimeRoundButton: View {
    let symbol: String
    let label: String
    var prominent = false
    var tint: Color?
    let action: () -> Void

    @Environment(\.panelLook) private var look

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 20 : 15, weight: .semibold))
                .frame(width: prominent ? 46 : 36, height: prominent ? 46 : 36)
                .foregroundStyle(prominent ? Color.white : (tint ?? look.accentColor))
                .background(prominent ? (tint ?? look.accentColor) : Color.secondary.opacity(0.15), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A ring that fills with progress (0…1) around a time, which is sized to the ring.
struct TimeProgressRing: View {
    let progress: Double
    var color: Color
    var lineWidth: CGFloat = 7
    let label: String

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: max(0, min(1, progress)))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(label)
                    .font(.system(size: max(10, side * (label.count > 5 ? 0.2 : 0.26)), weight: .semibold, design: .rounded)
                        .monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(lineWidth + 2)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Alarms

/// The timers of one host's panel (S4): moves its Quick timers, Pomodoros and water reminders on every second while
/// the panel shows, on any page, and raises their alarms (toast, vibration, the chime when the widget asks for it).
/// A timer that ended while the app was closed rings when the panel next shows. Owned by the `HostPanelView` showing
/// the host; the state itself lives in the host's `HostLocalStore`.
@MainActor
@Observable
final class TimeAlertsController {
    let connection: HostConnection
    private(set) var toast: Toast?
    /// Alarms that went off together wait their turn, so each one is seen.
    @ObservationIgnored private var waiting: [Toast] = []

    struct Toast: Equatable, Identifiable {
        let id = UUID()
        let title: String
        let text: String
        let until: Date

        func restarted(at now: Date) -> Toast { Toast(title: title, text: text, until: now.addingTimeInterval(6)) }
    }

    @ObservationIgnored private let feedback = PanelFeedback()
    @ObservationIgnored private var player: AVAudioPlayer?

    init(connection: HostConnection) {
        self.connection = connection
    }

    /// Returns true when an alarm went off (the night screen lifts for it). `quiet`: the night screen is on, so the
    /// sound keeps quiet.
    @discardableResult
    func tick(at now: Date = Date(), quiet: Bool = false) -> Bool {
        if let toast, toast.until <= now { self.toast = nil }
        if toast == nil, !waiting.isEmpty { toast = waiting.removeFirst().restarted(at: now) }
        guard let layout = connection.session.layout else { return false }
        let alerts = TimeAlarms.tick(layout: layout, store: connection.localStore, at: now)
        guard let last = alerts.last else { return false }
        waiting += alerts.map { Toast(title: $0.title, text: $0.text, until: now.addingTimeInterval(6)) }
        if toast == nil { toast = waiting.removeFirst() }
        let settings = FeedbackSettings(config: connection.session.config?.config)
        if settings.vibrate {
            if let pattern = VibrationPattern(last.vibration.map(String.init).joined(separator: ",")) { feedback.vibrate(pattern) }
        }
        if let sounding = alerts.last(where: \.sound), !quiet {
            // a finished sequence or timer rises, a step change beeps (the stock panel's chime(volume, finished))
            let finished = sounding.kind == .timer || sounding.kind == .pomodoro(finished: true)
            play(PanelTone.pick(finished ? "rising" : "beeps", for: .notify).wav(volume: Int(sounding.volume)))
        }
        return true
    }

    func dismiss() { toast = waiting.isEmpty ? nil : waiting.removeFirst().restarted(at: Date()) }

    private func play(_ data: Data) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            let player = try AVAudioPlayer(data: data)
            player.play()
            self.player = player
        } catch {
            // Silent rather than failing.
        }
    }
}

/// The timer alarm's toast, at the top of the panel; a tap closes it.
struct TimeAlertOverlay: View {
    let controller: TimeAlertsController

    var body: some View {
        VStack {
            if let toast = controller.toast {
                Button {
                    controller.dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(toast.title).font(.subheadline.weight(.semibold))
                        Text(toast.text).font(.subheadline)
                    }
                    .frame(maxWidth: 420, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.green.opacity(0.6)))
                }
                .buttonStyle(.plain)
                .padding(.top, 10)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityIdentifier("time-alert-toast")
            }
            Spacer()
        }
        .animation(.easeInOut(duration: 0.25), value: controller.toast)
    }
}
