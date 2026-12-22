import DeskPanelKit
import SwiftUI
import UIKit

/// Camera (`camera`): frames of the IP camera (or the computer's screen) this widget picked, at the camera's rate,
/// through the computer. Asks only while the widget is on screen, not covered by the night screen, and the app is in
/// front; a state answer clears the picture and says why.
struct CameraWidget: View {
    let context: WidgetContext
    @State private var image: UIImage?
    /// The shown frame came from a `screen=1` request.
    @State private var imageIsScreen = false
    @State private var answer: CameraAnswer?
    @State private var onScreen = false
    @Environment(\.scenePhase) private var scenePhase
    /// The night screen covers the panel: a page under it still counts as on screen, so the camera stops here.
    @Environment(\.panelCovered) private var covered

    private var options: CameraOptions { CameraOptions(context.options) }

    var body: some View {
        ZStack {
            Color.black.opacity(image == nil ? 0 : 1)
            if let image {
                Color.clear
                    .overlay { Image(uiImage: image).resizable().aspectRatio(contentMode: options.fill ? .fill : .fit) }
                    .clipped()
            } else if let message = answer?.message ?? (options.camera == nil ? CameraAnswer.state("pick").message : nil) {
                WidgetMessage(text: message, symbol: "video.slash")
            } else {
                ProgressView()
            }
            VStack {
                HStack {
                    if image != nil, imageIsScreen {
                        Label("Screen", systemImage: "record.circle").font(.caption2.weight(.bold))
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Capsule().fill(.red.opacity(0.85))).foregroundStyle(.white)
                    }
                    Spacer()
                }
                Spacer()
                if let caption = options.caption, image != nil {
                    Text(caption).font(.caption.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(.black.opacity(0.5)))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onScreenChange { onScreen = $0 }
        .task(id: "\(onScreen)|\(covered)|\(scenePhase == .active)|\(options.camera ?? "")") { await run() }
        .accessibilityIdentifier("camera-\(context.widget.id)")
    }

    private func run() async {
        guard onScreen, !covered, scenePhase == .active, options.camera != nil else {
            image = nil
            return
        }
        let connection = context.connection
        while !Task.isCancelled {
            let source = options.source(config: context.session.config?.config)
            let fps = source?.fps ?? 5
            let started = Date()
            let screen = source?.screen == true
            let path = CameraOptions.path(widget: context.key, fresh: image == nil, screen: screen)
            let next: CameraAnswer
            do {
                let (status, body) = try await connection.serviceRead(path, timeout: 8)
                next = CameraAnswer(status: status, body: body)
            } catch is CancellationError {
                return
            } catch {
                next = .offline
            }
            guard !Task.isCancelled else { return }
            switch next {
            case let .frame(data):
                if let picture = UIImage(data: data) {
                    image = picture
                    imageIsScreen = screen
                }
            case .same:
                break
            default:
                image = nil
            }
            answer = next
            let wait = max(0, next.delay(fps: fps) - Date().timeIntervalSince(started))
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }
}

/// Photo frame (`photos`): pictures from the computer's photo folder or Immich album, one every `interval`
/// seconds, shuffled unless the widget says otherwise, with the file name when `filename` is on. Runs only while
/// on screen and the app is in front.
struct PhotoFrameWidget: View {
    let context: WidgetContext
    @State private var image: UIImage?
    @State private var name: String?
    @State private var message: String?
    @State private var onScreen = false
    @Environment(\.scenePhase) private var scenePhase

    private var options: PhotoFrameOptions { PhotoFrameOptions(context.options) }

    var body: some View {
        ZStack {
            if let image {
                Color.clear
                    .overlay { Image(uiImage: image).resizable().aspectRatio(contentMode: options.fill ? .fill : .fit) }
                    .clipped()
                    .transition(.opacity)
                    .id(image)
            } else if let message {
                WidgetMessage(text: message, symbol: "photo.on.rectangle")
            } else {
                ProgressView()
            }
            if let name, image != nil {
                VStack {
                    Spacer()
                    Text(name).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(.black.opacity(0.5)))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .animation(.easeInOut(duration: 0.8), value: image)
        .onScreenChange { onScreen = $0 }
        .task(id: "\(onScreen)|\(scenePhase == .active)|\(options.interval)|\(options.shuffle)|\(options.filename)") { await run() }
        .accessibilityIdentifier("photos-\(context.widget.id)")
    }

    private func run() async {
        let options = options
        if !options.filename { name = nil }
        guard onScreen, scenePhase == .active else { return }
        let client = ServiceClient(host: context.connection)
        var order = PhotoFrameOrder(shuffle: options.shuffle)
        var rng = SystemRandomNumberGenerator()
        var listAt: Date?
        var listDue = Date.distantPast
        while !Task.isCancelled {
            if Date() >= listDue {
                do {
                    let list = try await client.read(PhotoFrameList.path, as: PhotoFrameList.self)
                    guard !Task.isCancelled else { return }
                    order.update(list.ids, using: &rng)
                    if list.ids.isEmpty {
                        message = list.message
                        image = nil
                    }
                    listAt = Date()
                    listDue = Date().addingTimeInterval(list.scanning || list.ids.isEmpty
                                                        ? PhotoFrameOrder.listRetry : PhotoFrameOrder.listLifetime)
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    if listAt == nil { message = (error as? ServiceError)?.message }
                    listDue = Date().addingTimeInterval(PhotoFrameOrder.listRetry)
                }
            }
            guard !Task.isCancelled else { return }
            var wait = options.interval
            if let id = order.next(using: &rng) {
                if let data = await client.image(PhotoFrameList.picturePath(id)), let picture = UIImage(data: data) {
                    var caption: String?
                    if options.filename { caption = await Self.caption(client, id, key: context.key) }
                    guard !Task.isCancelled else { return }
                    image = picture
                    message = nil
                    name = caption
                } else {
                    wait = PhotoFrameOrder.pictureRetry
                }
            } else {
                wait = min(wait, max(1, listDue.timeIntervalSinceNow))
            }
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }

    private static func caption(_ client: ServiceClient, _ id: String, key: WidgetKey) async -> String? {
        struct Name: Decodable { let name: String? }
        return (try? await client.read(PhotoFrameList.namePath(id, widget: key), as: Name.self))?.name
    }
}
