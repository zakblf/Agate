import ImageIO
import SwiftUI
import UIKit
import VaultKit

// MARK: Covers

/// Where a card's cover comes from, as on the Mac: the view's cover field
/// (a web link, a path, or a file name, see `ImageSource`), or, when that
/// gives none, the item itself when it is an image or a PDF (its first
/// page, see `PDFCover`). Nothing else: a note without an image has no
/// cover, nor one whose cover is on the web while web images are off
/// (`loadsWeb`), rather than an empty picture.
enum CoverSource {
    @MainActor
    static func url(for item: BaseItem, field: String?, base: URL, model: MobileModel, loadsWeb: Bool) -> URL? {
        // A locked note keeps its cover in clear, as its properties; the
        // images of a locked base or file are sealed.
        guard !item.isSealedWhole else { return nil }
        if let field, let url = model.imageURL(for: ViewEngine.value(of: item, field: field)?.textValue, in: base),
           loadsWeb || url.isFileURL {
            return url
        }
        return item.isPicture ? item.url : nil
    }
}

extension MobileModel {
    /// Whether the view's first covers are web addresses, which this
    /// iPhone shows only once web images are on.
    func hasWebCovers(_ view: ViewConfig, of node: SidebarNode) -> Bool {
        guard let field = view.coverField(in: config(of: node)) else { return false }
        return loadedItems(of: node).prefix(24).contains { item in
            CoverSource.url(for: item, field: field, base: node.url, model: self, loadsWeb: true).map { !$0.isFileURL } ?? false
        }
    }
}

extension MobileModel {
    /// The file or web address an Image value shows, remembered until the
    /// vault's images change.
    func imageURL(for raw: String?, in base: URL) -> URL? {
        guard let raw else { return nil }
        let key = base.path + "\n" + raw
        if let known = imageURLs[key] { return known }
        let url = ImageSource.resolve(raw, base: base, vault: store?.root, byName: imageFiles)
        imageURLs[key] = .some(url)
        return url
    }
}

extension MobileModel {
    /// Copies a picked image into a base's `.assets/` folder and returns
    /// the value an Image field keeps, such as `.assets/Image.jpg`.
    func importImage(_ data: Data, extension ext: String, into base: URL) async -> String? {
        guard let store else { return nil }
        do {
            let path = try await runInBackground { try store.addAsset(data, named: "Image.\(ext)", inBase: base) }
            await reloadSidebar()
            return path
        } catch {
            show(error)
            return nil
        }
    }
}
