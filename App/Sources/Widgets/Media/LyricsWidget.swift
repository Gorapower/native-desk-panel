import DeskPanelKit
import SwiftUI

/// Synced lyrics (`lyrics`): the words of the song playing on the computer, the line being sung lit and kept in the
/// middle. The agent looks them up (LRCLIB) once per song, only for a widget whose own lookup option is on. A tap on a
/// line plays the song from there when the player can seek. Plain lyrics, or timed ones without a position, show as
/// a page with a note.
struct LyricsWidget: View {
    let context: WidgetContext
    @State private var feed: MediaFeed
    @State private var answer: LyricsAnswer?
    @State private var answeredKey = ""
    @State private var retryAt: TimeInterval = 0
    @State private var generation = 0
    @Environment(\.panelLook) private var look

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: MediaFeed(connection: context.connection))
    }

    private var options: LyricsOptions { LyricsOptions(context.options) }
    private var trackKey: String { feed.media?.lyricsKey ?? "" }

    var body: some View {
        let display = LyricsDisplay.make(hasTrack: !trackKey.isEmpty, answer: answeredKey == trackKey ? answer : nil,
                                         hasPosition: feed.media?.hasLength == true, showPlain: options.plain)
        VStack(alignment: .leading, spacing: 6) {
            MediaTitle(text: options.title ?? L("Lyrics"), symbol: "quote.bubble")
            switch display {
            case let .timed(lines):
                TimedLyrics(lines: lines, feed: feed, offset: options.offset(for: feed.media?.app ?? ""), look: look)
            case let .page(words, _):
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(words.enumerated()), id: \.offset) { _, line in
                            Text(line.isEmpty ? " " : line).font(.body).foregroundStyle(look.text)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let note = display.message {
                    Text(note).font(.caption2).foregroundStyle(.secondary).accessibilityIdentifier("lyrics-note")
                }
            default:
                MediaNote(text: display.message ?? "", symbol: display == .loading ? nil : "music.note.list")
                    .accessibilityIdentifier("lyrics-note")
            }
            HStack {
                MediaStatusLine(feed: feed)
                Spacer()
                Text("LRCLIB").font(.caption2.weight(.medium)).foregroundStyle(.tertiary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: context.session.state?.playback.media) { _, reading in feed.take(reading) }
        .mediaPolling(id: "lyrics|" + context.key.description) {
            let next = await feed.poll()
            // a failed lookup is asked again after a while
            if !trackKey.isEmpty, answeredKey == trackKey, answer?.status == "error", MediaFeed.now > retryAt {
                await fetch(trackKey)
            }
            return next
        }
        .task(id: "\(trackKey)|\(options.lookup)") { await fetch(trackKey) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lyrics-widget")
    }

    private func fetch(_ key: String) async {
        generation += 1
        let mine = generation
        guard !key.isEmpty else { answer = nil; answeredKey = ""; return }
        guard options.lookup else {
            answer = LyricsAnswer(status: "off")
            answeredKey = key
            return
        }
        let result: LyricsAnswer
        do {
            result = try await context.connection.lyrics(page: context.page.id, widget: context.widget.id)
        } catch {
            result = .error
        }
        // only the newest request counts, and only for the song it was asked for
        guard mine == generation, key == trackKey else { return }
        answer = result
        answeredKey = key
        if result.status == "error" { retryAt = MediaFeed.now + LyricsDisplay.retryAfter }
    }
}

/// Timed lines that follow the position: the lit line is kept in the middle; a tap seeks there.
private struct TimedLyrics: View {
    let lines: [LyricLine]
    let feed: MediaFeed
    let offset: Int64
    let look: PanelLook
    @State private var lit: Int?

    private var canSeek: Bool { feed.media?.seekable == true }

    var body: some View {
        GeometryReader { box in
        let small = box.size.height < 110 // a short tile (the stock 3×2 minimum): smaller lines
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        row(index, line, small: small)
                    }
                }
                .padding(.vertical, small ? 24 : 60)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.15),
                                         .init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .onAppear { follow(proxy, animated: false) }
            .onChange(of: lit) { _, _ in follow(proxy, animated: !look.eInk) }
            .background {
                TimelineView(.periodic(from: .now, by: look.eInk ? 5 : 0.2)) { timeline in
                    Color.clear.onChange(of: timeline.date) { _, _ in update() }
                }
            }
            .onChange(of: feed.playhead) { _, _ in update() }
        }
        }
    }

    private func row(_ index: Int, _ line: LyricLine, small: Bool) -> some View {
        let state = index == lit ? 0 : (lit.map { index < $0 } ?? false) ? -1 : 1
        return Group {
            if line.text.isEmpty {
                Image(systemName: "music.note").font(small ? .callout : .title3)
            } else {
                Text(line.text).font(small ? (state == 0 ? .callout.weight(.bold) : .callout) : (state == 0 ? .title3.weight(.bold) : .title3))
            }
        }
        .foregroundStyle(state == 0 ? AnyShapeStyle(look.accentColor) : AnyShapeStyle(look.text.opacity(state < 0 ? 0.35 : 0.6)))
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .id(index)
        .onTapGesture { seek(to: line) }
        .accessibilityAddTraits(canSeek && !line.text.isEmpty ? .isButton : [])
        .accessibilityAddTraits(state == 0 ? .isSelected : [])
        .accessibilityIdentifier(state == 0 ? "lyrics-line-now" : "lyrics-line-\(index)")
    }

    private func update() {
        guard let head = feed.playhead else { return }
        let index = LRC.index(lines, at: head.positionMs(at: MediaFeed.now) + Double(offset))
        if index != lit { lit = index }
    }

    private func follow(_ proxy: ScrollViewProxy, animated: Bool) {
        update()
        let target = max(0, lit ?? 0)
        if animated {
            withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(target, anchor: .center) }
        } else {
            proxy.scrollTo(target, anchor: .center)
        }
    }

    private func seek(to line: LyricLine) {
        guard canSeek, let media = feed.media else { return }
        let ms = LyricsDisplay.seekTarget(line, offset: offset, durationMs: media.durMs)
        Task { await feed.send(.seek(ms: ms), key: "seek") }
    }
}

