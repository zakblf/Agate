import SwiftUI
import VaultKit

// Home's recent notes, in a row of cards, and what their own page
// (`RecentScreen`) reads as well.

extension MobileModel {
    /// The open vault's Home settings.
    var homePrefs: HomePrefs {
        get { HomePrefsStore.shared.prefs(for: store?.root.path ?? "") }
        set { HomePrefsStore.shared.set(newValue, for: store?.root.path ?? "") }
    }

    /// The base a note is in; nil for one in none.
    func homeBase(of item: BaseItem) -> SidebarNode? {
        node(id: (item.id as NSString).deletingLastPathComponent)
    }

    /// The cover a note shows in its base's views, else the note itself
    /// when it is a picture or a PDF.
    func homeCoverURL(_ item: BaseItem, loadsWeb: Bool) -> URL? {
        guard let node = homeBase(of: item) else { return nil }
        let config = self.config(of: node)
        let field = config?.views.lazy.compactMap { $0.coverField(in: config) }.first
        return CoverSource.url(for: item, field: field, base: node.url, model: self, loadsWeb: loadsWeb)
    }

    /// What its card shows in the place of a cover, without one.
    func cardFace(of item: BaseItem) -> CardFace {
        CardFace(item, icon: homeBase(of: item).flatMap(baseIcon))
    }

    /// What a recent note says under its title: its base and its date, as
    /// the options show them; nil for neither.
    func noteSource(_ item: BaseItem, _ parts: NoteParts) -> NoteSource? {
        var source = NoteSource()
        if parts.base {
            source.base = baseName(ofItemAt: item.id)
            source.icon = homeBase(of: item).flatMap(baseIcon)
        }
        if parts.date { source.date = homePrefs.sort.date(of: item).compactLabel }
        return source == NoteSource() ? nil : source
    }

    /// What a base's folder shows: its last notes, or its recent ones until
    /// it is read.
    func homeFolder(_ node: SidebarNode, loadsWeb: Bool) -> FolderContent {
        let isOpen = canOpen(node)
        let read = isOpen ? loadedItems(of: node) : []
        let count = noteCount(of: node)
        return FolderContent(
            base: node.url, count: !isOpen ? nil : count == 0 && isIndexing ? "" : String(count),
            color: homePrefs.showsBaseColors ? config(of: node)?.color.flatMap(BaseColor.init) : nil,
            notes: read.isEmpty ? recentItems.filter { homeBase(of: $0)?.id == node.id } : read
        ) { homeCoverURL($0, loadsWeb: loadsWeb) }
    }

    /// The recent notes of a kind: the last changed, or the last made, as
    /// their options sort them.
    func recentNotes(_ kind: RecentKind) -> [BaseItem] {
        let items = switch homePrefs.sort {
        case .modified: recentItems
        case .created:
            Array(allBases.filter(canOpen).flatMap(loadedItems(of:)).filter { !$0.isClosed }
                .sorted { $0.created > $1.created }.prefix(VaultSession.recentLimit))
        }
        return items.filter(kind.holds)
    }
}

// MARK: Recent

/// Opens all the recent notes.
struct HomeRecentTitle: View {
    @Environment(Router.self) private var router

    var body: some View {
        Button {
            router.open(.recent)
        } label: {
            HStack(spacing: 6) {
                Text("Recent")
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            .padding(.horizontal, HomeLook.inset)
            .frame(minHeight: Theme.buttonSize)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The last notes, side by side: the bases' cards, all of one size.
struct HomeRecent: View {
    @Environment(MobileModel.self) private var model
    let prefs: HomePrefs

    /// With a picture, a title and a base.
    static func cardSize(for prefs: HomePrefs) -> CGSize {
        let width = prefs.homeCardSize.width
        let cover = prefs.homeParts.cover ? (width * CGFloat(prefs.homeCoverFormat.ratio)).rounded() : 0
        return CGSize(width: width, height: cover + 73)
    }

    var body: some View {
        let items = model.recentNotes(.all).prefix(10)
        if items.isEmpty {
            HomeSkeleton(size: Self.cardSize(for: prefs))
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items) { item in
                        HomeRecentCard(item: item, parts: prefs.homeParts, format: prefs.homeCoverFormat)
                            .frame(width: prefs.homeCardSize.width)
                    }
                }
                // As tall as what they show, all as the tallest.
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, HomeLook.inset)
            }
            .scrollClipDisabled()
            .dynamicTypeSize(...Theme.cardTypeLimit)
            .animation(Theme.motion, value: items.map(\.id))
            .animation(Theme.motion, value: prefs)
        }
    }
}

/// A recent note on Home, showing what the options say: its picture, or the
/// start of its text on a page, over its title, the start of its text, its base and its date.
private struct HomeRecentCard: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    let item: BaseItem
    let parts: NoteParts
    let format: CoverFormat
    /// A picture that could not be read: the card is as one without.
    @State private var failedCover: URL?

    var body: some View {
        let own = parts.cover ? model.homeCoverURL(item, loadsWeb: loadsWebImages) : nil
        let cover = own == failedCover ? nil : own
        let excerpt = parts.content ? item.plainExcerpt : ""
        let source = model.noteSource(item, parts)
        Button {
            router.open(.note(item.id))
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                if parts.cover {
                    if let cover {
                        CardCover(url: cover, aspect: format.ratio, isWhole: false) { failedCover = cover }
                    } else {
                        CardFaceView(face: model.cardFace(of: item))
                            .aspectRatio(1 / format.ratio, contentMode: .fit)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        KindMark(item: item)
                    }
                    if !excerpt.isEmpty {
                        Text(excerpt)
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.leading)
                            .lineLimit(parts.cover ? 2 : 4)
                    }
                    if let source { SourceLine(source: source).font(.caption) }
                }
                .cardWords()
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .cardOutline()
        }
        .buttonStyle(.pressable)
        .contextMenu { ItemActionButtons(item: item) }
    }
}

/// The cards of the row, in gray, while a vault is read for the first time.
/// It shows only after a moment, so a quick read does not flash it, and
/// breathes slowly unless motion is reduced.
struct HomeSkeleton: View {
    var size = CGSize(width: HomeCardSize.medium.width, height: 156)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    @State private var isDim = false

    var body: some View {
        HStack(spacing: 12) {
            ForEach(0..<4, id: \.self) { _ in
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.fill)
                    .frame(width: size.width, height: size.height)
            }
        }
        .padding(.leading, HomeLook.inset)
        // The last one leaves the screen, as the notes do.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .clipped()
        .opacity(isShown ? (isDim ? 0.55 : 1) : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading recent notes")
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(Theme.motion) { isShown = true }
            guard !reduceMotion else { return }
            // One finite animation at a time, not `repeatForever`: a
            // transition waits for the animations under it to end (see the
            // Mac's HomeSkeleton).
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.9)) { isDim.toggle() }
                try? await Task.sleep(for: .milliseconds(900))
            }
        }
        .transition(.opacity)
    }
}
