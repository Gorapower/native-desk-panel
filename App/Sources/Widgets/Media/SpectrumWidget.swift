import DeskPanelKit
import SwiftUI

/// Spectrum bars (`spectrum`): a live analyzer of the sound the computer plays. While the widget is on screen it asks
/// the agent to keep its analyzer running (`GET /api/spectrum` every 2 s); the bands arrive as `spectrum` stream
/// frames, or from those reads (every 0.1 s) while the stream is down. Only band levels leave the computer. The agent
/// says when it cannot capture (macOS; Linux without its levels switch) and the widget says so.
struct SpectrumWidget: View {
    let context: WidgetContext
    @State private var meter: SpectrumMeter
    @State private var lastFrame: TimeInterval = 0
    @State private var lastStep: TimeInterval = 0
    @State private var answer: SpectrumAnswer?
    @State private var art = AlbumArt()
    @Environment(\.panelLook) private var look

    init(context: WidgetContext) {
        self.context = context
        let options = SpectrumOptions(context.options)
        _meter = State(initialValue: SpectrumMeter(bars: options.bars, fall: options.falloff.rate))
    }

    private var options: SpectrumOptions { SpectrumOptions(context.options) }

    /// Nothing moves and no frames come: the drawing clock stops until the next frame.
    private var settled: Bool {
        meter.levels.allSatisfy { $0 <= 0.1 } && meter.peaks.allSatisfy { $0 <= 0.5 } && lastStep - lastFrame > 1
    }

    var body: some View {
        let options = self.options
        VStack(alignment: .leading, spacing: 6) {
            if let title = options.title { WidgetHeader(title: title, symbol: "waveform", tint: look.accentColor) }
            ZStack {
                TimelineView(.animation(minimumInterval: look.eInk ? 1 : 1.0 / 30, paused: settled)) { timeline in
                    let now = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { canvas, size in
                        draw(in: &canvas, size: size, options: options)
                    }
                    .onChange(of: now) { _, _ in advance() }
                }
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    if MediaFeed.now - lastFrame > 3 {
                        ViewThatFits(in: .vertical) {
                            Text(answer?.waitingNote ?? L("Waiting for sound…")).multilineTextAlignment(.center)
                            Image(systemName: "waveform.slash") // a one-row card
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("spectrum-note")
                    }
                }
            }
        }
        .widgetInsets()
        .onChange(of: context.session.spectrumAt) { _, _ in
            // every frame counts, also one with the same bands as the one before (a steady tone)
            if let bands = context.session.spectrum { frame(bands) }
        }
        .onAppear {
            if let at = context.session.spectrumAt, Date().timeIntervalSince(at) < MediaPolling.spectrumStale,
               let bands = context.session.spectrum { frame(bands) }
        }
        .task(id: options.style == .album ? (context.session.state?.playback.media?.artId ?? 0) : -1) {
            guard options.style == .album else { return }
            await art.load(id: context.session.state?.playback.media?.artId ?? 0, from: context.connection)
        }
        .mediaPolling(id: "spectrum|" + context.key.description) { await keepAlive() }
        .accessibilityElement()
        .accessibilityLabel("Spectrum bars")
        .accessibilityIdentifier("spectrum-widget")
    }

    /// Keeps the analyzer running; without the stream, the bands come from this read.
    private func keepAlive() async -> TimeInterval? {
        let streaming = context.connection.isStreaming(at: Date())
        if let read = try? await context.connection.wantSpectrum() {
            answer = read
            if !streaming, let bands = read.bands { frame(bands) }
        }
        return streaming ? MediaPolling.spectrumKeepAlive : MediaPolling.spectrumPoll
    }

    private func frame(_ bands: [Double]) {
        meter.setBands(bands)
        lastFrame = MediaFeed.now
        if look.eInk { meter.snap() }
    }

    private func advance() {
        let now = MediaFeed.now
        if now - lastFrame > MediaPolling.spectrumStale { meter.silence() }
        if look.eInk {
            meter.snap()
        } else {
            meter.step(dt: lastStep == 0 ? 0 : now - lastStep, now: now)
        }
        lastStep = now
    }

    private func draw(in canvas: inout GraphicsContext, size: CGSize, options: SpectrumOptions) {
        let bars = meter.levels.count
        guard bars > 0, size.width > 0, size.height > 0 else { return }
        let stops = SpectrumPalette.stops(options.style, single: options.color, album: art.color ?? look.accent)
        let gap = max(1, (size.width / CGFloat(bars) * 0.18).rounded())
        let width = (size.width - gap * CGFloat(bars - 1)) / CGFloat(bars)
        let segHeight = max(2, (size.height / 34).rounded())
        let segGap = max(1, (segHeight * 0.35).rounded())
        let segments = options.segments ? max(4, Int((size.height + segGap) / (segHeight + segGap))) : 0
        // Rounded like the bars of a system chart; a segment only a little.
        let radius = min(width / 2, options.segments ? 1.5 : 4)
        func bar(_ rect: CGRect) -> Path { Path(roundedRect: rect, cornerRadius: min(radius, rect.height / 2), style: .continuous) }
        let capColor = options.style == .single ? Color(options.color) : look.text.opacity(0.85)
        for i in 0..<bars {
            let x = CGFloat(i) * (width + gap)
            let level = meter.levels[i] / 100
            if options.segments {
                let lit = Int((level * Double(segments)).rounded())
                for s in 0..<segments {
                    let y = size.height - CGFloat(s + 1) * segHeight - CGFloat(s) * segGap
                    let color = Color(SpectrumPalette.color(stops, at: (Double(s) + 0.5) / Double(segments)))
                    canvas.fill(bar(CGRect(x: x, y: y, width: width, height: segHeight)),
                                with: .color(color.opacity(s < lit ? 1 : 0.08)))
                }
            } else if level > 0 {
                let h = size.height * level
                let gradient = Gradient(stops: stops.map { .init(color: Color($0.1), location: $0.0) })
                canvas.fill(bar(CGRect(x: x, y: size.height - h, width: width, height: h)),
                            with: .linearGradient(gradient, startPoint: CGPoint(x: 0, y: size.height), endPoint: .zero))
            }
            if options.peaks, meter.peaks[i] > 0.5 {
                if options.segments {
                    let s = min(segments - 1, Int((meter.peaks[i] / 100 * Double(segments)).rounded()))
                    let y = size.height - CGFloat(s + 1) * segHeight - CGFloat(s) * segGap
                    canvas.fill(bar(CGRect(x: x, y: y, width: width, height: segHeight)), with: .color(capColor))
                } else {
                    let cap = max(2, (size.height / 60).rounded())
                    let y = max(0, size.height - size.height * meter.peaks[i] / 100 - cap)
                    canvas.fill(bar(CGRect(x: x, y: y, width: width, height: cap)), with: .color(capColor))
                }
            }
        }
    }
}
