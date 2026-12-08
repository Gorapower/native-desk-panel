import DeskPanelKit
import SwiftUI
import UIKit

/// What one media widget shows for its host: the song with its position counted on the phone, the volume, the
/// cover, and a status line after a command. Every command goes to `connection`, once.
@MainActor
@Observable
final class MediaFeed {
    let connection: HostConnection
    private(set) var playhead: MediaPlayhead?
    private(set) var status: String?
    private(set) var statusIsError = false
    /// Commands on their way, by key: their buttons wait for the answer.
    private(set) var busy: Set<String> = []
    /// A volume an answer reported, shown until the state has caught up.
    private(set) var levelAnswer: (level: AudioLevel, perApp: Bool, until: TimeInterval)?
    @ObservationIgnored private var statusTask: Task<Void, Never>?

    init(connection: HostConnection) {
        self.connection = connection
        take(connection.session.state?.playback.media)
    }

    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var media: MediaSnapshot? { playhead?.media }

    /// A new reading from the state, `GET /api/media` or a command's answer.
    func take(_ reading: MediaSnapshot?) {
        playhead = MediaPlayhead.next(after: playhead, reading: reading, at: Self.now)
    }

    /// The volume a control shows: an answer just received, else the state's.
    func level(perApp: Bool) -> AudioLevel? {
        if let answer = levelAnswer, answer.until > Self.now, answer.perApp == perApp || !answer.perApp {
            return answer.level
        }
        return connection.session.state?.playback.level(perApp: perApp)
    }

    /// Asks the agent what plays now (it reads its players only while a panel asks).
    func poll() async -> TimeInterval? {
        do {
            take(try await connection.readMedia())
        } catch {
            // the state still carries the song; the next read tries again
        }
        return MediaPolling.mediaInterval
    }

    /// Sends one command. Play/pause and seeks are shown at once; the answer then replaces what is shown.
    func send(_ command: MediaCommand, key: String) async {
        guard !busy.contains(key) else { return }
        busy.insert(key)
        defer { busy.remove(key) }
        MediaHaptics.tap()
        switch command {
        case .playPause: playhead?.togglePlaying(at: Self.now)
        case let .seek(ms): playhead?.seek(toMs: ms, at: Self.now)
        default: break
        }
        do {
            switch try await connection.media(command) {
            case let .media(reading):
                // a seek's answer may still hold the old position: the playhead's hold keeps the chosen one
                take(reading)
            case let .level(level, perApp):
                levelAnswer = (level, perApp, Self.now + 1.5)
            }
        } catch let error as MediaCommandError {
            show(error.message, error: true)
            MediaHaptics.failure()
            // what was shown at once did not happen (or may not have): the state shows what is true
            if case .playPause = command { take(connection.session.state?.playback.media) }
        } catch {
            show(L("The computer did not answer."), error: true)
        }
    }

    func isBusy(_ key: String) -> Bool { busy.contains(key) }

    func show(_ text: String, error: Bool = false) {
        status = text
        statusIsError = error
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.status = nil
        }
    }
}

enum MediaHaptics {
    @MainActor static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    @MainActor static func failure() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

extension View {
    /// Runs `body` now and then after the delay it returns, while the widget is on screen and the app is in front.
    func mediaPolling(id: String, _ body: @escaping @MainActor () async -> TimeInterval?) -> some View {
        modifier(MediaPollingModifier(id: id, body: body))
    }
}

private struct MediaPollingModifier: ViewModifier {
    let id: String
    let body: @MainActor () async -> TimeInterval?
    @Environment(\.scenePhase) private var scenePhase
    @State private var onScreen = false

    func body(content: Content) -> some View {
        content
            .onScreenChange { onScreen = $0 }
            .task(id: "\(id)|\(scenePhase == .active && onScreen)") {
                guard scenePhase == .active, onScreen else { return }
                while !Task.isCancelled {
                    let next = await body() ?? 1
                    try? await Task.sleep(nanoseconds: UInt64(max(next, 0.05) * 1_000_000_000))
                }
            }
    }
}

/// The cover of the song on one host, loaded over that host's pinned session when the art id changes, with its
/// average colour for tints.
@MainActor
@Observable
final class AlbumArt {
    private(set) var image: UIImage?
    private(set) var color: RGBColor?
    @ObservationIgnored private var loadedID: Int64?

    /// Loads the cover for `id` (run as the view's task for that id: cancelled when the id changes). A failed read is
    /// tried again a few times; only a cover that arrived counts as loaded.
    func load(id: Int64, from connection: HostConnection) async {
        guard id != loadedID else { return }
        guard id != 0 else { loadedID = 0; image = nil; color = nil; return }
        loadedID = nil // nothing shown now: returning to the previous cover loads it again
        image = nil
        color = nil
        for attempt in 0..<4 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 3_000_000_000) }
            guard !Task.isCancelled else { return }
            if let data = try? await connection.albumArt(id: id), let picture = UIImage(data: data) {
                guard !Task.isCancelled else { return }
                loadedID = id
                image = picture
                color = Self.averageColor(picture)
                return
            }
        }
    }

    /// The picture drawn into one pixel.
    static func averageColor(_ image: UIImage) -> RGBColor? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let pixel = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        guard let cg = pixel.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data),
              CFDataGetLength(data) >= 3 else { return nil }
        let rgb = (Double(bytes[0]) / 255, Double(bytes[1]) / 255, Double(bytes[2]) / 255)
        return cg.bitmapInfo.contains(.byteOrder32Little)
            ? RGBColor(red: rgb.2, green: rgb.1, blue: rgb.0)
            : RGBColor(red: rgb.0, green: rgb.1, blue: rgb.2)
    }
}

/// A widget's small title line.
struct MediaTitle: View {
    let text: String
    let symbol: String
    @Environment(\.panelLook) private var look

    var body: some View {
        Label(text.uppercased(with: Localization.locale), systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(look.accentColor)
            .lineLimit(1)
            .labelStyle(.titleAndIcon)
    }
}

/// A short note in the middle of a widget ("Nothing is playing").
struct MediaNote: View {
    let text: String
    var symbol: String?

    var body: some View {
        VStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.title2).foregroundStyle(.secondary) }
            Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 8)
    }
}

/// The status line under a widget after a command that failed.
struct MediaStatusLine: View {
    let feed: MediaFeed

    var body: some View {
        if let status = feed.status {
            Text(status)
                .font(.caption2)
                .foregroundStyle(feed.statusIsError ? Color.red : Color.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("media-status")
                .transition(.opacity)
        }
    }
}
