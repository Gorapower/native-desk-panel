import DeskPanelKit
import SwiftUI

@main
struct NativeDeskPanelApp: App {
    @State private var registry = AppEnvironment.makeRegistry()
    @Environment(\.scenePhase) private var scenePhase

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
