import AppKit
import SwiftUI
import VaultKit

// What Home's parts share on the Mac: where a note's picture is.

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
