import SwiftUI
import VaultKit

// The recent notes, in Home's row of cards, and what their own page
// (`RecentPage`) draws as well.

extension AppModel {
    /// The open vault's Home settings.
    var homePrefs: HomePrefs {
        get { HomePrefsStore.shared.prefs(for: store?.root.path ?? "") }
        set { HomePrefsStore.shared.set(newValue, for: store?.root.path ?? "") }
    }

    /// The recent notes of a kind: the last changed, or the last made, as
    /// their options sort them.
    func recentNotes(_ kind: RecentKind) -> [BaseItem] {
        let items = switch homePrefs.sort {
        case .modified: recentItems
        case .created:
            Array(openBases.flatMap { session?.content(of: $0.id).items ?? [] }.filter { !$0.isClosed }
                .sorted { $0.created > $1.created }.prefix(VaultSession.recentLimit))
        }
        return items.filter(kind.holds)
    }
}

/// The last notes, side by side: the bases' cards, all of one size.
struct HomeRecent: View {
    @Environment(WindowModel.self) private var window
    let notes: [BaseItem]
    let prefs: HomePrefs

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                window.openRecent()
            } label: {
                HStack(spacing: 6) {
                    Text("Recent")
                        .font(Theme.title)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.tertiaryText)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .padding(.leading, HomeLook.inset)
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(notes) { item in
                        RecentCard(item: item, parts: prefs.homeParts, sort: prefs.sort, format: prefs.homeCoverFormat)
                            .frame(width: prefs.homeCardSize.width)
                    }
                }
                // As tall as what they show, all as the tallest.
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, HomeLook.inset)
            }
            .scrollIndicators(.never)
            // The gray around a card under the pointer is not cut.
            .scrollClipDisabled()
            .animation(Theme.motion, value: notes.map(\.id))
        }
    }
}

/// A recent note as a card, drawn as the views' (`NoteCard`): in a thin
/// line, its picture, or the start of its text on a page (`NoteFace`), across the top, then its title,
/// the start of its text, its base and its date.
struct RecentCard: View {
    @Environment(AppModel.self) private var model
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    let item: BaseItem
    let parts: NoteParts
    let sort: HomePrefs.Sort
    /// The shape of its picture.
    var format = CoverFormat.landscape

    var body: some View {
        let cover = parts.cover ? model.homeCoverURL(item, loadsWeb: loadsWebImages) : nil
        // Shown whole, each picture has its own height: no room is kept for none.
        let keepsCover = cover != nil || parts.cover && format != .original
        let excerpt = parts.content ? item.plainExcerpt : ""
        let padding = NoteCard.padding(compact: false)
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        RecentNoteButton(item: item) { isHovered in
            VStack(alignment: .leading, spacing: 0) {
                if let cover {
                    RecentPicture(url: cover, radius: 0, format: format, isInCard: true)
                } else if keepsCover {
                    let base = model.base(of: item)
                    NoteFaceView(face: NoteFace(item, icon: base?.config?.icon ?? base?.lock?.icon))
                        .aspectRatio(1 / format.ratio, contentMode: .fit)
                }
                VStack(alignment: .leading, spacing: 8) {
                    RecentTitle(item: item, lines: 2)
                    if !excerpt.isEmpty {
                        Text(excerpt)
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.leading)
                            .lineLimit(keepsCover ? 2 : 4)
                    }
                    RecentSource(item: item, parts: parts, sort: sort)
                }
                .padding(.horizontal, padding.width)
                .padding(.vertical, padding.height)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // As tall as the tallest of its line.
            .frame(maxHeight: .infinity, alignment: .top)
            .background(isHovered ? Theme.hover : .clear)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Theme.border, lineWidth: Theme.lineWidth) }
            .contentShape(shape)
        }
    }
}

/// A note of Home or Recent, drawn by `label`, which is told when the
/// pointer is over it: a click opens it, a right click gives its menu, a
/// drag carries it.
struct RecentNoteButton<Label: View>: View {
    @Environment(WindowModel.self) private var window
    let item: BaseItem
    @ViewBuilder let label: (Bool) -> Label
    @State private var isHovered = false

    var body: some View {
        Button {
            window.openNoteFromHome(item)
        } label: {
            label(isHovered)
        }
        .buttonStyle(.pressable)
        .onHover { hovering in
            withAnimation(Theme.motion) { isHovered = hovering }
            window.preload(hovered: hovering ? item : nil)
        }
        .contextMenu { NoteMenu(item: item) }
        .draggable(DragPayload.item(item.id)) { DragPreview(title: item.title, systemImage: item.kind.symbol) }
    }
}

/// A note's title, with what sets it apart (`KindMark`).
struct RecentTitle: View {
    let item: BaseItem
    var lines = 1

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(item.title)
                .font(Font(NoteCard.titleFont(compact: false)))
                .lineLimit(lines)
                .multilineTextAlignment(.leading)
            KindMark(item: item)
        }
    }
}

/// Where a note is, after the base's icon, and when it changed or was made,
/// as Recent's options show them.
struct RecentSource: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem
    let parts: NoteParts
    let sort: HomePrefs.Sort

    var body: some View {
        if parts.base || parts.date {
            HStack(spacing: 4) {
                if parts.base {
                    RecentBase(item: item)
                }
                if parts.base, parts.date { Text(verbatim: "·") }
                if parts.date {
                    Text(sort.date(of: item).compactLabel)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            .font(Theme.small)
            .foregroundStyle(Theme.secondaryText)
            .accessibilityElement(children: .combine)
        }
    }
}

/// The base a note is in, after its icon.
struct RecentBase: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem

    var body: some View {
        HStack(spacing: 5) {
            if let base = model.base(of: item) {
                BaseIcon(base: base, size: 13)
            }
            Text(model.baseName(of: item))
                .lineLimit(1)
        }
    }
}

/// A note's picture filling its place, rounded, in a thin line: nothing in
/// it for a note without a picture. On a card, which has the line, the
/// picture alone, or gray.
struct RecentPicture: View {
    let url: URL?
    let radius: CGFloat
    /// Its shape, as wide as it can be; nil to fill the place it is given.
    var format: CoverFormat?
    /// Without its own line.
    var isInCard = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        HomeCover(url: url) { image in
            let picture = (url == nil && !isInCard ? Color.clear : Theme.fill)
                .overlay(alignment: url.map(PDFCover.isPDF) == true ? .top : .center) {
                    if let image {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                }
            if let format {
                let own = format == .original ? image.map { CoverFormat.originalRatio(width: $0.size.width, height: $0.size.height) } : nil
                picture.aspectRatio(1 / (own ?? format.ratio), contentMode: .fit)
            } else {
                picture
            }
        }
        .clipShape(shape)
        .overlay { if !isInCard { shape.strokeBorder(Theme.border, lineWidth: Theme.lineWidth) } }
        .allowsHitTesting(false)
    }
}
