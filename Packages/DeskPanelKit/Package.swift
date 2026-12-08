// swift-tools-version: 5.10
import PackageDescription

// The app's core: the PhoneBox agent protocol (pairing links, the claim, /api/state), the pinned TLS transport, and
// the host-scoped state (one credential record, pin, connection, retry schedule and metrics history per paired
// computer). Everything here is testable without the app target: `swift test` on a Mac, or `xcodebuild test`
// against an iOS Simulator for the Keychain store.
let package = Package(
    name: "DeskPanelKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "DeskPanelKit", targets: ["DeskPanelKit"]),
    ],
    targets: [
        .target(name: "DeskPanelKit"),
        .testTarget(
            name: "DeskPanelKitTests",
            dependencies: ["DeskPanelKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
