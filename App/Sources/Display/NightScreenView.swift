import DeskPanelKit
import SwiftUI

/// The night clock (DS-4, DS-6): a large dim time and the date on black, drifting with pixel shift; in AOD, the
/// weather under it when the computer set a place (the phone's own Open-Meteo read). A tap wakes the
/// panel for 30 s; in AOD a tap shows the way out instead. The flashlight button sits under the clock when the
/// computer turned it on (DS-7); while it is lit, the white screen (or the flash) stays until a tap or its time.
struct NightScreenView: View {
    let display: PanelDisplayController
    /// `display.hour12` from the host: true, false or nil for the phone's own setting.
    let hour12: Bool?

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.periodic(from: .now, by: display.look.refreshInterval)) { context in
                let short = min(proxy.size.width, proxy.size.height)
                let offset = PixelShift.nightOffset(enabled: display.settings.pixelShift, shortSide: short, at: context.date)
                ZStack {
                    Color.black
                    VStack(spacing: short * 0.03) {
                        Text(timeText(context.date))
                            .font(.system(size: short * 0.3, weight: .thin, design: .rounded))
                            .monospacedDigit()
                            .minimumScaleFactor(0.4)
                            .lineLimit(1)
                            .accessibilityIdentifier("night-clock")
                        Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Localization.locale)))
                            .font(.system(size: max(14, short * 0.055), weight: .regular, design: .rounded))
                        if let place = WeatherPlace.aod(display.aodOn, config: display.connection.session.config?.config) {
                            NightWeatherLine(feed: WeatherReport.feed(host: display.connection.id, place: place), place: place,
                                             size: max(14, short * 0.055))
                        }
                        if display.torchAvailable {
                            Button {
                                display.turnTorchOn()
                            } label: {
                                Label("Flashlight", systemImage: "flashlight.on.fill")
                                    .labelStyle(.iconOnly)
                                    .font(.title2)
                                    .padding(14)
                                    .background(Circle().fill(Color.white.opacity(0.08)))
                            }
                            .accessibilityIdentifier("night-torch")
                            .padding(.top, short * 0.03)
                        }
                    }
                    .foregroundStyle(Color(white: 0.55))
                    .padding(.horizontal, 24)
                    .offset(x: offset.x, y: offset.y)
                    if display.aodExitShown {
                        VStack {
                            Spacer()
                            Button("Turn Off Always On") { display.setAOD(false) }
                                .buttonStyle(.bordered)
                                .tint(Color(white: 0.6))
                                .accessibilityIdentifier("aod-exit")
                                .padding(.bottom, 28)
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { display.wakeTouch() }
            }
            if display.torch == .screen {
                Color.white
                    .overlay(alignment: .bottom) {
                        Text("Tap to turn off").font(.footnote).foregroundStyle(.gray).padding(.bottom, 30)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { display.turnTorchOff() }
                    .accessibilityIdentifier("torch-screen")
            } else if display.torch == .flash {
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { display.turnTorchOff() }
                    .accessibilityLabel("Flashlight on. Tap to turn off.")
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("night-screen")
    }

    private func timeText(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        if let hour12 {
            style = style.locale(Locale(identifier: hour12 ? "en_US_POSIX" : "en_GB"))
        }
        return date.formatted(style)
    }
}

/// The weather line under the AOD clock: the sky, the temperature and the place. Read only while it is shown; no
/// forecast, no line (never an error).
private struct NightWeatherLine: View {
    let feed: WebFeed<WeatherReport>
    let place: WeatherPlace
    let size: CGFloat

    var body: some View {
        Group {
            if let now = feed.value.flatMap({ WeatherNow(forecast: $0.forecast, place: place) }) {
                HStack(spacing: 8) {
                    Image(systemName: now.symbol)
                    Text(verbatim: now.temperature).monospacedDigit()
                    Text(now.description)
                }
                .font(.system(size: size, weight: .regular, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("night-weather")
            } else {
                Color.clear.frame(width: 1, height: 1)
            }
        }
        .watching([feed])
    }
}

/// The idle dim layer (DS-11): dark over the panel; the touch that lifts it does nothing else.
struct DimLayer: View {
    let display: PanelDisplayController

    var body: some View {
        Color.black.opacity(IdleDim.shade)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in display.wakeTouch() })
            .accessibilityLabel("Panel dimmed. Tap to brighten.")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("dim-layer")
    }
}
