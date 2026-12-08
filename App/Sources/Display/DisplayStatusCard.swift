import DeskPanelKit
import SwiftUI

/// What this computer's display settings do on this phone right now, on the connection screen: the screen hold and
/// power standby, the night screen, the theme, and pinning with Guided Access. Settings are changed on the computer.
struct DisplayStatusCard: View {
    let display: PanelDisplayController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Display").font(.headline)
            row("Screen", value: keepAwakeText, symbol: display.keepsAwake ? "sun.max" : "moon.zzz")
                .accessibilityIdentifier("display-keep-awake")
            row("Night screen", value: nightText, symbol: "moon.stars")
                .accessibilityIdentifier("display-night")
            row("Theme", value: themeText, symbol: "paintpalette")
            if display.settings.pin {
                VStack(alignment: .leading, spacing: 4) {
                    row("Pinning", value: display.guidedAccessOn ? "Guided Access is on" : "Guided Access is off",
                        symbol: display.guidedAccessOn ? "lock" : "lock.open")
                    if !display.guidedAccessOn {
                        Text("This computer asks to keep the panel pinned. iOS lets only a supervised device pin an app by itself; start Guided Access with a triple-click of the side or Home button (Settings › Accessibility › Guided Access).")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("display-pinning")
            }
            if display.settings.volumeKeys {
                Text("Page turns with the volume buttons are not available on iPhone and iPad; swipe instead.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var keepAwakeText: String {
        let s = display.settings
        switch s.standby {
        case .off: return display.keepsAwake ? "Kept on" : "Follows Auto-Lock"
        case .data:
            return display.keepsAwake ? "Kept on; sleeps \(s.standbyGraceSec) s after the computer stops answering"
                : "Computer not answering: follows Auto-Lock"
        case .power:
            return display.keepsAwake ? "Kept on; sleeps \(s.standbyGraceSec) s after charging stops"
                : "Not charging: follows Auto-Lock"
        }
    }

    private var nightText: String {
        if display.aodOn { return display.nightOn ? "Always on" : "Always on (woken)" }
        if display.nightOn { return "On" }
        let n = display.settings.night
        guard n.enabled else { return "No schedule" }
        func hm(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
        return "\(hm(n.start))–\(hm(n.end))"
    }

    private var themeText: String {
        let name = display.look.theme.name.rawValue
        return name.prefix(1).uppercased() + name.dropFirst() + (display.look.eInk ? ", e-ink" : "")
    }

    private func row(_ title: String, value: String, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Label(title, systemImage: symbol)
            Spacer()
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}
