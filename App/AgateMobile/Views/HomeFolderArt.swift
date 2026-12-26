import SwiftUI
import VaultKit

// A base's folder on Home. It is drawn once into a picture, kept while Home
// is left and come back to; the folder itself takes its place only while it
// opens under a finger.

/// What a folder shows.
struct FolderContent: Hashable {
    struct Card: Hashable {
        let id: String
        let title: String
        let cover: URL?
    }

    let base: URL
    /// The base's note count, empty until it is read; nil for a locked base.
    let count: String?
    /// The last notes, three at most; none for a locked base.
    let cards: [Card]

    /// A folder not drawn yet.
    fileprivate static let empty = FolderContent(base: URL(filePath: "/"), count: "", cards: [])

    /// Its front, turned in 3D, is a little wider than the folder.
    static let overhang: CGFloat = 8

    @MainActor fileprivate var hasItsCovers: Bool {
        cards.allSatisfy { $0.cover.map { CoverCache.shared.cached($0, maxPixel: HomeFolderCard.pixels) != nil } ?? true }
    }

    @MainActor fileprivate func art(isOpen: Bool = false) -> some View {
        FavoriteFolderArt(count: count, isOpen: isOpen, cardIDs: cards.map(\.id)) { HomeFolderCard(card: cards[$0]) }
            .padding(.horizontal, Self.overhang)
    }
}

/// A folder, `FolderMetrics.size` large and its overhang on each side.
struct HomeFolderArt: View {
    let folder: FolderContent
    /// How much smaller than its own size it is shown.
    let scale: CGFloat
    let isPressed: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    /// Read again once web images are turned on.
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    @State private var drawn: UIImage?
    @State private var isLive = false

    var body: some View {
        let look = FolderPictures.Look(
            folder: folder, scheme: colorScheme, accent: .current, isBoring: PageTint.isBoring,
            scale: displayScale * scale, loadsWebImages: loadsWebImages)
        // Its last picture until it is drawn anew, or an empty folder for a
        // new one and for one just locked.
        let picture = FolderPictures.shared.picture(look) ?? (folder.count == nil ? nil : drawn)
            ?? FolderPictures.shared.picture(look.empty)
        Group {
            if isLive {
                PressedFolder(folder: folder, isPressed: isPressed) { isLive = false }
            } else if let picture {
                Image(uiImage: picture).resizable()
            } else {
                Color.clear
            }
        }
        .frame(width: FolderMetrics.size.width + FolderContent.overhang * 2, height: FolderMetrics.size.height)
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

/// The folder itself, which opens under the finger and closes after it.
private struct PressedFolder: View {
    let folder: FolderContent
    let isPressed: Bool
    let closed: () -> Void
    @State private var isOpen = false

    var body: some View {
        folder.art(isOpen: isOpen)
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

/// A note standing in a folder: its picture filling the card, or its
/// title on its shape.
private struct HomeFolderCard: View {
    /// The longest side its picture is decoded at.
    static let pixels = 300
    let card: FolderContent.Card

    var body: some View {
        let size = FolderMetrics.card
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        ZStack(alignment: .topLeading) {
            // The page under the card's gray, so a card hides the ones
            // behind it.
            Theme.page
            Theme.card
            if let url = card.cover {
                CoverImage(url: url, maxPixel: Self.pixels)
            } else {
                FavoriteShape(title: card.title)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.border, lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.25), radius: 5, y: 3)
    }
}

/// The pictures of Home's closed folders, one for each base.
@MainActor
final class FolderPictures {
    static let shared = FolderPictures()

    /// All that changes how a folder looks.
    struct Look: Hashable {
        var folder: FolderContent
        let scheme: ColorScheme
        let accent: AccentChoice
        let isBoring: Bool
        /// Pixels for each of its points.
        let scale: CGFloat
        let loadsWebImages: Bool

        fileprivate var empty: Look {
            var look = self
            look.folder = .empty
            return look
        }
    }

    private var kept: [URL: (look: Look, picture: UIImage, isWhole: Bool)] = [:]
    /// When the next one may be drawn.
    private var next = ContinuousClock.now

    func removeAll() { kept = [:] }

    func picture(_ look: Look) -> UIImage? {
        kept[look.folder.base].flatMap { $0.look == look ? $0.picture : nil }
    }

    /// The folder's picture, with the covers read so far. They are drawn a
    /// moment apart: together, they would hold up Home as it opens. Only in
    /// new colors are they drawn at once, to change with the page. Nil when
    /// it is no longer waited for.
    func draw(_ look: Look) async -> UIImage? {
        let last = kept[look.folder.base]
        if let last, last.look == look, last.isWhole { return last.picture }
        if last?.look == look || last?.look.folder != look.folder {
            while next > .now, !Task.isCancelled { try? await Task.sleep(until: next) }
        }
        guard !Task.isCancelled else { return nil }
        let isWhole = look.folder.hasItsCovers
        let renderer = ImageRenderer(content: look.folder.art().environment(\.colorScheme, look.scheme))
        renderer.scale = look.scale
        guard let picture = renderer.uiImage else { return nil }
        kept[look.folder.base] = (look, picture, isWhole)
        next = .now + .milliseconds(8)
        return picture
    }
}
