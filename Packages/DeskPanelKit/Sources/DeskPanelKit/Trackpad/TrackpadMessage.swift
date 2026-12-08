import Foundation

/// One input the Trackpad widget sends to its computer: a WebSocket text message on `GET /api/trackpad`, or the JSON
/// body of `POST /api/trackpad` when the socket is not open. The agent reads `{type, dx, dy, delta}`
/// (`TrackpadHandler.Execute`, agent 0.9.22+): it rounds and clamps movement to ±500 and scroll to ±1000, and acts on
/// the multi-finger gestures only on macOS.
public enum TrackpadMessage: Equatable, Sendable {
    /// Moves the pointer by whole pixels (already scaled by the pad's gain and sensitivity).
    case move(dx: Int, dy: Int)
    case click
    /// Holds the left button (hold or double-tap drag) until `mouseUp`.
    case mouseDown
    case mouseUp
    case rightClick
    /// Scrolls by wheel units (120 = one notch); `dy` is also sent as `delta`, as the agent reads either.
    case scroll(dx: Int, dy: Int)
    /// `swipe3up`, `swipe4left`, …, `spread`, `pinch`: the Mac decides what they do from its own Trackpad settings.
    case gesture(TrackpadGesture)

    /// The `type` the agent reads.
    public var type: String {
        switch self {
        case .move: return "move"
        case .click: return "click"
        case .mouseDown: return "mousedown"
        case .mouseUp: return "mouseup"
        case .rightClick: return "rightClick"
        case .scroll: return "scroll"
        case let .gesture(gesture): return gesture.name
        }
    }

    /// The message as compact JSON, its keys in the stock web panel's order (`JSON.stringify` of the same object).
    public var json: String {
        switch self {
        case let .move(dx, dy): return #"{"type":"move","dx":\#(dx),"dy":\#(dy)}"#
        case let .scroll(dx, dy): return #"{"type":"scroll","dx":\#(dx),"dy":\#(dy),"delta":\#(dy)}"#
        default: return #"{"type":"\#(type)"}"#
        }
    }

    public var data: Data { Data(json.utf8) }
}

/// A multi-finger gesture the agent passes to macOS (`TrackpadHandler.GestureName`).
public enum TrackpadGesture: Equatable, Sendable {
    public enum Direction: String, Sendable, CaseIterable { case up, down, left, right }

    /// Three or four fingers moved together.
    case swipe(fingers: Int, Direction)
    /// Four or more fingers moved apart.
    case spread
    /// Four or more fingers moved together.
    case pinch

    public var name: String {
        switch self {
        case let .swipe(fingers, direction): return "swipe\(min(max(fingers, 3), 4))\(direction.rawValue)"
        case .spread: return "spread"
        case .pinch: return "pinch"
        }
    }
}
