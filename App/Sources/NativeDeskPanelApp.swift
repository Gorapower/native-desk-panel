import DeskPanelKit
import SwiftUI

@main
struct NativeDeskPanelApp: App {
    /// Answers which orientations the panel on screen allows (`display.orientation`).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// One registry for every window: each window shows the computers it chooses from it.
    @State private var registry = AppEnvironment.makeRegistry()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AppLanguage.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView(registry: registry)
                .modifier(RegistryLifecycle(registry: registry, scenePhase: scenePhase))
        }
        // iPad: a computer opened from All Computers in a window of its own, beside another (P2). Its own `RootView`
        // has its own picker, so the two windows never share a "current" computer.
        WindowGroup(id: ComputerWindow.id, for: String.self) { $host in
            RootView(registry: registry, openedFor: host.map(HostID.init))
                .modifier(RegistryLifecycle(registry: registry, scenePhase: scenePhase))
        }
    }
}

/// The window group of one computer.
enum ComputerWindow {
    static let id = "computer"
}

/// Loads the paired computers once (a second window shares them) and runs them while the app is in front.
private struct RegistryLifecycle: ViewModifier {
    let registry: HostRegistry
    let scenePhase: ScenePhase

    func body(content: Content) -> some View {
        content
            .onAppear { registry.loadIfNeeded() }
            .onChange(of: scenePhase, initial: true) { _, phase in
                registry.setActive(phase == .active)
            }
    }
}
