import DeskPanelKit
import Foundation

/// The bridge's wording, shared by the app and the Share extension.
enum BridgeCopy {
    static func title(_ status: BridgeReceiveStatus) -> String {
        switch status {
        case .connected: return "Connected"
        case .waiting: return "Connecting"
        case .paused: return "Paused"
        case .phoneOff: return "Off"
        case .macOff: return "Off on Computer"
        case .notSupported: return "Not Available"
        case .pairAgain: return "Pair Again"
        }
    }

    static func explanation(_ status: BridgeReceiveStatus, name: String) -> String {
        switch status {
        case .connected:
            return "Text copied on \(name) lands on this device's clipboard while Native Desk Panel is open."
        case .waiting:
            return "Connecting to \(name)'s clipboard…"
        case .paused:
            return "Paused while the app is in the background. Copies from the last two minutes arrive when you return."
        case .phoneOff:
            return "Turn on to put text copied on \(name) on this device's clipboard while the app is open."
        case .macOff:
            return "“Share copied text with the phone” is off on \(name). Turn it on in the agent's Phone bridge settings."
        case .notSupported:
            return "\(name) has no phone bridge. It is available on Macs running the PhoneBox agent."
        case .pairAgain:
            return "\(name) refused this device's key. Pair again from the computer's settings."
        }
    }

    static func sendResult(_ result: BridgeSendResult, name: String) -> String {
        switch result {
        case .sent: return "Sent to \(name)'s clipboard."
        case .nothingToSend: return "The clipboard has no text to send."
        case .tooLarge: return "Too long: \(name) takes up to 64 KB of text."
        case .macOff: return "“Share copied text with the phone” is off on \(name)."
        case .notSupported: return "\(name) has no phone bridge."
        case .pairAgain: return "\(name) refused this device's key. Pair again."
        case let .unreachable(message): return "Not sent. \(message)"
        case .unknown: return "No answer from \(name). The text may have arrived; it was not sent again."
        case let .failed(status): return "\(name) could not take the text (HTTP \(status))."
        }
    }
}
