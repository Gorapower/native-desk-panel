import AVFoundation
import DeskPanelKit
import Speech

/// The phone's speech recognizer for the Dictation widget: `SFSpeechRecognizer` fed by `AVAudioEngine`, on the
/// device only when the widget asks for it. The microphone is open only between `start` and the final result, at
/// most a minute. Nothing heard is kept.
@MainActor
final class SystemSpeechRecognizer: SpeechRecognizing {
    static let maxListening: TimeInterval = 60

    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var events: (@MainActor (SpeechEvent) -> Void)?
    private var limit: Task<Void, Never>?
    private var run = 0

    var isAvailable: Bool { SFSpeechRecognizer() != nil }

    func start(language: String?, onDevice: Bool, events: @escaping @MainActor (SpeechEvent) -> Void) -> Bool {
        teardown()
        let recognizer = language.flatMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) } ?? SFSpeechRecognizer()
        guard let recognizer else { return false }
        run += 1
        let run = run
        self.events = events
        Task { @MainActor in
            guard await self.authorized(run: run) else { return }
            guard run == self.run else { return }
            guard recognizer.isAvailable else { return self.finish(.failed(.network), run: run) }
            if onDevice && !recognizer.supportsOnDeviceRecognition { return self.finish(.failed(.offlineUnsupported), run: run) }
            do {
                try self.begin(recognizer, onDevice: onDevice, run: run)
            } catch {
                self.finish(.failed(.unavailable), run: run)
            }
        }
        return true
    }

    func stop() {
        guard task != nil else { return }
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio() // the final result follows
    }

    func cancel() {
        run += 1
        teardown()
    }

    // MARK: -

    /// Speech recognition, then the microphone; a refusal ends the session with the matching note.
    private func authorized(run: Int) async -> Bool {
        let speechBefore = SFSpeechRecognizer.authorizationStatus()
        let speech: SFSpeechRecognizerAuthorizationStatus = speechBefore == .notDetermined
            ? await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0) } }
            : speechBefore
        guard speech == .authorized else {
            finish(.failed(speechBefore == .notDetermined ? .permission : .permissionBlocked), run: run)
            return false
        }
        let micBefore = AVAudioApplication.shared.recordPermission
        let mic = micBefore == .undetermined ? await AVAudioApplication.requestRecordPermission() : micBefore == .granted
        guard mic else {
            finish(.failed(micBefore == .undetermined ? .permission : .permissionBlocked), run: run)
            return false
        }
        return true
    }

    private func begin(_ recognizer: SFSpeechRecognizer, onDevice: Bool, run: Int) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = onDevice
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        engine.prepare()
        try engine.start()
        self.engine = engine
        self.request = request
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal == true
            let failure = error.map(Self.failure)
            Task { @MainActor [weak self] in
                guard let self, run == self.run else { return }
                if let failure, !isFinal {
                    self.finish(failure == .noMatch && !(text ?? "").isEmpty ? .final(text ?? "") : .failed(failure), run: run)
                } else if isFinal {
                    self.finish(.final(text ?? ""), run: run)
                } else if let text {
                    self.events?(.partial(text))
                }
            }
        }
        events?(.ready)
        limit = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.maxListening * 1_000_000_000))
            guard let self, run == self.run, !Task.isCancelled else { return }
            self.stop()
        }
    }

    private func finish(_ event: SpeechEvent, run: Int) {
        guard run == self.run else { return }
        let events = self.events
        teardown()
        events?(event)
    }

    private func teardown() {
        limit?.cancel()
        limit = nil
        task?.cancel()
        task = nil
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        engine = nil
        request = nil
        events = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// kAFAssistantErrorDomain 1110: no speech; 1101/1107 and URL errors: the recognizer's server or connection.
    nonisolated static func failure(_ error: Error) -> SpeechFailure {
        let error = error as NSError
        switch (error.domain, error.code) {
        case ("kAFAssistantErrorDomain", 1110), ("kAFAssistantErrorDomain", 203): return .noMatch
        case ("kAFAssistantErrorDomain", 216), ("kAFAssistantErrorDomain", 301): return .cancelled
        case (NSURLErrorDomain, _), ("kAFAssistantErrorDomain", 1101), ("kAFAssistantErrorDomain", 1107): return .network
        default: return .noMatch
        }
    }
}
