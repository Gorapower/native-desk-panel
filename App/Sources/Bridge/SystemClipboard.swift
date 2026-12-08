import DeskPanelKit
import UIKit

/// The device's general pasteboard. Only written (text copied on a computer), never read: sending reads the
/// clipboard through SwiftUI's `PasteButton`, which needs no paste prompt.
@MainActor
final class SystemClipboard: ClipboardWriter {
    func setString(_ text: String) {
        UIPasteboard.general.string = text
    }
}
