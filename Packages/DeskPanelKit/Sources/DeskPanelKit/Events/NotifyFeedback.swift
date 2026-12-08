// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/tones.js` (the tones and their notes) and
// `www/main.js` (buzz, playConfiguredSound, handleNotify's chime window).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// A vibration as Android writes it: milliseconds of wait, on, wait, on… The panel plays it with Core Haptics where
/// the device has a vibration motor (iPhone) and skips it elsewhere (iPad).
public struct VibrationPattern: Equatable, Sendable {
    /// One pulse: starts `start` seconds after the pattern begins and lasts `duration` seconds.
    public struct Pulse: Equatable, Sendable {
        public var start: TimeInterval
        public var duration: TimeInterval
    }

    public var pulses: [Pulse]

    /// Parses `"0,70,110,70"`; nil when it holds no pulse.
    public init?(_ pattern: String) {
        let values = pattern.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard !values.isEmpty, values.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        var at = 0.0
        var pulses: [Pulse] = []
        for (i, value) in values.enumerated() {
            let seconds = value! / 1000
            if i % 2 == 1, seconds > 0 { pulses.append(Pulse(start: at, duration: seconds)) }
            at += seconds
        }
        guard !pulses.isEmpty else { return nil }
        self.pulses = pulses
    }

    /// A notification.
    public static let notify = VibrationPattern("0,70,110,70")!
    /// An error notification.
    public static let notifyError = VibrationPattern("0,90,90,90,90,160")!
    /// A page switch starts its countdown.
    public static let countdown = VibrationPattern("0,40")!
}

/// The built-in tones a sound can be set to (`display.notifyTone` and friends), as notes of sine waves.
public struct PanelTone: Equatable, Sendable {
    public var name: String
    /// Frequencies in Hz, one per note.
    public var notes: [Double]
    /// Seconds from one note to the next.
    public var step: Double
    /// Seconds one note rings.
    public var length: Double

    public static let all: [PanelTone] = [
        PanelTone(name: "beeps", notes: [880, 880], step: 0.25, length: 0.24),
        PanelTone(name: "rising", notes: [660, 880, 1100], step: 0.25, length: 0.24),
        PanelTone(name: "falling", notes: [1100, 880, 660], step: 0.25, length: 0.24),
        PanelTone(name: "dingdong", notes: [988, 784], step: 0.4, length: 0.5),
        PanelTone(name: "bell", notes: [1047], step: 0.9, length: 0.9),
    ]

    /// The tone named `name`, or the one `sound` has always played when the name is missing or unknown.
    public static func pick(_ name: String?, for sound: PanelSound) -> PanelTone {
        if let name, let tone = all.first(where: { $0.name == name }) { return tone }
        let fallback = sound == .finish ? "rising" : "beeps"
        return all.first { $0.name == fallback }!
    }

    public var duration: TimeInterval { Double(notes.count - 1) * step + length }

    /// The tone as a 16-bit mono WAV file at `volume` percent (10–100), for `AVAudioPlayer`.
    public func wav(volume: Int, sampleRate: Int = 22_050) -> Data {
        let peak = 0.4 * Double(min(100, max(10, volume))) / 100
        let count = Int(duration * Double(sampleRate)) + 1
        var samples = [Double](repeating: 0, count: count)
        for (i, freq) in notes.enumerated() {
            let start = Double(i) * step
            let first = Int(start * Double(sampleRate))
            let ringing = Int(length * Double(sampleRate))
            for n in 0..<ringing where first + n < count {
                let t = Double(n) / Double(sampleRate)
                // A 10 ms attack and an exponential fade to silence just before the note ends: no clicks.
                let attack = min(1, t / 0.01)
                let fade = pow(0.0001, max(0, t - 0.01) / max(0.01, length - 0.03))
                samples[first + n] += peak * attack * fade * sin(2 * .pi * freq * t)
            }
        }
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36) + bytes)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(sampleRate)); append(UInt32(sampleRate * 2)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(bytes)
        for sample in samples {
            append(Int16(max(-1, min(1, sample)) * Double(Int16.max)))
        }
        return data
    }
}

/// The panel's sounds the computer can configure.
public enum PanelSound: String, Sendable {
    case notify
    case finish
    case approval
}

/// The feedback settings a host's `config.display` (and `config.soundRevs`) gives this phone.
public struct FeedbackSettings: Equatable, Sendable {
    /// `display.vibrate` (default on).
    public var vibrate: Bool
    /// `display.notifySound`: chime for a notification that does not say (default off).
    public var notifySound: Bool
    /// `display.notifyTone`.
    public var notifyTone: String?
    /// `display.finishSoundVolume`, percent (default 70).
    public var volume: Int
    /// `soundRevs.notify`: the computer has a custom notification sound at `GET /api/sound/notify?v=<rev>`.
    public var notifySoundRev: String?

    public init(vibrate: Bool = true, notifySound: Bool = false, notifyTone: String? = nil, volume: Int = 70,
                notifySoundRev: String? = nil) {
        self.vibrate = vibrate
        self.notifySound = notifySound
        self.notifyTone = notifyTone
        self.volume = volume
        self.notifySoundRev = notifySoundRev
    }

    /// Reads the `config` object of `GET /api/config`.
    public init(config: JSONValue?) {
        let display = config?["display"] ?? .null
        let rev: String?
        switch config?["soundRevs"]?["notify"] {
        case let .string(s)?: rev = s.isEmpty ? nil : s
        case let .number(n)?: rev = JSONValue.number(n).int64Value.map(String.init) ?? String(n)
        default: rev = nil
        }
        self.init(vibrate: display["vibrate"]?.boolValue != false,
                  notifySound: display["notifySound"]?.boolValue == true,
                  notifyTone: display["notifyTone"]?.stringValue,
                  volume: display["finishSoundVolume"]?.lenientInt ?? 70,
                  notifySoundRev: rev)
    }

    /// Whether `notification` chimes: its own `sound` wins over `display.notifySound`.
    public func chimes(_ notification: PanelNotification) -> Bool {
        notification.sound ?? notifySound
    }

    /// The custom sound's path, when the computer has one.
    public var notifySoundPath: String? {
        notifySoundRev.map { rev in
            "/api/sound/notify?v=" + (rev.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(["&", "=", "+"])) ?? rev)
        }
    }
}

/// One chime for notifications that come together (a backlog delivered at once): a chime starts a 1.5 s window in
/// which the next ones stay quiet. Only a chime that plays opens the window.
public struct ChimeWindow: Sendable {
    public static let length: TimeInterval = 1.5
    private var lastChime: Date?

    public init() {}

    /// Whether a chime may play now; if so, the window starts.
    public mutating func take(at now: Date) -> Bool {
        if let lastChime, now.timeIntervalSince(lastChime) <= Self.length, now >= lastChime { return false }
        lastChime = now
        return true
    }
}
