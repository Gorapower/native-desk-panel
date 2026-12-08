import DeskPanelKit
import Foundation

/// The bridge's wording, shared by the app and the Share extension.
enum BridgeCopy {
    static func title(_ status: BridgeReceiveStatus) -> String {
        switch status {
        case .connected: return L("Connected")
        case .waiting: return L("Connecting")
        case .paused: return L("Paused")
        case .phoneOff: return L("Off")
        case .macOff: return L("Off on Computer")
        case .notSupported: return L("Not Available")
        case .pairAgain: return L("Pair Again")
        }
    }

    static func explanation(_ status: BridgeReceiveStatus, name: String) -> String {
        switch status {
        case .connected:
            return L("Text copied on \(name) lands on this device's clipboard while Native Desk Panel is open.")
        case .waiting:
            return L("Connecting to \(name)'s clipboard…")
        case .paused:
            return L("Paused while the app is in the background. Copies from the last two minutes arrive when you return.")
        case .phoneOff:
            return L("Turn on to put text copied on \(name) on this device's clipboard while the app is open.")
        case .macOff:
            return L("“Share copied text with the phone” is off on \(name). Turn it on in the agent's Phone bridge settings.")
        case .notSupported:
            return L("\(name) has no phone bridge. It is available on Macs running the PhoneBox agent.")
        case .pairAgain:
            return L("\(name) refused this device's key. Pair again from the computer's settings.")
        }
    }

    static func sendResult(_ result: BridgeSendResult, name: String) -> String {
        switch result {
        case .sent: return L("Sent to \(name)'s clipboard.")
        case .nothingToSend: return L("The clipboard has no text to send.")
        case .tooLarge: return L("Too long: \(name) takes up to 64 KB of text.")
        case .macOff: return L("“Share copied text with the phone” is off on \(name).")
        case .notSupported: return L("\(name) has no phone bridge.")
        case .pairAgain: return L("\(name) refused this device's key. Pair again.")
        case let .unreachable(message): return L("Not sent. \(message)")
        case .unknown: return L("No answer from \(name). The text may have arrived; it was not sent again.")
        case let .failed(status): return L("\(name) could not take the text (HTTP \(status)).")
        }
    }
}
