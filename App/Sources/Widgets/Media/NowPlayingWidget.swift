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
    /// The player shown when the volume drag began: a level meant for it must not reach another.
    @State private var volumePlayer: String?
    @State private var swipe: CGFloat = 0
    @State private var switching = false
    /// Moves the position on: every 0.25 s (5 s with e-ink).
    @State private var clock = MediaFeed.now
    private static let ticker = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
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
        .onChange(of: feed.media?.trackKey) { _, key in
            // the song changed under the finger (also when the bar is gone: a live stream, nothing playing)
            if scrub != nil, key != scrubTrack { scrub = nil }
        }
        .task(id: feed.media?.artId ?? 0) { await art.load(id: feed.media?.artId ?? 0, from: context.connection) }
        .mediaPolling(id: "media|" + context.key.description) { await feed.poll() }
        .onReceive(Self.ticker) { _ in
            let now = MediaFeed.now
            if !look.eInk || now - clock >= 5 { clock = now }
        }
        .animation(.easeOut(duration: 0.2), value: feed.status)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("media-widget")
    }

    @ViewBuilder
    private func content(size: CGSize, wide: Bool, compact: Bool) -> some View {
        let media = feed.media
        if compact {
            // a short tile (the stock 4×2 minimum): a small cover, the title, and one row of buttons and volume
            HStack(spacing: 10) {
                if size.width > 260 { cover(media).frame(width: size.height - 20) }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(media.map { $0.title.isEmpty ? L("Unknown track") : $0.title } ?? L("Nothing playing"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(look.text)
                            .lineLimit(1)
                            .accessibilityIdentifier("media-title")
                        if let media, MediaRules.canSwitchPlayers(media, perApp: options.perApp) {
                            Button { Task { await select(1) } } label: {
                                Text(MediaRules.playerCounter(media)).font(.caption2.monospacedDigit().weight(.semibold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(look.accentColor)
                            .disabled(switching)
                            .accessibilityLabel(L("Next player, \(MediaRules.playerCounter(media))"))
                        }
                    }
                    if let media, media.hasLength {
                        position(media, compact: true) // the same scrubber: one seek on release
                    }
                    Spacer(minLength: 0)
                    controls(media, compact: true)
                }
            }
        } else if wide {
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
                Text(media.map { $0.app.isEmpty ? L("Media") : $0.app } ?? L("Media"))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                if let media, MediaRules.canSwitchPlayers(media, perApp: options.perApp) {
                    Button {
                        Task { await select(1) }
                    } label: {
                        Text(verbatim: "‹ \(MediaRules.playerCounter(media)) ›").font(.caption.monospacedDigit().weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .disabled(switching)
                    .accessibilityLabel(L("Next player, \(MediaRules.playerCounter(media))"))
                    .accessibilityIdentifier("media-players")
                }
            }
            .foregroundStyle(look.accentColor)
            Text(media.map { $0.title.isEmpty ? L("Unknown track") : $0.title } ?? L("Nothing playing"))
                .font(.headline)
                .foregroundStyle(look.text)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("media-title")
            Text(media.map { $0.subtitle.isEmpty ? "—" : $0.subtitle } ?? L("Press play to resume"))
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
            if !compact { position(media) }
            if compact {
                // a short tile (the stock 4×2 minimum): the buttons and the volume share one row
                HStack(spacing: 8) {
                    transportButtons(media, small: true)
                    volumeRow(showValue: false)
                }
            } else {
                HStack(spacing: 18) { transportButtons(media, small: false) }
                    .frame(maxWidth: .infinity)
                volumeRow()
            }
            MediaStatusLine(feed: feed)
        }
    }

    @ViewBuilder
    private func transportButtons(_ media: MediaSnapshot?, small: Bool) -> some View {
        transport("prev", .previous, symbol: "backward.fill", label: L("Previous track"), enabled: media != nil, small: small)
        transport("playpause", .playPause, symbol: media?.playing == true ? "pause.fill" : "play.fill",
                  label: media?.playing == true ? L("Pause") : L("Play"), enabled: true, prominent: true, small: small)
        transport("next", .next, symbol: "forward.fill", label: L("Next track"), enabled: media != nil, small: small)
    }

    private func transport(_ key: String, _ command: MediaCommand, symbol: String, label: String, enabled: Bool,
                           prominent: Bool = false, small: Bool = false) -> some View {
        Button {
            Task { await feed.send(command, key: key) }
        } label: {
            Image(systemName: symbol)
                .font(small ? .body : prominent ? .title : .title3)
                .frame(width: small ? 32 : prominent ? 52 : 40, height: small ? 32 : prominent ? 52 : 40)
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
    private func position(_ media: MediaSnapshot?, compact: Bool = false) -> some View {
        // driven by `clock` rather than a TimelineView: a TimelineView rebuilds the slider on every tick, which ends a
        // drag before it can seek
        Group {
            let now = clock
            let pos = feed.playhead?.positionMs(at: now) ?? 0
            let duration = Double(media?.durMs ?? 0)
            let shown = scrub ?? pos
            VStack(spacing: 2) {
                if let media, media.hasLength {
                    Slider(value: Binding(get: { shown }, set: { scrub = $0 }), in: 0...max(1000, duration), step: 1000) { began in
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
                if compact {
                    if scrub != nil {
                        Text(L("Seek to \(MediaTime.text(ms: shown))"))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(look.accentColor)
                    }
                } else {
                HStack {
                    Text(MediaTime.text(ms: media?.hasLength == true || media?.isLive == true ? shown : 0))
                        .accessibilityIdentifier("media-elapsed")
                    Spacer()
                    if scrub != nil {
                        Text(L("Seek to \(MediaTime.text(ms: shown))")).foregroundStyle(look.accentColor)
                        Spacer()
                    }
                    Text(media?.isLive == true ? (media?.playing == true ? L("LIVE") : "0:00")
                         : media?.hasLength == true ? MediaTime.text(ms: duration) : "")
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                }
            }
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
    private func volumeRow(showValue: Bool = true) -> some View {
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
            .accessibilityLabel(level?.muted == true ? L("Unmute") : L("Mute"))
            .accessibilityIdentifier("media-mute")
            Slider(value: Binding(get: { volumeDrag ?? Double(level?.volume ?? 0) }, set: { volumeDrag = $0 }),
                   in: 0...100, step: 1) { began in
                if began { volumePlayer = feed.media?.app; return }
                guard let value = volumeDrag else { return }
                let track = volumePlayer
                Task {
                    // bound to the player shown when the drag began: a level for Chrome must not reach Spotify
                    if !options.perApp || feed.media?.app == track {
                        await feed.send(.setVolume(level: Int(value.rounded()), perApp: options.perApp), key: "volume")
                    }
                    volumeDrag = nil
                }
            }
            .disabled(!usable || feed.isBusy("volume"))
            .tint(look.accentColor)
            .accessibilityLabel(options.perApp ? L("App volume") : L("Volume"))
            .accessibilityIdentifier("media-volume")
            if showValue {
                Text(level.map { String(Int((volumeDrag ?? Double($0.volume)).rounded())) } ?? L("n/a"))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 26, alignment: .trailing)
            }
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
