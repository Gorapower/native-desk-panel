import DeskPanelKit
import SwiftUI

/// Rules (`rules`): the computer's enabled automation rules, active ones first and marked, with a button that pauses
/// them all for an hour or resumes them (`POST /api/rules/pause`). Rules are edited on the computer.
struct RulesWidget: View {
    let context: WidgetContext
    @State private var sending = false
    /// The pause command's own answer, until the next state carries it.
    @State private var answered: Date??
    @State private var failure: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { timeline in
            let list = RuleList(config: context.session.config?.config, state: context.session.state, now: timeline.date)
            let pausedUntil = answered.map { $0.flatMap { $0 > timeline.date ? $0 : nil } } ?? list.pausedUntil
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(context.options["title"]?.stringValue ?? L("Rules")).font(.headline).lineLimit(1)
                    Spacer()
                    if context.session.state != nil {
                        Button {
                            toggle(resume: pausedUntil != nil)
                        } label: {
                            Label(pausedUntil != nil ? L("Resume") : L("Pause"),
                                  systemImage: pausedUntil != nil ? "play.fill" : "pause.fill")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(pausedUntil != nil ? .orange : nil)
                        .disabled(sending)
                        .accessibilityIdentifier("rules-pause-\(context.widget.id)")
                    }
                }
                if let pausedUntil {
                    Text(L("Paused until \(pausedUntil.formatted(date: .omitted, time: .shortened))"))
                        .font(.caption).foregroundStyle(.orange)
                }
                if let failure {
                    Text(failure).font(.caption).foregroundStyle(.secondary)
                }
                if list.rows.isEmpty {
                    Text("Add rules in the computer's settings.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(list.rows) { row in
                                let active = row.active && pausedUntil == nil
                                HStack(spacing: 8) {
                                    Image(systemName: RuleSymbols.symbol(row.rule.when))
                                        .frame(width: 20)
                                        .foregroundStyle(active ? Color.accentColor : .secondary)
                                    Text(row.rule.title).lineLimit(1)
                                    Spacer(minLength: 4)
                                    Circle()
                                        .fill(active ? Color.green : Color.secondary.opacity(0.3))
                                        .frame(width: 8, height: 8)
                                }
                                .font(.subheadline)
                                .padding(.vertical, 3)
                                .accessibilityElement(children: .combine)
                                .accessibilityValue(active ? L("active") : "")
                            }
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: context.session.state?.rulesPaused) { answered = nil }
        .accessibilityIdentifier("rules-\(context.widget.id)")
    }

    private func toggle(resume: Bool) {
        sending = true
        failure = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            do {
                answered = .some(try await context.connection.pauseRules(minutes: resume ? 0 : 60))
            } catch HostCommandError.refused(let status) {
                failure = L("The computer refused (\(status)).")
            } catch {
                failure = L("\(context.connection.credentials.name) did not answer.")
            }
            sending = false
        }
    }
}

/// A symbol for each rule trigger.
enum RuleSymbols {
    static func symbol(_ when: String) -> String {
        switch when {
        case "session-waiting": return "hourglass"
        case "session-busy": return "gearshape.2"
        case "media-playing": return "music.note"
        case "process-running", "app-in-front": return "macwindow"
        case "mic-in-use": return "mic.fill"
        case "camera-in-use": return "video.fill"
        case "obs-live": return "dot.radiowaves.left.and.right"
        case "calendar-event": return "calendar"
        case "calendar-soon": return "alarm"
        case "cpu-above": return "flame"
        case "cpu-temp-above", "phone-battery-temp-above": return "thermometer.medium"
        case "idle": return "moon.zzz"
        case "time": return "clock"
        case "push": return "antenna.radiowaves.left.and.right"
        case "quota-above": return "gauge.with.dots.needle.67percent"
        case "review-requested": return "eye"
        case "ci-failed": return "xmark.circle"
        case "battery-low": return "battery.25"
        case "ping-high": return "wifi.exclamationmark"
        case "website-down": return "globe"
        case "always": return "calendar.badge.clock"
        default: return "bolt"
        }
    }
}
