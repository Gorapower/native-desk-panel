import DeskPanelKit
import SwiftUI

@main
struct NativeDeskPanelApp: App {
    /// Answers which orientations the panel on screen allows (`display.orientation`).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var registry = AppEnvironment.makeRegistry()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AppLanguage.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView(registry: registry)
                .onAppear { registry.load() }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    registry.setActive(phase == .active)
                }
        }
    }
}
