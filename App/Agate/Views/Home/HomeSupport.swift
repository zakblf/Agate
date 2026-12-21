import AppKit
import SwiftUI
import VaultKit

// What Home's parts share on the Mac: where a note's picture is, a base's
// icon, pictures loaded off the main thread, and how the parts arrive.

extension AppModel {
    /// The cover a note shows in its base's views, else the note itself
    /// when it is a picture or a PDF, as Home's cards find it.
    func homeCoverURL(_ item: BaseItem) -> URL? {
        guard let base = base(of: item) else { return nil }
        let field = base.config?.views.first { $0.cover != nil }?.cover
        guard let url = CoverSource.url(for: item, field: field, base: base, model: self),
              !CoverCache.shared.hasFailed(url)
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

/// Arrives from a little lower, in turn after `index` others.
struct HomeEntrance: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : 14)
            .onAppear {
                guard !isShown else { return }
                withAnimation(reduceMotion ? Theme.quick : Theme.settle.delay(0.04 + Double(min(index, 16)) * 0.055)) {
                    isShown = true
                }
            }
    }
}

extension View {
    func homeEntrance(_ index: Int) -> some View {
        modifier(HomeEntrance(index: index))
    }
}
