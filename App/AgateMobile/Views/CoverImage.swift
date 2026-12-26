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
    @State private var image: UIImage?
    /// Read again once web images are turned on.
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    var body: some View {
        Rectangle()
            .fill(Theme.fill)
            .overlay(alignment: PDFCover.isPDF(url) ? .top : .center) {
                if let image = image ?? CoverCache.shared.cached(url, maxPixel: maxPixel) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            // Clipped, what goes past the frame would still take touches.
            .contentShape(.rect)
            .task(id: "\(loadsWebImages)|\(url.absoluteString)") {
                image = await CoverCache.shared.load(url, maxPixel: maxPixel)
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
    @State private var ownRatio: Double?
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    var body: some View {
        Color.clear
            .aspectRatio(1 / (isWhole ? ownRatio ?? aspect : aspect), contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay { CoverImage(url: url) }
            .clipped()
            .task(id: isWhole ? "\(loadsWebImages)|\(url.absoluteString)" : nil) {
                guard isWhole, let image = await CoverCache.shared.load(url, maxPixel: 700) else { return }
                ownRatio = CoverFormat.originalRatio(width: image.size.width, height: image.size.height)
            }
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
    /// Each picture's width over its height, once known: kept apart from
    /// the pictures, which the cache lets go, so a card keeps its place.
    private var shapes: [URL: CGFloat] = [:]

    private func key(_ url: URL, _ maxPixel: Int) -> NSString {
        "\(maxPixel)|\(url.absoluteString)" as NSString
    }

    /// Lets every image go, when the vault locks: locked notes' pictures
    /// are among them.
    func removeAll() {
        cache.removeAllObjects()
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
            return Self.decode(file, maxPixel: maxPixel)
        }
        decoding[key] = work
        let decoded = await work.value
        decoding[key] = nil
        if let image = cached(url, maxPixel: maxPixel) { return image }
        guard let decoded else {
            failures[url] = Date()
            return nil
        }
        let image = UIImage(cgImage: decoded)
        shapes[url] = Self.shape(width: decoded.width, height: decoded.height)
        cache.setObject(image, forKey: key, cost: decoded.bytesPerRow * decoded.height)
        return image
    }

    /// A picture's width over its height; nil until it is read.
    func shape(of url: URL) -> CGFloat? { shapes[url] }

    /// Reads the shapes of files not read yet, from their first bytes, so
    /// a page of them is laid out once, before its pictures are decoded.
    func readShapes(of urls: [URL]) async {
        let new = urls.filter { $0.isFileURL && shapes[$0] == nil }
        guard !new.isEmpty else { return }
        let read = await Task.detached(priority: .utility) {
            new.compactMap { url in Self.readShape(url).map { (url, $0) } }
        }.value
        for (url, shape) in read { shapes[url] = shape }
    }

    nonisolated private static func shape(width: Int, height: Int) -> CGFloat? {
        width > 0 && height > 0 ? CGFloat(width) / CGFloat(height) : nil
    }

    nonisolated private static func readShape(_ file: URL) -> CGFloat? {
        if PDFCover.isPDF(file) { return PDFCover.size(of: file).map { $0.width / $0.height } }
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        // From 5 on, a photo is shown turned a quarter.
        let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return isTurned ? shape(width: height, height: width) : shape(width: width, height: height)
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

    nonisolated private static func decode(_ file: URL, maxPixel: Int) -> CGImage? {
        if PDFCover.isPDF(file) { return PDFCover.render(file, maxPixel: maxPixel) }
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
