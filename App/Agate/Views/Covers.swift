import AppKit
import ImageIO
import VaultKit

// MARK: Covers

/// Where a card's cover comes from: the view's cover field (a web link, a
/// path, or a file name, see `ImageSource`), or, when that gives
/// none, the item itself when it is an image or a PDF (its first page,
/// see `PDFCover`). Nothing else: a note without an image has no cover.
enum CoverSource {
    @MainActor
    static func url(for item: BaseItem, field: String?, base: SidebarNode, model: AppModel) -> URL? {
        // A locked note keeps its cover in clear, as its properties; the
        // images of a locked base or file are sealed and would be fetched
        // and kept on disk in clear.
        guard !item.isSealedWhole else { return nil }
        if let field, let url = model.imageURL(for: ViewEngine.value(of: item, field: field)?.textValue, in: base.url) {
            return url
        }
        return item.isPicture ? item.url : nil
    }

    /// The same, for a view that gives a cover its room: none for one that
    /// could not be read, or that is on the web while web images are off.
    @MainActor
    static func shown(for item: BaseItem, field: String?, base: SidebarNode, model: AppModel) -> URL? {
        guard let url = url(for: item, field: field, base: base, model: model), !CoverCache.shared.hasFailed(url),
              url.isFileURL || WebImageStore.isEnabled
        else { return nil }
        return url
    }
}

/// Decodes images off the main thread at the size they are drawn and keeps
/// them in memory, so scrolling a large grid stays smooth. Web images are
/// also kept on disk, so covers show at once on the next launch and
/// without a network.
@MainActor
final class CoverCache {
    static let shared = CoverCache()
    /// Up to 64 MB of decoded pixels; the least used go first.
    private let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 64 << 20
        return cache
    }()
    /// Addresses that failed recently, so a broken link is not fetched for
    /// every card that shows it.
    private var failures: [URL: Date] = [:]
    /// Each picture's height for each point of its width, once decoded,
    /// for covers shown whole: kept apart from the pictures, which the
    /// cache lets go, so a card keeps its height.
    private var originalRatios: [URL: Double] = [:]

    /// A picture's height for each point of its width, as an `original`
    /// cover shows it; nil until it is decoded.
    func originalRatio(of url: URL) -> Double? {
        originalRatios[url]
    }

    private func keepRatio(_ image: NSImage, of url: URL) {
        originalRatios[url] = CoverFormat.originalRatio(width: image.size.width, height: image.size.height)
    }

    private func key(_ url: URL, _ maxPixel: Int) -> NSString {
        "\(maxPixel)|\(url.absoluteString)" as NSString
    }

    func cached(_ url: URL, maxPixel: Int = 700) -> NSImage? {
        // A card's picture does for anything smaller, not for a banner.
        cache.object(forKey: key(url, maxPixel)) ?? (maxPixel < 700 ? cache.object(forKey: key(url, 700)) : nil)
    }

    /// A file's image decoded right away at most `maxPixel` wide or high,
    /// for a note whose text lays out with its images in place.
    func imageNow(_ file: URL, maxPixel: Int) -> NSImage? {
        if let image = cache.object(forKey: key(file, maxPixel)) { return image }
        guard let box = ImageBox.decode(file, maxPixel: maxPixel) else { return nil }
        cache.setObject(box.image, forKey: key(file, maxPixel), cost: box.bytes)
        keepRatio(box.image, of: file)
        return box.image
    }

    /// Lets every image go, when the vault locks: the editor keeps the
    /// pictures of the notes it showed here, locked ones among them.
    func removeAll() {
        cache.removeAllObjects()
    }

    /// Whether the image at `url` could not be read a moment ago.
    func hasFailed(_ url: URL) -> Bool {
        failures[url].map { Date().timeIntervalSince($0) < 60 } ?? false
    }

    func load(_ url: URL, maxPixel: Int = 700) async -> NSImage? {
        // Web images are off: not a failure, so they show at once when
        // turned on.
        if !url.isFileURL, !WebImageStore.isEnabled { return nil }
        if let image = cached(url, maxPixel: maxPixel) { return image }
        if let failed = failures[url], Date().timeIntervalSince(failed) < 60 { return nil }
        let box: ImageBox? = await Task.detached(priority: .utility) {
            var file = url
            if !url.isFileURL {
                guard let stored = await WebImageStore.file(for: url) else { return nil }
                file = stored
            }
            return ImageBox.decode(file, maxPixel: maxPixel)
        }.value
        if let box {
            cache.setObject(box.image, forKey: key(url, maxPixel), cost: box.bytes)
            keepRatio(box.image, of: url)
        } else {
            failures[url] = Date()
        }
        return box?.image
    }
}

/// The images of a view that draws many notes in one pass: those decoded
/// already, and one load for each of the others, after which `loaded`
/// runs so the view can draw them.
@MainActor
final class ImageLoads {
    var loaded: (@MainActor (URL) -> Void)?
    /// Web images were turned on or off: their covers take their room, or
    /// give it back.
    var webImagesChanged: (@MainActor () -> Void)?
    private var pending: Set<String> = []
    /// The images drawn last, the most recent at the end. The shared cache
    /// lets images go when memory runs short; a cover kept here stays on
    /// screen rather than blinking to its placeholder while it is decoded
    /// again.
    private var shown: [String: NSImage] = [:]
    private var shownOrder: [String] = []
    /// About twice the covers a window shows at once.
    private static let shownLimit = 60
    /// Web images asked for while they are off, drawn once they are on.
    private var waitingForWeb: Set<URL> = []
    private var loadsWeb = WebImageStore.isEnabled
    nonisolated(unsafe) private var defaultsObserver: NSObjectProtocol?

    init() {
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.webSettingChanged() }
        }
    }

    deinit {
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
    }

    /// Web images just turned on: the views also draw those they asked for.
    private func webSettingChanged() {
        let loads = WebImageStore.isEnabled
        guard loads != loadsWeb else { return }
        loadsWeb = loads
        webImagesChanged?()
        guard loads else { return }
        let urls = waitingForWeb
        waitingForWeb = []
        for url in urls { loaded?(url) }
    }

    /// The image if it is decoded; otherwise starts decoding it.
    func image(_ url: URL, maxPixel: Int) -> NSImage? {
        let key = "\(maxPixel)|\(url.absoluteString)"
        if let image = CoverCache.shared.cached(url, maxPixel: maxPixel) {
            keep(image, key)
            return image
        }
        if let image = shown[key] { return image }
        // Off: nothing to load, until they are turned on.
        if !url.isFileURL, !WebImageStore.isEnabled {
            waitingForWeb.insert(url)
            return nil
        }
        guard !CoverCache.shared.hasFailed(url) else { return nil }
        guard pending.insert(key).inserted else { return nil }
        Task { [weak self] in
            _ = await CoverCache.shared.load(url, maxPixel: maxPixel)
            guard let self else { return }
            self.pending.remove(key)
            self.loaded?(url)
        }
        return nil
    }

    private func keep(_ image: NSImage, _ key: String) {
        if shown.updateValue(image, forKey: key) != nil, shownOrder.last == key { return }
        shownOrder.removeAll { $0 == key }
        shownOrder.append(key)
        if shownOrder.count > Self.shownLimit {
            shown[shownOrder.removeFirst()] = nil
        }
    }
}

/// Carries a freshly decoded image from the background task; nothing else
/// holds it at that point.
private struct ImageBox: @unchecked Sendable {
    let image: NSImage
    /// What its pixels take in memory.
    let bytes: Int

    static func decode(_ file: URL, maxPixel: Int) -> ImageBox? {
        if PDFCover.isPDF(file) {
            guard let cg = PDFCover.render(file, maxPixel: maxPixel) else { return nil }
            return ImageBox(image: NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)), bytes: cg.bytesPerRow * cg.height)
        }
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return ImageBox(image: NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)), bytes: cg.bytesPerRow * cg.height)
    }
}
