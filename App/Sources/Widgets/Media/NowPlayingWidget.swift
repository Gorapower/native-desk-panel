import DeskPanelKit
import SwiftUI

/// Now playing (`media`): the computer's song with its cover, a position bar that seeks on release, play/pause,
/// previous and next, and a volume row. With the widget's `volume` option on, the row sets the playing app's own
/// volume and, where the computer has several players (Windows), a sideways swipe on the cover or a tap on the
/// counter shows the next one. Everything is sent to this widget's host, once.
struct NowPlayingWidget: View {
    let context: WidgetContext
    @State private var feed: MediaFeed
    @State private var art = AlbumArt()
    @State private var scrub: Double?
    @State private var scrubTrack: String?
    @State private var volumeDrag: Double?
    @State private var swipe: CGFloat = 0
    @State private var switching = false
    @Environment(\.panelLook) private var look

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: MediaFeed(connection: context.connection))
    }

    private var options: MediaOptions { MediaOptions(context.options) }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let wide = size.width > size.height * 1.25
            let compact = size.height < 150
            ZStack {
                if let tint = art.color, look.artTint, feed.media != nil {
                    LinearGradient(colors: [Color(tint).opacity(0.35), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .allowsHitTesting(false)
                }
                content(size: size, wide: wide, compact: compact)
                    .padding(10)
            }
        }
        .onChange(of: context.session.state?.playback.media) { _, reading in feed.take(reading) }
        .task(id: feed.media?.artId ?? 0) { await art.load(id: feed.media?.artId ?? 0, from: context.connection) }
        .mediaPolling(id: "media|" + context.key.description) { await feed.poll() }
        .animation(.easeOut(duration: 0.2), value: feed.status)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("media-widget")
    }

    @ViewBuilder
    private func content(size: CGSize, wide: Bool, compact: Bool) -> some View {
        let media = feed.media
        if wide {
            HStack(spacing: 12) {
                cover(media).frame(width: min(size.height - 20, size.width * 0.4))
                VStack(alignment: options.centered ? .center : .leading, spacing: 6) {
                    info(media)
                    Spacer(minLength: 0)
                    controls(media, compact: compact)
                }
            }
        } else {
            VStack(alignment: options.centered ? .center : .leading, spacing: 6) {
                if size.height > 300 {
                    cover(media).frame(maxWidth: .infinity, maxHeight: size.height * 0.42)
                }
                info(media)
                Spacer(minLength: 0)
                controls(media, compact: compact)
            }
        }
    }

    // MARK: - Song

    private func cover(_ media: MediaSnapshot?) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemFill))
            if let image = art.image, media != nil {
                Image(uiImage: image).resizable().scaledToFill()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                Image(systemName: media?.isRadio == true ? "dot.radiowaves.left.and.right" : "music.note")
                    .font(.largeTitle).foregroundStyle(.secondary)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .offset(x: swipe)
        .opacity(1 - min(0.6, Double(abs(swipe)) / 300))
        .accessibilityHidden(true)
        .playerSwipe(enabled: MediaRules.canSwitchPlayers(media, perApp: options.perApp) && !switching, offset: $swipe) { step in
            Task { await select(step) }
        }
    }

    private func info(_ media: MediaSnapshot?) -> some View {
        VStack(alignment: options.centered ? .center : .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: media?.isRadio == true ? "dot.radiowaves.left.and.right" : "hifispeaker")
                    .font(.caption2)
                Text(media.map { $0.app.isEmpty ? "Media" : $0.app } ?? "Media")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                if let media, MediaRules.canSwitchPlayers(media, perApp: options.perApp) {
                    Button {
                        Task { await select(1) }
                    } label: {
                        Text("‹ \(MediaRules.playerCounter(media)) ›").font(.caption.monospacedDigit().weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .disabled(switching)
                    .accessibilityLabel("Next player, \(MediaRules.playerCounter(media))")
                    .accessibilityIdentifier("media-players")
                }
            }
            .foregroundStyle(look.accentColor)
            Text(media.map { $0.title.isEmpty ? "Unknown track" : $0.title } ?? "Nothing playing")
                .font(.headline)
                .foregroundStyle(look.text)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("media-title")
            Text(media.map { $0.subtitle.isEmpty ? "—" : $0.subtitle } ?? "Press play to resume")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .offset(x: swipe)
        .opacity(1 - min(0.6, Double(abs(swipe)) / 300))
        .frame(maxWidth: .infinity, alignment: options.centered ? .center : .leading)
        .contentShape(Rectangle())
        .playerSwipe(enabled: MediaRules.canSwitchPlayers(media, perApp: options.perApp) && !switching, offset: $swipe) { step in
            Task { await select(step) }
        }
    }

    private func select(_ step: Int) async {
        guard !switching else { return }
        switching = true
        withAnimation(.easeIn(duration: 0.16)) { swipe = CGFloat(-step) * 120 }
        await feed.send(.selectPlayer(step: step), key: "select")
        swipe = CGFloat(step) * 70
        withAnimation(.easeOut(duration: 0.24)) { swipe = 0 }
        switching = false
    }

    // MARK: - Controls

    @ViewBuilder
    private func controls(_ media: MediaSnapshot?, compact: Bool) -> some View {
        VStack(spacing: 6) {
            position(media)
            HStack(spacing: 18) {
                transport("prev", .previous, symbol: "backward.fill", label: "Previous track", enabled: media != nil)
                transport("playpause", .playPause, symbol: media?.playing == true ? "pause.fill" : "play.fill",
                          label: media?.playing == true ? "Pause" : "Play", enabled: true, prominent: true)
                transport("next", .next, symbol: "forward.fill", label: "Next track", enabled: media != nil)
            }
            .frame(maxWidth: .infinity)
            if !compact { volumeRow() }
            MediaStatusLine(feed: feed)
        }
    }

    private func transport(_ key: String, _ command: MediaCommand, symbol: String, label: String, enabled: Bool,
                           prominent: Bool = false) -> some View {
        Button {
            Task { await feed.send(command, key: key) }
        } label: {
            Image(systemName: symbol)
                .font(prominent ? .title : .title3)
                .frame(width: prominent ? 52 : 40, height: prominent ? 52 : 40)
                .background(prominent ? AnyShapeStyle(look.accentColor.opacity(0.22)) : AnyShapeStyle(Color.clear), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(look.text)
        .disabled(!enabled || feed.isBusy(key))
        .accessibilityLabel(label)
        .accessibilityIdentifier("media-\(key)")
    }

    @ViewBuilder
    private func position(_ media: MediaSnapshot?) -> some View {
        TimelineView(.periodic(from: .now, by: look.eInk ? 5 : 0.25)) { _ in
            let now = MediaFeed.now
            let pos = feed.playhead?.positionMs(at: now) ?? 0
            let duration = Double(media?.durMs ?? 0)
            let shown = scrub ?? pos
            VStack(spacing: 2) {
                if let media, media.hasLength {
                    Slider(value: Binding(get: { shown }, set: { scrub = $0 }), in: 0...max(1, duration)) { began in
                        if began {
                            scrubTrack = media.trackKey
                            scrub = scrub ?? pos
                        } else {
                            commitScrub()
                        }
                    }
                    .disabled(!media.seekable)
                    .tint(look.accentColor)
                    .accessibilityLabel("Position")
                    .accessibilityValue(MediaTime.text(ms: shown))
                    .accessibilityIdentifier("media-position")
                } else {
                    Capsule().fill(Color(.tertiarySystemFill))
                        .overlay(alignment: .leading) {
                            if media?.isLive == true && media?.playing == true {
                                Capsule().fill(look.accentColor)
                            }
                        }
                        .frame(height: 4)
                        .padding(.vertical, 10)
                }
                HStack {
                    Text(MediaTime.text(ms: media?.hasLength == true || media?.isLive == true ? shown : 0))
                        .accessibilityIdentifier("media-elapsed")
                    Spacer()
                    if scrub != nil {
                        Text("Seek to \(MediaTime.text(ms: shown))").foregroundStyle(look.accentColor)
                        Spacer()
                    }
                    Text(media?.isLive == true ? (media?.playing == true ? "LIVE" : "0:00")
                         : media?.hasLength == true ? MediaTime.text(ms: duration) : "")
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .onChange(of: media?.trackKey) { _, key in
            if scrub != nil, key != scrubTrack { scrub = nil } // the song changed under the finger
        }
    }

    private func commitScrub() {
        guard let value = scrub else { return }
        scrub = nil
        guard let media = feed.media, media.seekable, media.trackKey == scrubTrack else { return }
        let ms = MediaTime.seekTarget(fraction: value / Double(media.durMs), durationMs: media.durMs)
        Task { await feed.send(.seek(ms: ms), key: "seek") }
    }

    @ViewBuilder
    private func volumeRow() -> some View {
        let level = feed.level(perApp: options.perApp)
        let usable = level?.canControl == true
        HStack(spacing: 8) {
            Button {
                Task { await feed.send(.volume(.mute, perApp: options.perApp), key: "mute") }
            } label: {
                Image(systemName: level?.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(level?.muted == true ? Color.red : look.text)
            .disabled(!usable || feed.isBusy("mute"))
            .accessibilityLabel(level?.muted == true ? "Unmute" : "Mute")
            .accessibilityIdentifier("media-mute")
            Slider(value: Binding(get: { volumeDrag ?? Double(level?.volume ?? 0) }, set: { volumeDrag = $0 }),
                   in: 0...100, step: 1) { began in
                guard !began, let value = volumeDrag else { return }
                let track = feed.media?.app
                Task {
                    // bound to the player shown when it moved: a level for Chrome must not reach Spotify
                    if !options.perApp || feed.media?.app == track {
                        await feed.send(.setVolume(level: Int(value.rounded()), perApp: options.perApp), key: "volume")
                    }
                    volumeDrag = nil
                }
            }
            .disabled(!usable || feed.isBusy("volume"))
            .tint(look.accentColor)
            .accessibilityLabel(options.perApp ? "App volume" : "Volume")
            .accessibilityIdentifier("media-volume")
            Text(level.map { String(Int((volumeDrag ?? Double($0.volume)).rounded())) } ?? "n/a")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 26, alignment: .trailing)
        }
        .opacity(usable ? 1 : 0.5)
    }
}

private extension View {
    /// A sideways swipe that switches players instead of turning the page, only while there are players to switch.
    @ViewBuilder
    func playerSwipe(enabled: Bool, offset: Binding<CGFloat>, step: @escaping (Int) -> Void) -> some View {
        if enabled {
            highPriorityGesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        if abs(value.translation.width) > abs(value.translation.height) {
                            offset.wrappedValue = value.translation.width
                        }
                    }
                    .onEnded { value in
                        if let s = MediaRules.swipeStep(dx: value.translation.width, dy: value.translation.height) {
                            step(s)
                        } else {
                            withAnimation(.spring(duration: 0.22)) { offset.wrappedValue = 0 }
                        }
                    }
            )
        } else {
            self
        }
    }
}
