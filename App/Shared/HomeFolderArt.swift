import SwiftUI
import VaultKit

// A base's folder on Home, the same on the Mac and the iPhone. It is drawn
// once into a picture, kept while Home is left and come back to: a folder is
// some thirty layers, two of them blurred. The folder itself takes its place
// only while it opens, under a finger or the pointer.

/// What a folder shows.
struct FolderContent: Hashable {
    struct Card: Hashable {
        let id: String
        let cover: URL?
    }

    let base: URL
    /// The base's note count, empty until it is read; nil for a locked base.
    let count: String?
    /// The last notes, three at most; none for a locked base.
    let cards: [Card]
    /// Its base's own color, when Home shows them; nil for the accent's.
    let color: BaseColor?

    @MainActor var accent: AccentChoice { color?.accent ?? .current }

    /// `count` is nil for a locked base, which shows none of `notes`.
    init(base: URL, count: String?, color: BaseColor?, notes: [BaseItem], cover: (BaseItem) -> URL?) {
        self.init(base: base, count: count, cards: count == nil ? [] : notes.lastChanged(3).map {
            Card(id: $0.id, cover: cover($0))
        }, color: color)
    }

    private init(base: URL, count: String?, cards: [Card], color: BaseColor?) {
        self.base = base
        self.count = count
        self.cards = cards
        self.color = color
    }

    /// A folder not drawn yet, one for each color: its picture is kept by
    /// its place.
    fileprivate var empty: FolderContent {
        FolderContent(base: URL(filePath: "/" + (color?.rawValue ?? "")), count: "", cards: [], color: color)
    }

    /// The room on each side for its front, which, turned in 3D, is a
    /// little wider than the folder: whole points once at `scale`, so its
    /// picture falls on whole pixels.
    static func overhang(at scale: CGFloat) -> CGFloat { (8 * scale).rounded(.up) / scale }

    @MainActor fileprivate var hasItsCovers: Bool {
        cards.allSatisfy { $0.cover.map { CoverCache.shared.cached($0, maxPixel: HomeFolderCard.pixels) != nil } ?? true }
    }

    @MainActor fileprivate func art(isOpen: Bool = false, overhang: CGFloat) -> some View {
        FavoriteFolderArt(folder: self, isOpen: isOpen)
            .padding(.horizontal, overhang)
    }
}

extension [BaseItem] {
    /// The last changed, the newest first, in one pass: Home asks it of
    /// every base, some of thousands of notes.
    func lastChanged(_ count: Int) -> [BaseItem] {
        var last: [BaseItem] = []
        for item in self where last.count < count || item.modified > last[count - 1].modified {
            last.insert(item, at: last.firstIndex { $0.modified < item.modified } ?? last.endIndex)
            if last.count > count { last.removeLast() }
        }
        return last
    }
}

extension EnvironmentValues {
    /// Whether the pointer or a finger is on a Home folder. Read by its
    /// picture alone, so opening one doesn't read its base again.
    @Entry var isFolderPressed = false
    /// How wide Home's folders are, read by their pictures alone as well.
    @Entry var folderWidth = FolderMetrics.size.width
}

/// A folder as wide as its column, with no gap over its back's tab.
struct HomeFolderArt: View {
    let folder: FolderContent
    @Environment(\.folderWidth) private var width
    @Environment(\.isFolderPressed) private var isFolderPressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    /// Read again once web images are turned on.
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    @State private var drawn: FolderPicture?
    @State private var isLive = false

    var body: some View {
        let isPressed = isFolderPressed && !reduceMotion
        let size = FolderMetrics.size
        // How much smaller than its own size it is shown.
        let scale = width / size.width
        let look = FolderPicture.Look(
            folder: folder, scheme: colorScheme, accent: .current, isBoring: PageTint.isBoring, scale: scale,
            displayScale: displayScale, loadsWebImages: loadsWebImages)
        // Its last picture until it is drawn anew, or an empty folder for a
        // new one and for one just locked. `drawn` is read in every case:
        // it is what tells this view that a picture is ready.
        let last = drawn
        let picture = FolderPictures.shared.picture(look) ?? (folder.count == nil ? nil : last)
            ?? FolderPictures.shared.picture(look.empty)
        Group {
            if isLive {
                PressedFolder(folder: folder, overhang: look.overhang, isPressed: isPressed) { isLive = false }
            } else if let picture {
                Image(platform: picture.image)
                    .resizable()
                    .frame(width: size.width + picture.look.overhang * 2)
            } else {
                Color.clear
            }
        }
        .frame(width: size.width, height: size.height)
        .padding(.top, -FolderMetrics.topInset)
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: width, height: (size.height - FolderMetrics.topInset) * scale, alignment: .topLeading)
        .onChange(of: isPressed) { if isPressed { isLive = true } }
        .task(id: look) {
            if drawn == nil { drawn = await FolderPictures.shared.draw(look.empty) }
            if let picture = await FolderPictures.shared.draw(look) { drawn = picture }
            guard !folder.hasItsCovers else { return }
            // Its covers, then the folder again with them.
            let pixels = HomeFolderCard.pixels
            await withTaskGroup(of: Void.self) { group in
                for case let url? in folder.cards.map(\.cover) {
                    group.addTask { _ = await CoverCache.shared.load(url, maxPixel: pixels) }
                }
            }
            if let picture = await FolderPictures.shared.draw(look) { drawn = picture }
        }
    }
}

/// The folder itself, which opens under the finger or the pointer and
/// closes after it.
private struct PressedFolder: View {
    let folder: FolderContent
    let overhang: CGFloat
    let isPressed: Bool
    let closed: () -> Void
    @State private var isOpen = false

    var body: some View {
        folder.art(isOpen: isOpen, overhang: overhang)
            .onAppear(perform: follow)
            .onChange(of: isPressed) { follow() }
    }

    private func follow() {
        withAnimation(FolderMetrics.spring, completionCriteria: .removed) {
            isOpen = isPressed
        } completion: {
            if !isOpen { closed() }
        }
    }
}

/// A note standing in a folder: its picture filling the card, or a sheet of
/// light paper, in the dark too, to fill the folder.
struct HomeFolderCard: View {
    /// The longest side its picture is decoded at.
    static let pixels = 300
    let card: FolderContent.Card
    let index: Int

    var body: some View {
        let size = FolderMetrics.card
        let shape = RoundedRectangle(cornerRadius: Theme.coverRadius, style: .continuous)
        HomeCover(url: card.cover, maxPixel: Self.pixels) { image in
            if let url = card.cover, let image {
                Image(platform: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height, alignment: PDFCover.isPDF(url) ? .top : .center)
                    // A picture with clear parts hides the cards behind it.
                    .background(Theme.page)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(Theme.border, lineWidth: 0.5) }
            } else {
                FolderPaper(index: index)
            }
        }
    }
}

/// A cover, loaded off the main thread and kept, handed to `content`.
/// `content` draws something even without the image, so the load runs.
struct HomeCover<Content: View>: View {
    let url: URL?
    var maxPixel = 600
    @ViewBuilder let content: (PlatformImage?) -> Content
    /// The last one shown, for the picture it is of alone.
    @State private var loaded: (url: URL, image: PlatformImage)?

    var body: some View {
        // At once when it is in memory.
        let kept = loaded.flatMap { $0.url == url ? $0.image : nil }
        content(kept ?? url.flatMap { CoverCache.shared.cached($0, maxPixel: maxPixel) })
            .task(id: url) {
                guard let url else { return loaded = nil }
                var image = CoverCache.shared.cached(url, maxPixel: maxPixel)
                if image == nil { image = await CoverCache.shared.load(url, maxPixel: maxPixel) }
                if let image, !Task.isCancelled { loaded = (url, image) }
            }
    }
}

/// A closed folder, drawn.
struct FolderPicture {
    let image: PlatformImage
    let look: Look
    /// Whether it has all its covers.
    fileprivate let isWhole: Bool

    /// All that changes how a folder looks.
    struct Look: Hashable {
        var folder: FolderContent
        let scheme: ColorScheme
        let accent: AccentChoice
        let isBoring: Bool
        /// How much smaller than its own size it is shown.
        var scale: CGFloat
        let displayScale: CGFloat
        let loadsWebImages: Bool

        var overhang: CGFloat { FolderContent.overhang(at: scale) }

        fileprivate var empty: Look {
            var look = self
            look.folder = folder.empty
            return look
        }

        fileprivate func isResized(from other: Look) -> Bool {
            var look = self
            look.scale = other.scale
            return scale != other.scale && look == other
        }
    }
}

/// The pictures of Home's closed folders, one for each base.
@MainActor
final class FolderPictures {
    static let shared = FolderPictures()
    private var kept: [URL: FolderPicture] = [:]
    /// When the next one may be drawn.
    private var next = ContinuousClock.now

    func removeAll() { kept = [:] }

    /// In this size or in the last one.
    func picture(_ look: FolderPicture.Look) -> FolderPicture? {
        kept[look.folder.base].flatMap { $0.look == look || look.isResized(from: $0.look) ? $0 : nil }
    }

    /// The folder's picture, with the covers read so far. They are drawn a
    /// moment apart: together, they would hold up Home as it opens. Only in
    /// new colors are they drawn at once, to change with the page; in
    /// another size, once it has stopped changing, their last picture
    /// stretched until then. Nil when it is no longer waited for.
    func draw(_ look: FolderPicture.Look) async -> FolderPicture? {
        let last = kept[look.folder.base]
        if let last, last.look == look, last.isWhole { return last }
        let isResized = last.map { look.isResized(from: $0.look) } ?? false
        if isResized { try? await Task.sleep(for: .milliseconds(500)) }
        if isResized || last?.look == look || last?.look.folder != look.folder {
            while next > .now, !Task.isCancelled { try? await Task.sleep(until: next) }
        }
        guard !Task.isCancelled else { return nil }
        let isWhole = look.folder.hasItsCovers
        let renderer = ImageRenderer(content: look.folder.art(overhang: look.overhang).environment(\.colorScheme, look.scheme))
        renderer.scale = look.displayScale * look.scale
        guard let image = renderer.picture else { return nil }
        let picture = FolderPicture(image: image, look: look, isWhole: isWhole)
        kept[look.folder.base] = picture
        next = .now + .milliseconds(8)
        return picture
    }
}

private extension ImageRenderer {
    @MainActor var picture: PlatformImage? {
        #if os(macOS)
        nsImage
        #else
        uiImage
        #endif
    }
}
