import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Makes a pasted or picked image the size a note needs before it is
/// saved: a phone photo of 12 to 48 megapixels becomes at most
/// `maxPixels` on its long side, so the vault and iCloud hold a few hundred
/// kilobytes instead of several megabytes.
///
/// - A photo (JPEG, HEIC) is written back as JPEG, which every app reads,
///   Obsidian on Windows and Android included.
/// - A PNG stays a PNG, so screenshots keep their sharp edges and their
///   transparency; it is only scaled down when it is larger than the limit.
/// - GIF (it may move), WebP and TIFF, and anything ImageIO can't read, are
///   kept as they are.
///
/// The new file keeps no metadata: no place where a photo was taken.
public enum ImageShrink {
    /// The long side of a saved image, in pixels: sharp on a Retina screen
    /// at a note's widest.
    public static let maxPixels = 2560

    /// The data to save and its extension.
    public static func shrink(_ data: Data, extension ext: String, maxPixels: Int = maxPixels) -> (data: Data, extension: String) {
        let ext = ext.lowercased()
        let isPhoto = ["jpg", "jpeg", "heic", "heif"].contains(ext)
        guard isPhoto || ext == "png",
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return (data, ext) }

        let tooLarge = max(width, height) > maxPixels
        // A small JPEG or PNG is saved as it came; a small HEIC still
        // becomes a JPEG, for other apps.
        guard tooLarge || ext == "heic" || ext == "heif" else { return (data, ext) }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxPixels, max(width, height)),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return (data, ext) }

        let type: UTType = isPhoto ? .jpeg : .png
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else { return (data, ext) }
        let encode: [CFString: Any] = isPhoto ? [kCGImageDestinationLossyCompressionQuality: 0.85] : [:]
        CGImageDestinationAddImage(destination, image, encode as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return (data, ext) }
        let result = output as Data
        // A PNG that comes out larger (already well compressed) stays as it was.
        if !isPhoto, result.count >= data.count { return (data, ext) }
        return (result, isPhoto ? "jpg" : "png")
    }
}
