import DeskPanelKit
import SwiftUI
import UIKit

/// The pictures one host's panel draws behind its pages (DS-15): the wallpaper, a page's own picture with its crop,
/// or the Photo frame's pictures changing every minute. Loaded over that host's pinned connection and kept in memory
/// by path (a revision in the path makes a new picture a new path). A picture that fails is tried again later,
/// 5 s first and doubling up to 5 minutes, for as long as it is wanted.
@MainActor
@Observable
final class PanelBackdropModel {
    let connection: HostConnection
    private(set) var images: [String: UIImage] = [:]
    /// The photo shown for each page with rotating photos.
    private(set) var photoShown: [String: UIImage] = [:]

    @ObservationIgnored private var loading: Set<String> = []
    @ObservationIgnored private var failures: [String: (count: Int, retryAt: Date)] = [:]
    @ObservationIgnored private var rotations: [String: PhotoRotation] = [:]

    init(connection: HostConnection) {
        self.connection = connection
    }

    /// The picture at `path`, loading it when it is not there yet.
    func image(_ path: String) -> UIImage? {
        if let image = images[path] { return image }
        load(path)
        return nil
    }

    private func load(_ path: String) {
        guard !loading.contains(path) else { return }
        if let failure = failures[path], failure.retryAt > Date() { return }
        loading.insert(path)
        Task { [weak self] in
            let data = try? await self?.connection.read(path)
            guard let self else { return }
            self.loading.remove(path)
            if let data, let image = UIImage(data: data) {
                self.failures[path] = nil
                // Keep only what is wanted: the current pictures replace older revisions.
                if self.images.count > 12 { self.images.removeAll() }
                self.images[path] = image
            } else {
                let count = (self.failures[path]?.count ?? 0) + 1
                self.failures[path] = (count, Date().addingTimeInterval(PictureRetry.delay(afterFailures: count)))
            }
        }
    }

    /// Runs the photo rotation of the page shown and asks again for a wanted picture whose retry time has come,
    /// about once a second.
    func tick(pageID: String?, look: PanelLook, settings: DisplaySettings, nightOn: Bool, at now: Date) {
        if let path = settings.wallpaperPath { _ = image(path) }
        if let pageID, case let .picture(revision)? = look.pagePhotos[pageID]?.source {
            _ = image(DisplaySettings.pagePicturePath(pageID: pageID, revision: revision))
        }
        for (id, bg) in look.pagePhotos where bg.source == .photos {
            var rotation = rotations[id] ?? PhotoRotation()
            let action = rotation.next(visible: id == pageID && !nightOn, at: now)
            rotations[id] = rotation
            switch action {
            case .none: break
            case .loadList: loadList(page: id)
            case let .loadPicture(photo): loadPhoto(photo, page: id)
            }
        }
    }

    private func loadList(page: String) {
        Task { [weak self] in
            let data = try? await self?.connection.read("/api/photos")
            guard let self else { return }
            let list = data.flatMap { try? PhotoList(data: $0) }
            self.rotations[page]?.listLoaded(list, at: Date())
        }
    }

    private func loadPhoto(_ id: String, page: String) {
        Task { [weak self] in
            let data = try? await self?.connection.read(DisplaySettings.photoPath(id: id))
            guard let self else { return }
            let image = data.flatMap(UIImage.init(data:))
            if let image { self.photoShown[page] = image }
            self.rotations[page]?.pictureLoaded(ok: image != nil, at: Date())
        }
    }
}

/// The backdrop of the page shown: its photo background, else the wallpaper, else the theme's background.
struct PanelBackdropView: View {
    let model: PanelBackdropModel
    let look: PanelLook
    let settings: DisplaySettings
    let pageID: String?

    var body: some View {
        ZStack {
            look.background
            // The wallpaper stays under a page's own picture or photos, so it shows while they load or fail.
            if let path = settings.wallpaperPath {
                picture(model.image(path), bg: PagePhotoBackground(source: .photos, look: settings.wallpaper))
            }
            if let pageID, let bg = look.pagePhotos[pageID] {
                switch bg.source {
                case let .picture(revision):
                    picture(model.image(DisplaySettings.pagePicturePath(pageID: pageID, revision: revision)), bg: bg)
                case .photos:
                    picture(model.photoShown[pageID], bg: bg)
                        .animation(look.eInk ? nil : .easeInOut(duration: 1), value: model.photoShown[pageID])
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func picture(_ image: UIImage?, bg: PagePhotoBackground) -> some View {
        if let image {
            GeometryReader { proxy in
                CroppedPicture(image: image, size: proxy.size, cropX: bg.cropX, cropY: bg.cropY, zoom: bg.zoom)
                    .blur(radius: bg.look.blur)
                    .overlay(Color.black.opacity(bg.look.dim))
            }
            .transition(.opacity)
            .id(ObjectIdentifier(image))
        }
    }
}

/// A picture filling `size`: scaled to cover it times `zoom`, with `cropX`/`cropY` choosing which part shows
/// (0 = the left or top edge, 1 = the right or bottom edge).
private struct CroppedPicture: View {
    let image: UIImage
    let size: CGSize
    let cropX: Double
    let cropY: Double
    let zoom: Double

    var body: some View {
        let w = max(1, image.size.width), h = max(1, image.size.height)
        let scale = max(size.width / w, size.height / h) * zoom
        let drawn = CGSize(width: w * scale, height: h * scale)
        let x = -(drawn.width - size.width) * cropX
        let y = -(drawn.height - size.height) * cropY
        Image(uiImage: image)
            .resizable()
            .frame(width: drawn.width, height: drawn.height)
            .offset(x: x, y: y)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
    }
}
