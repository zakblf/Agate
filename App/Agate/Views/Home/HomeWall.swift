import AppKit
import SwiftUI
import VaultKit

// The wall under Home's favorites: the recent notes of the vault, of
// the kind picked in the toolbar's views bar, in five columns. A note
// whose picture is square or wider takes two; every picture keeps its
// shape. Each note is a shape (its picture, its file's first page, or a
// gray card of its text), with the same caption under it: its base, when
// it changed, its title.

extension AppModel {
    /// The notes the wall shows for a kind: the last changed, or the last
    /// made, as Home's settings sort them.
    func homeWallItems(_ kind: WallKind) -> [BaseItem] {
        let items = switch homePrefs.sort {
        case .modified: recentItems
        case .created: Array(homeAllItems.sorted { $0.created > $1.created }.prefix(VaultSession.recentLimit))
        }
        return items.filter(kind.holds)
    }
}

/// The notes in columns.
struct WallGrid: View {
    let kind: WallKind
    let columns: Int
    let spacing: CGFloat
    var firstIndex = 0
    @Environment(AppModel.self) private var model
    /// Each picture's shape, width over height, once it is read.
    @State private var aspects: [String: CGFloat] = [:]

    var body: some View {
        let items = model.homeWallItems(kind)
        Group {
            if items.isEmpty {
                Text(kind.emptyMessage)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            } else {
                WallLayout(columns: columns, spacing: spacing) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        WallCard(item: item) { aspect in
                            if aspects[item.id] != aspect {
                                withAnimation(Theme.motion) { aspects[item.id] = aspect }
                            }
                        }
                        .homeEntrance(firstIndex + index)
                        .transition(.opacity)
                        .layoutValue(key: WallSpan.self, value: (aspects[item.id] ?? 0) >= 0.9 ? 2 : 1)
                        // A page until its picture is read.
                        .layoutValue(key: WallStretches.self, value: aspects[item.id] == nil)
                    }
                }
            }
        }
        .animation(Theme.motion, value: items.map(\.id))
        .animation(Theme.motion, value: columns)
        .animation(Theme.motion, value: spacing)
    }
}

/// A note on the wall: a picture, a note's cover or a file's first page
/// with its title, base and date laid at its foot on a soft, rising blur;
/// or, for a note without a picture, a page of its text as Apple Notes
/// shows one in its gallery. Under the pointer it grows a little.
struct WallCard: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let item: BaseItem
    /// Told the picture's shape once it is read.
    var onAspect: (CGFloat) -> Void = { _ in }
    @State private var isHovered = false

    var body: some View {
        Button {
            window.openNoteFromHome(item)
        } label: {
            Group {
                if model.homeCoverURL(item) != nil {
                    WallPicture(item: item, onAspect: onAspect)
                } else {
                    WallPage(item: item)
                }
            }
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            .scaleEffect(isHovered ? 1.03 : 1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Theme.motion) { isHovered = hovering }
            window.preload(hovered: hovering ? item : nil)
        }
        .zIndex(isHovered ? 1 : 0)
        .contextMenu { NoteMenu(item: item) }
        .draggable(DragPayload.item(item.id)) { DragPreview(title: item.title, systemImage: item.kind.symbol) }
    }
}

/// A note's picture, cover or first page on the wall (WallPictureArt),
/// its title, base and date at its foot.
private struct WallPicture: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem
    let onAspect: (CGFloat) -> Void

    var body: some View {
        let prefs = model.homePrefs
        HomeCover(url: model.homeCoverURL(item), maxPixel: 900) { image in
            if let image, image.size.width > 0, image.size.height > 0 {
                WallPictureArt(
                    image: Image(nsImage: image), aspect: image.size.width / image.size.height,
                    hasCaption: prefs.showsTitle || prefs.showsBase || prefs.showsDate
                ) {
                    if prefs.showsTitle {
                        Text(item.title)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(2)
                    }
                    WallMeta(item: item)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .onAppear { onAspect(image.size.width / image.size.height) }
            } else {
                // Its page of text until the picture is here, or while web
                // images are off, rather than an empty card.
                WallPage(item: item)
            }
        }
    }
}

/// A note without a picture on the wall, as a page (WallPageArt).
private struct WallPage: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem

    var body: some View {
        let prefs = model.homePrefs
        WallPageArt(item: item, prefs: prefs, isCompact: false) {
            WallMeta(item: item)
        }
    }
}

/// A note's base, its emoji or symbol and its name, on the left, and its
/// date on the right.
private struct WallMeta: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem

    var body: some View {
        let base = model.base(of: item)
        WallMetaArt(item: item, prefs: model.homePrefs, baseName: model.baseName(of: item), size: 12) {
            if let base {
                IconImage(icon: base.homeIcon, style: AnyShapeStyle(.secondary), size: 11)
            }
        }
    }
}
