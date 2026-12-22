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
    @Environment(\.widgetSpace) private var space

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: MediaFeed(connection: context.connection))
    }

    private var options: MediaOptions { MediaOptions(context.options) }

    var body: some View {
        content
            .widgetInsets()
            .background {
                // The cover's color, flat over the card.
                if let tint = art.color, look.artTint, feed.media != nil { Color(tint).opacity(0.2) }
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

    /// The cover beside everything else in a wide card, above it in a tall one.
    @ViewBuilder
    private var content: some View {
        let media = feed.media
        if space.isWide {
            let height = space.size.height - space.insets.top - space.insets.bottom
            HStack(spacing: space.isCompact ? 10 : 16) {
                if space.size.width >= 250 {
                    cover(media).frame(width: min(height, space.size.width * 0.38))
                }
                song(media, showsCover: false)
            }
        } else {
            song(media, showsCover: true)
        }
    }

    /// Everything the card has room for: the first of these that fits, so nothing is cut off at its bottom edge.
    private func song(_ media: MediaSnapshot?, showsCover: Bool) -> some View {
        ViewThatFits(in: .vertical) {
            if showsCover {
                VStack(spacing: 12) {
                    cover(media).frame(maxWidth: .infinity, minHeight: 150, idealHeight: 150, maxHeight: .infinity)
                    info(media)
                    position(media, times: .below)
                    transportRow(media)
                    volumeRow(showsValue: true)
                }
                VStack(spacing: 0) {
                    HStack(spacing: 14) {
                        cover(media).frame(minHeight: 72, idealHeight: 72, maxHeight: min(120, space.size.width * 0.4))
                        info(media)
                    }
                    Spacer(minLength: 8)
                    position(media, times: .below)
                    transportRow(media)
                    Spacer(minLength: 4)
                    volumeRow(showsValue: true)
                }
            }
            VStack(spacing: 0) {
                info(media)
                Spacer(minLength: 8)
                position(media, times: .below)
                transportRow(media)
                Spacer(minLength: 4)
                volumeRow(showsValue: true)
            }
            VStack(spacing: 0) {
                info(media)
                Spacer(minLength: 6)
                position(media, times: .beside)
                Spacer(minLength: 4)
                sharedRow(media)
            }
            VStack(spacing: 0) {
                titleLine(media)
                Spacer(minLength: 2)
                position(media, times: .none)
                Spacer(minLength: 2)
                sharedRow(media)
            }
            // The least a card shows: the song, its position and the controls.
            VStack(spacing: 0) {
                titleLine(media)
                position(media, times: .none, height: 18)
                sharedRow(media)
            }
            // Shorter than any size it can be given: the page is halved while a banner is up.
            VStack(spacing: 0) {
                titleLine(media)
                sharedRow(media)
            }
            sharedRow(media)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Song

    private func cover(_ media: MediaSnapshot?) -> some View {
        let shape = RoundedRectangle(cornerRadius: space.isCompact ? 8 : 12, style: .continuous)
        return Color(.tertiarySystemFill)
            .overlay {
                if let image = art.image, media != nil {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: media?.isRadio == true ? "dot.radiowaves.left.and.right" : "music.note")
                        .font(space.isCompact ? .title2 : .largeTitle).foregroundStyle(.secondary)
                }
            }
            .clipShape(shape)
            .aspectRatio(1, contentMode: .fit)
            .offset(x: swipe)
            .opacity(1 - min(0.6, Double(abs(swipe)) / 300))
            .accessibilityHidden(true)
            .playerSwipe(enabled: MediaRules.canSwitchPlayers(media, perApp: options.perApp) && !switching, offset: $swipe) { step in
                Task { await select(step) }
            }
    }

    private func title(_ media: MediaSnapshot?) -> Text {
        Text(media.map { $0.title.isEmpty ? L("Unknown track") : $0.title } ?? L("Nothing playing"))
    }

    /// The player, the song and its artist. A command that failed is told in the artist's place for a moment.
    private func info(_ media: MediaSnapshot?) -> some View {
        VStack(alignment: options.centered ? .center : .leading, spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: media?.isRadio == true ? "dot.radiowaves.left.and.right" : "music.note")
                    .accessibilityHidden(true)
                Text(media.map { $0.app.isEmpty ? L("Media") : $0.app } ?? L("Media")).lineLimit(1)
                playerCounter(media)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            title(media)
                .font(space.isCompact ? .headline : .title3.weight(.semibold))
                .lineLimit(1)
                .accessibilityIdentifier("media-title")
            if feed.status != nil {
                MediaStatusLine(feed: feed).lineLimit(1)
            } else if media?.subtitle.isEmpty != true {
                Text(media?.subtitle ?? L("Press play to resume"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .offset(x: swipe)
        .opacity(1 - min(0.6, Double(abs(swipe)) / 300))
        .frame(maxWidth: .infinity, alignment: options.centered ? .center : .leading)
        .contentShape(Rectangle())
        .playerSwipe(enabled: MediaRules.canSwitchPlayers(media, perApp: options.perApp) && !switching, offset: $swipe) { step in
            Task { await select(step) }
        }
    }

    /// The song on one line, in a card with no room for more.
    private func titleLine(_ media: MediaSnapshot?) -> some View {
        HStack(spacing: 6) {
            title(media).font(.subheadline.weight(.semibold)).lineLimit(1).accessibilityIdentifier("media-title")
            MediaStatusLine(feed: feed).lineLimit(1).layoutPriority(1)
            if !options.centered { Spacer(minLength: 0) }
            playerCounter(media).font(.caption.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
    }

    /// "2 / 3": the next of the computer's players.
    @ViewBuilder
    private func playerCounter(_ media: MediaSnapshot?) -> some View {
        if let media, MediaRules.canSwitchPlayers(media, perApp: options.perApp) {
            Button { Task { await select(1) } } label: {
                HStack(spacing: 3) {
                    Text(MediaRules.playerCounter(media)).monospacedDigit()
                    Image(systemName: "chevron.forward").imageScale(.small)
                }
                .foregroundStyle(look.accentColor)
                .contentShape(Rectangle().inset(by: -12))
            }
            .buttonStyle(.plain)
            .disabled(switching)
            .accessibilityLabel(L("Next player, \(MediaRules.playerCounter(media))"))
            .accessibilityIdentifier("media-players")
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

    private func transportRow(_ media: MediaSnapshot?) -> some View {
        HStack(spacing: 0) { transportButtons(media, small: false) }
            .environment(\.layoutDirection, .leftToRight) // playback runs left to right in every language
            .frame(maxWidth: 300)
            .frame(maxWidth: .infinity)
    }

    /// The buttons and the volume on one row; a narrow card keeps the buttons and mute.
    private func sharedRow(_ media: MediaSnapshot?) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 0) { transportButtons(media, small: true) }
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: 132) // 44 pt each, before the volume takes its room
                .layoutPriority(1)
            volumeRow(showsValue: false)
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
                .font(small ? (prominent ? .title3 : .footnote) : prominent ? .title : .title3)
                .frame(maxWidth: .infinity, minHeight: small ? 28 : 44)
                // A small button still takes a 44 pt touch: into the card's inset below and the gap above.
                .padding(.init(top: small ? 6 : 0, leading: 0, bottom: small ? 10 : 0, trailing: 0))
                .contentShape(Rectangle())
                .padding(.init(top: small ? -6 : 0, leading: 0, bottom: small ? -10 : 0, trailing: 0))
        }
        .buttonStyle(.plain)
        .disabled(!enabled || feed.isBusy(key))
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
        .accessibilityIdentifier("media-\(key)")
    }

    /// Where the elapsed time and the length go: under the bar, at its two ends, or nowhere.
    private enum Times { case below, beside, none }

    // driven by `clock` rather than a TimelineView: a TimelineView rebuilds the slider on every tick, which ends a
    // drag before it can seek
    private func position(_ media: MediaSnapshot?, times: Times, height: CGFloat = 24) -> some View {
        let pos = feed.playhead?.positionMs(at: clock) ?? 0
        let duration = Double(media?.durMs ?? 0)
        let shown = scrub ?? pos
        // A song without a length, or no song, has no times to show.
        let times = media?.hasLength == true || media?.isLive == true ? times : Times.none
        let elapsed = Text(MediaTime.text(ms: media?.hasLength == true || media?.isLive == true ? shown : 0))
        let length = Text(media?.isLive == true ? (media?.playing == true ? L("LIVE") : "0:00")
                          : media?.hasLength == true ? MediaTime.text(ms: duration) : "")
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                if times == .beside { elapsed.accessibilityIdentifier("media-elapsed") }
                bar(media, shown: shown, position: pos, duration: duration).frame(height: height)
                if times == .beside { length }
            }
            if times == .below {
                HStack {
                    elapsed.accessibilityIdentifier("media-elapsed")
                    Spacer()
                    if scrub != nil {
                        Text(L("Seek to \(MediaTime.text(ms: shown))")).foregroundStyle(look.accentColor)
                        Spacer()
                    }
                    length
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .font(.caption.weight(.medium))
        .monospacedDigit()
        .foregroundStyle(times == .beside && scrub != nil ? AnyShapeStyle(look.accentColor) : AnyShapeStyle(.secondary))
    }

    @ViewBuilder
    private func bar(_ media: MediaSnapshot?, shown: Double, position: Double, duration: Double) -> some View {
        if let media, media.hasLength {
            Slider(value: Binding(get: { shown }, set: { scrub = $0 }), in: 0...max(1000, duration), step: 1000) { began in
                if began {
                    scrubTrack = media.trackKey
                    scrub = scrub ?? position
                } else {
                    commitScrub()
                }
            }
            .barSlider()
            .disabled(!media.seekable)
            .tint(.secondary)
            .accessibilityLabel("Position")
            .accessibilityValue(MediaTime.text(ms: shown))
            .accessibilityIdentifier("media-position")
        } else {
            // A live stream has no position: a full bar while it plays.
            MeterBar(fraction: media?.isLive == true && media?.playing == true ? 1 : 0, tint: .secondary)
                .accessibilityHidden(true)
        }
    }

    private func commitScrub() {
        guard let value = scrub else { return }
        scrub = nil
        guard let media = feed.media, media.seekable, media.trackKey == scrubTrack else { return }
        let ms = MediaTime.seekTarget(fraction: value / Double(media.durMs), durationMs: media.durMs)
        Task { await feed.send(.seek(ms: ms), key: "seek") }
    }

    private func volumeRow(showsValue: Bool) -> some View {
        let level = feed.level(perApp: options.perApp)
        let usable = level?.canControl == true
        return HStack(spacing: 8) {
            Button {
                Task { await feed.send(.volume(.mute, perApp: options.perApp), key: "mute") }
            } label: {
                Image(systemName: level?.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.footnote)
                    .foregroundStyle(level?.muted == true ? AnyShapeStyle(look.accentColor) : AnyShapeStyle(.secondary))
                    .frame(width: 24, height: 28)
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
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
            .barSlider()
            .frame(height: 28)
            .disabled(!usable || feed.isBusy("volume"))
            .tint(.secondary)
            .accessibilityLabel(options.perApp ? L("App volume") : L("Volume"))
            .accessibilityIdentifier("media-volume")
            if showsValue {
                Text(level.map { String(Int((volumeDrag ?? Double($0.volume)).rounded())) } ?? L("n/a"))
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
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
