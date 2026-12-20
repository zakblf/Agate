import AppKit
import SwiftUI
import VaultKit

// Home's favorite bases, each as a folder (FavoriteFolderArt, shared with
// the iPhone): its last three notes stand out of it, a note's picture or
// its title on one of fifteen shapes. Its icon and name under it.

/// The favorites, side by side.
struct HomeFavorites: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Side by side from the left: a wide window adds favorites to a
        // row, not room between them.
        FlowLayout(spacing: 40, lineSpacing: 24) {
            ForEach(Array(model.favoriteBases.enumerated()), id: \.element.id) { index, base in
                FolderFavorite(base: base)
                    .homeEntrance(1 + index)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension AppModel {
    /// A base's last three notes, the last changed first; its recent ones
    /// until the base is read.
    func homeLastNotes(_ base: SidebarNode) -> [BaseItem] {
        let read = session?.content(of: base.id).items ?? []
        let items = read.isEmpty ? recentItems.filter { self.base(of: $0)?.id == base.id } : read
        return Array(items.sorted { $0.modified > $1.modified }.prefix(3))
    }

    /// "12 notes", or "Locked".
    func homeCount(of base: SidebarNode) -> String {
        guard base.isOpen else { return String(localized: "Locked") }
        let count = noteCount(of: base)
        return count == 1 ? String(localized: "1 note") : String(localized: "\(count) notes")
    }
}

/// A favorite as a folder, opening under the pointer; a click opens the
/// base.
private struct FolderFavorite: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    @State private var isHovered = false

    var body: some View {
        let notes = base.isOpen ? model.homeLastNotes(base) : []
        Button {
            model.openBase(base.id)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                FavoriteFolderArt(
                    count: base.isOpen ? String(model.noteCount(of: base)) : nil, isOpen: isHovered,
                    cardIDs: notes.map(\.id)
                ) { index in
                    FavoriteNote(item: notes[index], size: FolderMetrics.card, radius: 8)
                }
                // No gap over the back's tab, so Favorites sits on its
                // folders as Recent on its wall.
                .padding(.top, -FolderMetrics.topInset)
                HStack(spacing: 5) {
                    BaseIcon(base: base, size: 14)
                    Text(base.name).lineLimit(1)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.leading, 4)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(FolderMetrics.spring) { isHovered = hovering }
        }
        .zIndex(isHovered ? 1 : 0)
        .help(model.homeCount(of: base))
        .task(id: base.id) { await model.session?.refresh(base, ifOlderThan: 600) }
    }
}

/// A note in a fan: its picture filling the card, or its title on its
/// shape.
private struct FavoriteNote: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem
    let size: CGSize
    var radius: CGFloat = 5

    var body: some View {
        let url = model.homeCoverURL(item)
        ZStack(alignment: .topLeading) {
            // The page under the card's gray, so a card in the fan hides
            // the ones behind it.
            Theme.page
            Theme.card
            if url != nil {
                HomeCover(url: url, maxPixel: 300) { image in
                    if let image {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: size.width, height: size.height, alignment: item.kind == .pdf ? .top : .center)
                    } else {
                        FavoriteShape(title: item.title)
                    }
                }
            } else {
                FavoriteShape(title: item.title)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 0.5)
        }
    }
}
