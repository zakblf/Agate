import CoreGraphics
import Foundation
import ImageIO

/// A PDF's first page drawn as a picture, so a PDF has a cover in the
/// views, on Home and in search, as an image does: its first page, on
/// white, at most `maxPixel` wide or high. Used by the cover caches of
/// both apps, off the main thread.
enum PDFCover {
    /// Whether a file is a PDF, by its extension, as the vault tells them.
    static func isPDF(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "pdf"
    }

    private static func firstPage(_ file: URL) -> CGPDFPage? {
        guard let document = CGPDFDocument(file as CFURL) else { return nil }
        if document.isEncrypted, !document.unlockWithPassword("") { return nil }
        return document.page(at: 1)
    }

    /// A page turned a quarter is drawn as it is read, so it is as wide as
    /// its box is tall.
    private static func size(of page: CGPDFPage) -> CGSize? {
        let box = page.getBoxRect(.cropBox)
        guard box.width > 0, box.height > 0 else { return nil }
        let angle = ((page.rotationAngle % 360) + 360) % 360
        return angle == 90 || angle == 270 ? CGSize(width: box.height, height: box.width) : box.size
    }

    /// The first page of the PDF at `file`, or nil when it cannot be read
    /// or asks for a password.
    static func render(_ file: URL, maxPixel: Int) -> CGImage? {
        guard let page = firstPage(file), let size = size(of: page), maxPixel > 0 else { return nil }
        let scale = CGFloat(maxPixel) / max(size.width, size.height)
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        // Paper is white, in dark mode too, as in the PDF itself.
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        // The page's own transform places and turns it at its size (it
        // never scales up); the scale before it fits it to the picture.
        context.scaleBy(x: scale, y: scale)
        context.concatenate(page.getDrawingTransform(
            .cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true
        ))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}

/// A file's picture at the size it is drawn, for the cover caches of both
/// apps, off the main thread.
enum CoverPicture {
    static func decode(_ file: URL, maxPixel: Int) -> CGImage? {
        if PDFCover.isPDF(file) { return PDFCover.render(file, maxPixel: maxPixel) }
        return decode(CGImageSourceCreateWithURL(file as CFURL, nil), maxPixel: maxPixel)
    }

    static func decode(_ source: CGImageSource?, maxPixel: Int) -> CGImage? {
        guard let source else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
