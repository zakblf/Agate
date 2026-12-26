import AppKit
import SwiftUI
import VaultKit

// What Home's parts share on the Mac: where a note's picture is, a base's
// icon, and pictures loaded off the main thread.

extension AppModel {
    /// The cover a note shows in its base's views, else the note itself
    /// when it is a picture or a PDF. None while it is on the web and web
    /// images are off, rather than an empty picture.
    func homeCoverURL(_ item: BaseItem, loadsWeb: Bool) -> URL? {
        guard let base = base(of: item) else { return nil }
        let config = base.config
        let field = config?.views.lazy.compactMap { $0.coverField(in: config) }.first
        guard let url = CoverSource.url(for: item, field: field, base: base, model: self),
              url.isFileURL || loadsWeb, !CoverCache.shared.hasFailed(url)
        else { return nil }
        return url
    }
}

extension SidebarNode {
    var homeIcon: IconChoice {
        IconChoice(config?.icon ?? lock?.icon) ?? .baseDefault
    }
}

/// A cover, loaded off the main thread and kept, handed to `content`.
/// `content` draws something even without the image, so the load runs.
struct HomeCover<Content: View>: View {
    let url: URL?
    var maxPixel = 600
    @ViewBuilder let content: (NSImage?) -> Content
    @State private var image: NSImage?
    /// Read again once web images are turned on.
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    var body: some View {
        content(image)
            .task(id: "\(loadsWebImages)|\(url?.absoluteString ?? "")") {
                guard let url else {
                    image = nil
                    return
                }
                image = CoverCache.shared.cached(url, maxPixel: maxPixel)
                if image == nil { image = await CoverCache.shared.load(url, maxPixel: maxPixel) }
            }
    }
}
