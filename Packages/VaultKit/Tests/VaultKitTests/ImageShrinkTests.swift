import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import VaultKit

@Suite struct ImageShrinkTests {
    /// An image of the given size, encoded as `type`.
    static func image(width: Int, height: Int, type: UTType) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // Noise-free stripes, so the PNG stays small and the test fast.
        for x in stride(from: 0, to: width, by: 64) {
            context.setFillColor(CGColor(red: CGFloat(x % 256) / 255, green: 0.4, blue: 0.6, alpha: 1))
            context.fill(CGRect(x: x, y: 0, width: 32, height: height))
        }
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    static func size(_ data: Data) throws -> (Int, Int) {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        return (properties[kCGImagePropertyPixelWidth] as? Int ?? 0, properties[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }

    @Test func aLargePhotoBecomesASmallerJPEG() throws {
        let photo = try Self.image(width: 4032, height: 3024, type: .jpeg)
        let (data, ext) = ImageShrink.shrink(photo, extension: "JPG")
        #expect(ext == "jpg")
        let (width, height) = try Self.size(data)
        #expect(width == 2560)
        #expect(height == 1920)
    }

    @Test func aSmallJPEGIsKeptAsItCame() throws {
        let photo = try Self.image(width: 800, height: 600, type: .jpeg)
        let (data, ext) = ImageShrink.shrink(photo, extension: "jpeg")
        #expect(data == photo)
        #expect(ext == "jpeg")
    }

    @Test func aLargeScreenshotStaysAPNG() throws {
        let screenshot = try Self.image(width: 3000, height: 1000, type: .png)
        let (data, ext) = ImageShrink.shrink(screenshot, extension: "png")
        #expect(ext == "png")
        let (width, _) = try Self.size(data)
        #expect(width <= 3000)
    }

    @Test func whatImageIOCantReadIsKept() {
        let bytes = Data("not an image".utf8)
        #expect(ImageShrink.shrink(bytes, extension: "png").data == bytes)
        #expect(ImageShrink.shrink(bytes, extension: "gif").extension == "gif")
    }

    @Test func savingAPhotoScalesItDown() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let photo = try Self.image(width: 4000, height: 3000, type: .jpeg)
        let markdown = try store.saveAsset(photo, extension: "jpg", inBase: store.inboxURL)
        let path = try #require(String(markdown.dropFirst("![](".count).dropLast()).removingPercentEncoding)
        let saved = try Data(contentsOf: store.inboxURL.appendingPathComponent(path))
        #expect(try Self.size(saved).0 == 2560)
    }
}
