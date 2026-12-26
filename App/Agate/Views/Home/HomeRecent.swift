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
                LazyHStack(spacing: 14) {
                    ForEach(notes) { item in
                        RecentCard(item: item, prefs: prefs)
                            .frame(width: 196)
                    }
                }
                .padding(.horizontal, HomeLook.inset)
            }
            .scrollIndicators(.never)
            // A card grown under the pointer is not cut.
            .scrollClipDisabled()
            .frame(height: 156)
            .animation(Theme.motion, value: notes.map(\.id))
        }
    }
}

/// A recent note as a card: its picture over its title, or its title and
/// the start of its text, then its base, and its date where there is room.
struct RecentCard: View {
    @Environment(AppModel.self) private var model
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    let item: BaseItem
    let prefs: HomePrefs
    var showsDate = false

    var body: some View {
        let cover = model.homeCoverURL(item, loadsWeb: loadsWebImages)
        RecentNoteButton(item: item) { isHovered in
            VStack(alignment: .leading, spacing: 0) {
                if let cover {
                    RecentPicture(url: cover, radius: Theme.coverRadius)
                        .padding([.horizontal, .top], 8)
                }
                VStack(alignment: .leading, spacing: 5) {
                    RecentTitle(item: item, lines: cover == nil ? 2 : 1)
                    if cover == nil {
                        // What the title and the base leave.
                        Text(prefs.showsExcerpt ? item.plainExcerpt : "")
                            .font(Theme.small)
                            .lineSpacing(2)
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    RecentSource(item: item, prefs: prefs, showsDate: showsDate)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .cardOutline()
            .scaleEffect(isHovered ? 1.02 : 1)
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

/// A note's title, with what sets it apart (`KindMark`).
struct RecentTitle: View {
    let item: BaseItem
    var lines = 1

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(item.title)
                .font(.system(size: 14, weight: .semibold))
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
    let prefs: HomePrefs
    var showsDate = true

    var body: some View {
        let showsDate = prefs.showsDate && showsDate
        if prefs.showsBase || showsDate {
            HStack(spacing: 4) {
                if prefs.showsBase {
                    RecentBase(item: item)
                }
                if prefs.showsBase, showsDate { Text(verbatim: "·") }
                if showsDate {
                    Text((prefs.sort == .created ? item.created : item.modified).compactLabel)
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
                IconImage(icon: base.homeIcon, style: AnyShapeStyle(.secondary), size: 13)
            }
            Text(model.baseName(of: item))
                .lineLimit(1)
        }
    }
}

/// A note's picture filling its place, rounded; a PDF, whose paper is as
/// white as the page, keeps its edge.
struct RecentPicture: View {
    let url: URL
    let radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        HomeCover(url: url) { image in
            Theme.fill
                .overlay(alignment: PDFCover.isPDF(url) ? .top : .center) {
                    if let image {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                }
        }
        .clipShape(shape)
        .overlay { if PDFCover.isPDF(url) { shape.strokeBorder(Theme.border, lineWidth: Theme.lineWidth) } }
        .allowsHitTesting(false)
    }
}

extension View {
    /// What a note's card is drawn on: the page's own color inside a thin
    /// line, as the views' cards (`NoteCard`).
    func cardOutline() -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return background(Theme.page)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Theme.border, lineWidth: Theme.lineWidth) }
            .contentShape(shape)
    }
}
