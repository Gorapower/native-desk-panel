import Foundation

/// One server-sent event: the agent writes `event: <name>\ndata: <one-line JSON>\n\n`.
public struct SSEFrame: Equatable, Sendable {
    public var event: String
    public var data: String
    /// The stream's last event id when this frame was dispatched (`id:` lines; the agent sends one per frame on
    /// `/api/bridge/stream` and none on `/api/stream`). Sent back as `Last-Event-ID` when the stream reconnects.
    public var id: String?

    public init(event: String, data: String, id: String? = nil) {
        self.event = event
        self.data = data
        self.id = id
    }
}

/// Turns the bytes of a `text/event-stream` body into frames, in any chunking (a chunk may end inside a line or
/// inside a UTF-8 sequence). Follows the WHATWG event-stream rules the agent's frames need: `\n`, `\r\n` or `\r` line
/// ends, `event` and `data` fields (several `data` lines join with `\n`), `:` comment lines, a frame without data is
/// not dispatched. `id` sets the last event id, which stays until another `id` line (a value with NUL is ignored);
/// `retry` is ignored.
public struct SSEParser: Sendable {
    /// A line longer than this (no line end in sight) is dropped instead of growing without bound. A full `state`
    /// frame is a few KB.
    public static let maxLineBytes = 1 << 20

    private var line = Data()
    private var skippingLongLine = false
    private var lastWasCR = false
    private var event = ""
    private var data: [String] = []
    private var hasData = false
    private var lastEventID: String?

    public init() {}

    /// Feeds the next bytes; returns the frames they complete, in order.
    public mutating func feed(_ chunk: Data) -> [SSEFrame] {
        var frames: [SSEFrame] = []
        for byte in chunk {
            if lastWasCR {
                lastWasCR = false
                if byte == 0x0A { continue } // the \n of a \r\n
            }
            switch byte {
            case 0x0A, 0x0D:
                lastWasCR = byte == 0x0D
                if let frame = endLine() { frames.append(frame) }
            default:
                if skippingLongLine { continue }
                if line.count >= Self.maxLineBytes {
                    line.removeAll()
                    skippingLongLine = true
                } else {
                    line.append(byte)
                }
            }
        }
        return frames
    }

    /// Clears a half-read frame, e.g. when the connection ends.
    public mutating func reset() {
        self = SSEParser()
    }

    private mutating func endLine() -> SSEFrame? {
        defer { line.removeAll(keepingCapacity: true) }
        if skippingLongLine {
            skippingLongLine = false
            return nil
        }
        if line.isEmpty {
            defer { event = ""; data = []; hasData = false }
            guard hasData else { return nil }
            return SSEFrame(event: event.isEmpty ? "message" : event, data: data.joined(separator: "\n"), id: lastEventID)
        }
        let text = String(decoding: line, as: UTF8.self)
        if text.hasPrefix(":") { return nil }
        let field: Substring
        var value: Substring
        if let colon = text.firstIndex(of: ":") {
            field = text[..<colon]
            value = text[text.index(after: colon)...]
            if value.hasPrefix(" ") { value = value.dropFirst() }
        } else {
            field = Substring(text)
            value = ""
        }
        switch field {
        case "event": event = String(value)
        case "data":
            data.append(String(value))
            hasData = true
        case "id":
            if !value.contains("\u{0}") { lastEventID = value.isEmpty ? nil : String(value) }
        default: break
        }
        return nil
    }
}
