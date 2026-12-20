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
            .task(id: url) {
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

    var body: some View {
        Color.clear
            .aspectRatio(1 / (isWhole ? ownRatio ?? aspect : aspect), contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay { CoverImage(url: url) }
            .clipped()
            .task(id: isWhole ? url : nil) {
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
        let decoded: CGImage? = await Task.detached(priority: .utility) {
            var file = url
            if url.isFileURL {
                if !FileManager.default.fileExists(atPath: url.path) {
                    // Not downloaded from iCloud yet.
                    try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                    return nil
                }
            } else {
                guard let stored = await WebImageStore.file(for: url) else { return nil }
                file = stored
            }
            return Self.decode(file, maxPixel: maxPixel)
        }.value
        guard let decoded else {
            failures[url] = Date()
            return nil
        }
        let image = UIImage(cgImage: decoded)
        cache.setObject(image, forKey: key(url, maxPixel), cost: decoded.bytesPerRow * decoded.height)
        return image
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
