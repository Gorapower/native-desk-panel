import AVFoundation
import DeskPanelKit
import SwiftUI

/// Listen to PC audio: plays the computer's sound on the phone while the widget is on screen and the app is in
/// front. The computer must allow it (a desktop opt-in) and streams only to a phone showing this widget.
struct ListenDeckWidget: View {
    let context: WidgetContext
    @State private var model: DeckWidgetModel
    @State private var listener = PCListener()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.widgetSpace) private var space

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DeckWidgetModel(connection: context.connection))
    }

    var body: some View {
        DeckCard(context: context, model: model, symbol: "headphones", tint: .blue) { snapshot in
            let blocked = !snapshot.allowListening && listener.phase == .off
            if blocked, space.isCompact {
                WidgetMessage(text: L("Turn on listening in the computer's Control Deck settings."), symbol: "lock.fill")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ControlButton(title: listener.phase == .off ? L("Listen") : L("Stop listening"),
                                  symbol: listener.phase == .off ? "headphones" : "stop.fill",
                                  state: listener.phase == .off ? .off : .on) {
                        if listener.phase == .off {
                            DeckHaptics.tap()
                            listener.start(connection: context.connection, widget: context.key)
                        } else {
                            listener.stop()
                        }
                    }
                    .disabled(blocked)
                    .accessibilityIdentifier("deck-listen")
                    if !space.isCompact || listener.message != nil || listener.phase == .connecting {
                        ControlNote(text: !snapshot.allowListening ? L("Turn on listening in the computer's Control Deck settings.")
                            : listener.message ?? (listener.phase == .on ? L("Playing the computer's sound") : listener.phase == .connecting ? L("Connecting…") : L("Not listening")),
                                    isWarning: !snapshot.allowListening)
                    }
                }
            }
        }
        .onDisappear { listener.stop() }
        .onScreenChange { if !$0 { listener.stop() } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { listener.stop() } }
    }
}

/// Plays the NDJSON PCM packets of `GET /api/controls/listen` through `AVAudioEngine`, keeping at most half a
/// second queued (older audio is dropped rather than building up a delay).
@MainActor
@Observable
final class PCListener {
    enum Phase { case off, connecting, on }

    private(set) var phase: Phase = .off
    private(set) var message: String?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var player: AVAudioPlayerNode?
    @ObservationIgnored private var format: AVAudioFormat?
    @ObservationIgnored private let queue = QueuedAudio()
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var ownsSession = false

    func start(connection: HostConnection, widget: WidgetKey) {
        guard phase == .off else { return }
        run += 1
        let run = run
        phase = .connecting
        message = nil
        task = Task { [weak self] in
            do {
                let (status, body) = try await connection.deckListen(widget: widget)
                guard status == 200 else { throw ListenError.from(status: status) }
                // Stopped (or started again) while connecting: this run plays nothing.
                guard let self, self.run == run, !Task.isCancelled else { return }
                try ListenAudioSession.acquire()
                self.ownsSession = true
                self.phase = .on
                var reader = ListenLineReader()
                for try await chunk in body {
                    guard self.run == run, !Task.isCancelled else { return }
                    for packet in try reader.append(chunk) {
                        guard let channels = try packet.decode() else { continue }
                        try self.play(channels, rate: Double(packet.rate))
                    }
                }
                self.finish(run, L("The computer stopped sending sound."))
            } catch is CancellationError {
                self?.finish(run, nil)
            } catch let error as ListenError {
                self?.finish(run, error.message)
            } catch let error as DeckError {
                self?.finish(run, error.message)
            } catch {
                self?.finish(run, Task.isCancelled ? nil : L("Listening stopped."))
            }
        }
    }

    func stop() {
        guard phase != .off || task != nil else { return }
        run += 1
        task?.cancel()
        task = nil
        tearDown()
        phase = .off
    }

    /// Ends run `run` only: a run stopped and replaced by a newer one leaves the newer one alone.
    private func finish(_ run: Int, _ text: String?) {
        guard self.run == run else { return }
        task = nil
        tearDown()
        phase = .off
        message = text
    }

    private func tearDown() {
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        format = nil
        queue.reset()
        // Only a listener that activated the shared audio session deactivates it.
        if ownsSession {
            ownsSession = false
            ListenAudioSession.release()
        }
    }

    private func play(_ channels: [[Float]], rate: Double) throws {
        guard let frames = channels.first?.count, frames > 0 else { return }
        if format?.sampleRate != rate || format?.channelCount != AVAudioChannelCount(channels.count) || engine == nil {
            tearDownEngineOnly()
            guard let newFormat = AVAudioFormat(standardFormatWithSampleRate: rate, channels: AVAudioChannelCount(channels.count)) else {
                throw ListenError.unsupportedFormat
            }
            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: newFormat)
            try engine.start()
            player.play()
            self.engine = engine
            self.player = player
            format = newFormat
        }
        guard let format, let player else { return }
        let seconds = Double(frames) / rate
        // A slow connection gets the newest sound: skip what would push the queue past half a second.
        guard queue.seconds + seconds <= 0.5 else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let data = buffer.floatChannelData else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        for (index, samples) in channels.enumerated() {
            samples.withUnsafeBufferPointer { source in
                data[index].update(from: source.baseAddress!, count: frames)
            }
        }
        queue.add(seconds)
        let queue = queue
        player.scheduleBuffer(buffer) { queue.add(-seconds) }
    }

    private func tearDownEngineOnly() {
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        queue.reset()
    }
}

/// Seconds of sound scheduled and not yet played (updated from the audio thread).
private final class QueuedAudio: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Double = 0

    var seconds: Double { lock.lock(); defer { lock.unlock() }; return value }
    func add(_ delta: Double) { lock.lock(); value = max(0, value + delta); lock.unlock() }
    func reset() { lock.lock(); value = 0; lock.unlock() }
}

/// The app's one audio session, shared by every Listen widget (of any host) that is playing: active while at least
/// one plays, deactivated when the last one stops.
@MainActor
private enum ListenAudioSession {
    private static var users = 0

    static func acquire() throws {
        if users == 0 {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        }
        users += 1
    }

    static func release() {
        users = max(0, users - 1)
        if users == 0 {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
