import DeskPanelKit
import SwiftUI

/// App console (`app-console`): keys and a dial for the app in front on the computer (Windows). The agent says which
/// profile matches (labels only); the phone sends a profile id and a slot, once per press. Dial turns are counted here
/// and sent one request at a time, at most five clicks each.
struct AppConsoleWidget: View {
    let context: WidgetContext
    @State private var answer: AppConsoleState?
    @State private var refused404 = false
    @State private var unreachable = false
    @State private var banner = SystemBannerState()
    @State private var dial = DialAccumulator()
    @State private var lastAngle: Double?
    @State private var knobAngle = 0.0
    @State private var moved = 0.0
    @State private var pendingClicks = 0
    @State private var sendingDial = false
    /// On screen with the app in front: dial turns are sent only then, like the stock panel.
    @State private var visible = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let model = AppConsoleModel(answer: answer, refused404: refused404, unreachable: unreachable, options: context.options)
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(title: model.profile?.label ?? L("App console"), symbol: "dial.medium", tint: .orange)
            if let profile = model.profile, !profile.keys.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 8)], spacing: 8) {
                    ForEach(Array(profile.keys.enumerated()), id: \.offset) { index, label in
                        Button {
                            press(AppConsoleModel.keyPath(profile: profile.id, index: index, page: context.page.id,
                                                          widget: context.widget.id))
                        } label: {
                            Text(label).font(.subheadline).lineLimit(1).frame(maxWidth: .infinity, minHeight: 30)
                        }
                            .buttonStyle(.bordered)
                            .disabled(!model.keysEnabled)
                    }
                }
            }
            if model.showDial, let profile = model.profile {
                dialView(profile)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let message = model.message {
                WidgetMessage(text: message, symbol: "macwindow")
            }
            Spacer(minLength: 0)
        }
        .widgetInsets()
        .overlay(alignment: .bottom) {
            if let message = banner.message { SystemActionBanner(text: message.text, isError: message.isError).padding(6) }
        }
        .onAppear { visible = scenePhase == .active }
        .onDisappear { visible = false; pendingClicks = 0 }
        .onChange(of: scenePhase) { _, phase in
            visible = phase == .active
            if !visible { pendingClicks = 0 }
        }
        .onChange(of: model.profile?.id) { _, _ in
            pendingClicks = 0
            dial.reset()
            lastAngle = nil
        }
        .systemPolling(every: AppConsoleModel.pollInterval, id: context.key.description) {
            do {
                answer = try await context.connection.read(
                    AppConsoleState.self, AppConsoleModel.statePath(page: context.page.id, widget: context.widget.id))
                refused404 = false
                unreachable = false
            } catch HostCommandError.refused(status: 404) {
                answer = nil
                refused404 = true
            } catch {
                answer = nil
                unreachable = true
            }
            return nil
        }
        .accessibilityIdentifier("system-app-console")
    }

    private func dialView(_ profile: AppConsoleState.Profile) -> some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                Circle().fill(Color(.tertiarySystemFill))
                Capsule().fill(Color.orange).frame(width: 4, height: side * 0.18).offset(y: -side * 0.3)
                    .rotationEffect(.degrees(knobAngle))
                if profile.dial.press {
                    Circle().fill(Color(.secondarySystemFill)).frame(width: side * 0.32, height: side * 0.32)
                }
            }
            .frame(width: side, height: side)
            .position(center)
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                turn(at: value.location, center: center, side: side, profile: profile)
            }.onEnded { value in
                let distance = hypot(value.location.x - center.x, value.location.y - center.y)
                if moved < 6, distance < side * 0.16, profile.dial.press {
                    press(AppConsoleModel.pressPath(profile: profile.id, page: context.page.id, widget: context.widget.id))
                }
                lastAngle = nil
                moved = 0
            })
            .accessibilityElement()
            .accessibilityLabel("Dial")
            .accessibilityAdjustableAction { direction in
                queue(direction == .increment ? 1 : -1, profile: profile)
            }
        }
    }

    private func turn(at point: CGPoint, center: CGPoint, side: CGFloat, profile: AppConsoleState.Profile) {
        let dx = point.x - center.x, dy = point.y - center.y
        // near the centre a tiny jitter is a big angle: it neither turns nor spoils a press there
        guard hypot(dx, dy) >= side * 0.1 else { lastAngle = nil; return }
        let angle = atan2(dy, dx) * 180 / .pi
        defer { lastAngle = angle }
        guard let last = lastAngle else { return }
        var delta = angle - last
        if delta > 180 { delta -= 360 } else if delta < -180 { delta += 360 }
        knobAngle += delta
        moved += abs(delta)
        let clicks = dial.add(delta, dial: profile.dial)
        if clicks != 0 { queue(clicks, profile: profile) }
    }

    private func queue(_ clicks: Int, profile: AppConsoleState.Profile) {
        pendingClicks += clicks
        flush(profile)
    }

    /// One request at a time; turns that pile up meanwhile go in the next one.
    private func flush(_ profile: AppConsoleState.Profile) {
        if !visible { pendingClicks = 0 }
        guard !sendingDial, pendingClicks != 0 else { return }
        let n = max(-AppConsoleModel.maxClicksPerRequest, min(AppConsoleModel.maxClicksPerRequest, pendingClicks))
        pendingClicks -= n
        guard let path = AppConsoleModel.dialPath(profile: profile.id, clicks: n, page: context.page.id,
                                                  widget: context.widget.id) else { return }
        sendingDial = true
        Task {
            do {
                try await context.connection.sendConsole(path)
            } catch {
                pendingClicks = 0
                banner.show((error as? SystemActionError)?.message ?? L("Not sent"), isError: true)
            }
            sendingDial = false
            if answer?.profile?.id == profile.id { flush(profile) } else { pendingClicks = 0 }
        }
    }

    private func press(_ path: String) {
        Task {
            do {
                try await context.connection.sendConsole(path)
            } catch {
                banner.show((error as? SystemActionError)?.message ?? L("Not sent"), isError: true)
            }
        }
    }
}
