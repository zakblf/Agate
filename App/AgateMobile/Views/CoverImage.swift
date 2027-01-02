import ImageIO
import SwiftUI
import UIKit
import VaultKit

// Images drawn at their size and kept in memory, for covers and Image
// values; shared with the share sheet, which has no model.

/// A cover filling its frame, cropped to it, a PDF's page from its top;
/// a quiet gray while it loads or when it cannot be read.
struct CoverImage: View {
    let url: URL
    var maxPixel = 700
    /// Called with the picture once read; nil when it can't be.
    var onLoad: ((UIImage?) -> Void)?
    @State private var loaded: (url: URL, image: UIImage)?
    /// Read again once web images are turned on.
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    var body: some View {
        Rectangle()
            .fill(Theme.fill)
            .overlay(alignment: PDFCover.isPDF(url) ? .top : .center) {
                if let image = loaded?.url == url ? loaded?.image : CoverCache.shared.cached(url, maxPixel: maxPixel) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            // Clipped, what goes past the frame would still take touches.
            .contentShape(.rect)
            .task(id: "\(loadsWebImages)|\(url.absoluteString)") {
                let image = await CoverCache.shared.load(url, maxPixel: maxPixel)
                guard !Task.isCancelled else { return }
                loaded = image.map { (url, $0) }
                onLoad?(image)
            }
    }
}

/// A card's cover across its width, at the view's proportions or, shown
/// whole (the Original format), at the picture's own once it is decoded.
struct CardCover: View {
    let url: URL
    /// Its height for each point of its width.
    let aspect: Double
    let isWhole: Bool
    /// Called when the picture can't be read.
    var onFail: () -> Void = {}
    @State private var own: (url: URL, ratio: Double)?

    var body: some View {
        let ratio = isWhole ? ((own?.url == url ? own?.ratio : nil) ?? CoverCache.shared.originalRatio(of: url)) : nil
        Color.clear
            .aspectRatio(1 / (ratio ?? aspect), contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                CoverImage(url: url) { image in
                    if image == nil { onFail() }
                    own = image.map { (url, CoverFormat.originalRatio(width: $0.size.width, height: $0.size.height)) }
                }
            }
            .clipped()
    }
}

/// Decodes images off the main thread at the size they are drawn and keeps
/// them in memory. Web images are also kept on disk, so covers show at
/// once on the next launch and without a network.
@MainActor
final class CoverCache {
    static let shared = CoverCache()
    /// Up to 50 MB of decoded pixels; the least used go first.
    private let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 50 << 20
        return cache
    }()
    /// Addresses that failed recently, so a broken link is not fetched for
    /// every card that shows it.
    private var failures: [URL: Date] = [:]
    /// The images being decoded: a folder shows each twice, behind its glass
    /// and through it.
    private var decoding: [NSString: Task<CGImage?, Never>] = [:]
    /// Each picture's height for each point of its width, once read from its
    /// header or decoded, kept apart from `cache` so cards keep their shape.
    private var originalRatios: [URL: Double] = [:]
    private var generation = 0

    /// A picture's height for each point of its width, as an `original`
    /// cover shows it; nil until preloaded or decoded.
    func originalRatio(of url: URL) -> Double? {
        originalRatios[url]
    }

    private func key(_ url: URL, _ maxPixel: Int) -> NSString {
        "\(maxPixel)|\(url.absoluteString)" as NSString
    }

    /// Lets every image go, when the vault locks: locked notes' pictures
    /// are among them.
    func removeAll() {
        cache.removeAllObjects()
        originalRatios = [:]
        generation &+= 1
        failures = [:]
    }

    func cached(_ url: URL, maxPixel: Int) -> UIImage? {
        cache.object(forKey: key(url, maxPixel))
    }

    func load(_ url: URL, maxPixel: Int) async -> UIImage? {
        // Web images are off: not a failure, so they show at once when
        // turned on.
        if !url.isFileURL, !WebImageStore.isEnabled { return nil }
        if let image = cached(url, maxPixel: maxPixel) { return image }
        if let failed = failures[url], Date().timeIntervalSince(failed) < 60 { return nil }
        // Not downloaded from iCloud yet: asked for, then waited for while
        // the card is on screen. Not a failure, which would keep the card
        // empty once the file is here.
        if url.isFileURL, await Self.awaitsDownload(url), !(await Self.waitForDownload(url)) { return nil }
        let key = key(url, maxPixel)
        let work = decoding[key] ?? Task.detached(priority: .utility) {
            var file = url
            if !url.isFileURL {
                guard let stored = await WebImageStore.file(for: url) else { return nil }
                file = stored
            }
            return CoverPicture.decode(file, maxPixel: maxPixel)
        }
        decoding[key] = work
        let decoded = await work.value
        decoding[key] = nil
        guard let decoded else {
            if let image = cached(url, maxPixel: maxPixel) { return image }
            failures[url] = Date()
            return nil
        }
        originalRatios[url] = CoverFormat.originalRatio(width: Double(decoded.width), height: Double(decoded.height))
        if let image = cached(url, maxPixel: maxPixel) { return image }
        let image = UIImage(cgImage: decoded)
        cache.setObject(image, forKey: key, cost: decoded.bytesPerRow * decoded.height)
        return image
    }

    /// Reads the proportions of local pictures already on disk from their
    /// headers, off the main thread, without starting any iCloud or web
    /// download. Returns whether any new ratio was recorded.
    @discardableResult
    func preloadRatios(for urls: [URL]) async -> Bool {
        let missing = Array(Set(urls.filter { $0.isFileURL && !PDFCover.isPDF($0) && originalRatios[$0] == nil }))
        guard !missing.isEmpty else { return false }
        let generation = self.generation
        let found: [URL: Double] = await Task.detached(priority: .utility) {
            var ratios: [URL: Double] = [:]
            for url in missing {
                if Task.isCancelled { break }
                if let ratio = Self.readHeaderRatio(of: url) {
                    ratios[url] = ratio
                }
            }
            return ratios
        }.value
        guard self.generation == generation, !found.isEmpty else { return false }
        var added = false
        for (url, ratio) in found where originalRatios[url] == nil {
            originalRatios[url] = ratio
            added = true
        }
        return added
    }

    /// Reads a local image's aspect ratio from its header (EXIF orientation
    /// included), skipping PDFs and files not downloaded locally.
    nonisolated private static func readHeaderRatio(of url: URL) -> Double? {
        guard !PDFCover.isPDF(url), isLocallyAvailable(url),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0
        else { return nil }
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue
            ?? (tiff?[kCGImagePropertyTIFFOrientation] as? NSNumber)?.intValue
            ?? 1
        let swaps = (5...8).contains(orientation)
        return CoverFormat.originalRatio(width: swaps ? height : width, height: swaps ? width : height)
    }

    /// True only for local files whose bytes are already on this device.
    nonisolated private static func isLocallyAvailable(_ url: URL) -> Bool {
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { return false }
        guard let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]) else {
            return true
        }
        guard values.isUbiquitousItem == true else { return true }
        return values.ubiquitousItemDownloadingStatus == .current || values.ubiquitousItemDownloadingStatus == .downloaded
    }

    /// Whether iCloud still has to bring the file down: its placeholder
    /// is there, not the file.
    nonisolated private static func awaitsDownload(_ url: URL) async -> Bool {
        await Task.detached(priority: .utility) {
            !FileManager.default.fileExists(atPath: url.path) && FileManager.default.fileExists(atPath: placeholder(of: url).path)
        }.value
    }

    /// Asks iCloud for the file and checks for it, less and less often,
    /// until it is here or the asking view is gone.
    nonisolated private static func waitForDownload(_ url: URL) async -> Bool {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        var delay = 0.5
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(delay))
            if FileManager.default.fileExists(atPath: url.path) { return true }
            // Gone altogether, not coming.
            if !FileManager.default.fileExists(atPath: placeholder(of: url).path) { return false }
            delay = min(delay * 1.5, 4)
        }
        return false
    }

    /// iCloud's `.Name.ext.icloud` for a file not downloaded.
    nonisolated private static func placeholder(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
    }
}
