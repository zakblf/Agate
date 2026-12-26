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
    func homeCoverURL(_ item: BaseItem) -> URL? {
        guard let node = homeBase(of: item) else { return nil }
        let config = self.config(of: node)
        let field = config?.views.lazy.compactMap { $0.cover ?? $0.rowImage(in: config) }.first
        return CoverSource.url(for: item, field: field, base: node.url, model: self)
    }

    /// The same, none while it is on the web and web images are off, rather
    /// than an empty picture.
    func recentCover(_ item: BaseItem, loadsWeb: Bool) -> URL? {
        homeCoverURL(item).flatMap { $0.isFileURL || loadsWeb ? $0 : nil }
    }

    /// What a recent note says under its title: its base and its date, as
    /// Recent's options show them; nil for neither.
    func noteSource(_ item: BaseItem, _ prefs: HomePrefs, showsDate: Bool = true) -> NoteSource? {
        var source = NoteSource()
        if prefs.showsBase {
            source.base = baseName(ofItemAt: item.id)
            source.icon = homeBase(of: item).flatMap(baseIcon)
        }
        if prefs.showsDate, showsDate {
            source.date = (prefs.sort == .created ? item.created : item.modified).compactLabel
        }
        return source == NoteSource() ? nil : source
    }

    /// A base's last three notes, the last changed first; its recent ones
    /// until the base is read.
    func homeLastNotes(_ node: SidebarNode) -> [BaseItem] {
        let read = loadedItems(of: node)
        let items = read.isEmpty ? recentItems.filter { homeBase(of: $0)?.id == node.id } : read
        // One pass: Home asks it of every base on screen.
        var last: [BaseItem] = []
        for item in items where last.count < 3 || item.modified > last[2].modified {
            last.insert(item, at: last.firstIndex { $0.modified < item.modified } ?? last.endIndex)
            if last.count > 3 { last.removeLast() }
        }
        return last
    }

    /// The recent notes of a kind: the last changed, or the last made, as
    /// their options sort them.
    func recentNotes(_ kind: WallKind) -> [BaseItem] {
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

    static let size = CGSize(width: 148, height: 156)
    /// Taller with the text.
    @ScaledMetric private var height = HomeRecent.size.height

    var body: some View {
        let items = model.recentNotes(.all).prefix(10)
        if items.isEmpty {
            HomeSkeleton()
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { item in
                        HomeRecentCard(item: item, prefs: prefs)
                            .frame(width: Self.size.width, height: height)
                    }
                }
                .padding(.horizontal, HomeLook.inset)
            }
            .scrollClipDisabled()
            .frame(height: height)
            .dynamicTypeSize(...Theme.cardTypeLimit)
            .animation(Theme.motion, value: items.map(\.id))
            .animation(Theme.motion, value: prefs)
        }
    }
}

/// A recent note on Home: its picture over its title, or its title and the
/// start of its text, its base at the foot. Too narrow for a date as well.
private struct HomeRecentCard: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    let item: BaseItem
    let prefs: HomePrefs

    var body: some View {
        let cover = model.recentCover(item, loadsWeb: loadsWebImages)
        let source = model.noteSource(item, prefs, showsDate: false)
        Button {
            router.open(.note(item.id))
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                if let cover {
                    CoverImage(url: cover)
                        .clipShape(.rect(cornerRadius: Theme.coverRadius, style: .continuous))
                        .padding([.horizontal, .top], 8)
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(cover == nil ? 2 : 1)
                            .multilineTextAlignment(.leading)
                        KindMark(item: item)
                    }
                    if cover == nil {
                        // What the title and the base leave.
                        Text(prefs.showsExcerpt ? item.plainExcerpt : "")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    if let source { SourceLine(source: source).font(.caption) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    @State private var isDim = false

    var body: some View {
        HStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.fill)
                    .frame(width: HomeRecent.size.width, height: HomeRecent.size.height)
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
