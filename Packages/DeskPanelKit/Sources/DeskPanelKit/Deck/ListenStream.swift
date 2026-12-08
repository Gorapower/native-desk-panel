// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/controls.js` (`listening`: the NDJSON packet
// format and its PCM decoding). Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

/// One packet of `GET /api/controls/listen`: little-endian interleaved PCM, base64 in `data` (nil for silence).
public struct ListenPacket: Decodable, Equatable, Sendable {
    public var rate: Int
    public var channels: Int
    public var bits: Int
    /// "IeeeFloat" for 32-bit float, anything else for integer PCM.
    public var encoding: String
    public var data: String?

    public init(rate: Int, channels: Int, bits: Int, encoding: String, data: String?) {
        self.rate = rate
        self.channels = channels
        self.bits = bits
        self.encoding = encoding
        self.data = data
    }

    /// Samples per channel (deinterleaved, −1…1), or nil for a packet with no audio.
    public func decode() throws -> [[Float]]? {
        guard let data, let raw = Data(base64Encoded: data) else { return nil }
        guard channels > 0, channels <= 8, rate > 0, [16, 32].contains(bits) else { throw ListenError.unsupportedFormat }
        let bytes = bits / 8
        guard raw.count % (bytes * channels) == 0 else { throw ListenError.unsupportedFormat }
        let frames = raw.count / bytes / channels
        var out = Array(repeating: [Float](repeating: 0, count: frames), count: channels)
        let float = encoding == "IeeeFloat"
        raw.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            for frame in 0..<frames {
                for channel in 0..<channels {
                    let offset = (frame * channels + channel) * bytes
                    let sample: Float
                    if bits == 16 {
                        let v = Int16(littleEndian: buffer.loadUnaligned(fromByteOffset: offset, as: Int16.self))
                        sample = Float(v) / 32768
                    } else if float {
                        let v = UInt32(littleEndian: buffer.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                        sample = Float(bitPattern: v)
                    } else {
                        let v = Int32(littleEndian: buffer.loadUnaligned(fromByteOffset: offset, as: Int32.self))
                        sample = Float(v) / 2_147_483_648
                    }
                    out[channel][frame] = sample
                }
            }
        }
        return out
    }
}

public enum ListenError: Error, Equatable, Sendable {
    case unsupportedFormat
    case invalidStream
    /// 403: listening is off on the computer, or this phone shows no Listen widget there.
    case notAllowed
    /// 429: two phones already listen.
    case busy
    case status(Int)

    public var message: String {
        switch self {
        case .unsupportedFormat: return L("Unsupported audio format.")
        case .invalidStream: return L("The audio stream could not be read.")
        case .notAllowed: return L("Listening is off. Turn it on in the computer's Control Deck settings.")
        case .busy: return L("Two phones are already listening.")
        case let .status(code): return L("Listening is unavailable (HTTP \(code)).")
        }
    }

    public static func from(status: Int) -> ListenError {
        switch status {
        case 403: return .notAllowed
        case 429: return .busy
        default: return .status(status)
        }
    }
}

/// Splits the listen stream's bytes into packets, one JSON object per line.
public struct ListenLineReader: Sendable {
    public static let maxBuffered = 1_000_000
    private var buffer = Data()

    public init() {}

    /// Adds received bytes and returns the complete packets in them.
    public mutating func append(_ chunk: Data) throws -> [ListenPacket] {
        buffer.append(chunk)
        var packets: [ListenPacket] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer = Data(buffer[buffer.index(after: newline)...])
            let trimmed = line.filter { $0 != 0x0D }
            guard !trimmed.isEmpty else { continue }
            guard let packet = try? JSONDecoder().decode(ListenPacket.self, from: Data(trimmed)) else {
                throw ListenError.invalidStream
            }
            packets.append(packet)
        }
        if buffer.count > Self.maxBuffered { throw ListenError.invalidStream }
        return packets
    }
}
