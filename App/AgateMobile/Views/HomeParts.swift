import SwiftUI
import VaultKit

// Home's recent notes, in a row on Home and on a wall of their own, and its
// options. The wall's layout, the cards and the settings are shared with
// the Mac (App/Shared); here, the iPhone's pictures and taps.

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
        return CoverSource.url(for: item, field: config(of: node)?.views.first { $0.cover != nil }?.cover, base: node.url, model: self)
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

    /// The notes the wall shows for a kind: the last changed, or the last
    /// made, as Home's settings sort them.
    func homeWallItems(_ kind: WallKind) -> [BaseItem] {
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

/// The last notes, side by side.
struct HomeRecent: View {
    @Environment(MobileModel.self) private var model
    let prefs: HomePrefs

    static let height: CGFloat = 160
    /// A page of text's width; a picture keeps its own shape.
    static let pageWidth: CGFloat = 126

    /// A picture's width at the row's height: its own shape, from a book's
    /// cover to a film's 16:9. Past those, its sides are cut.
    static func width(of shape: CGFloat) -> CGFloat {
        min(max(height * shape, 100), height * 16 / 9)
    }

    var body: some View {
        let items = model.homeWallItems(.all).prefix(10)
        if items.isEmpty {
            HomeSkeleton(isRow: true)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { item in
                        HomeWallCard(item: item, prefs: cardPrefs, isInRow: true)
                    }
                }
                .padding(.horizontal, HomeLook.inset)
            }
            .scrollClipDisabled()
            .frame(height: Self.height)
            // Those of the page Recent opens, before it does.
            .task(id: model.recentItems.map(\.id)) {
                await CoverCache.shared.readShapes(of: model.homeWallItems(.all).compactMap(model.homeCoverURL))
            }
            .animation(Theme.motion, value: items.map(\.id))
            .animation(Theme.motion, value: prefs)
        }
    }

    /// Too narrow for a date beside the base's name.
    private var cardPrefs: HomePrefs {
        var prefs = prefs
        prefs.showsDate = false
        return prefs
    }
}

/// The shape the notes take once they are read, in gray, while a vault is
/// read for the first time: a row on Home, two columns on their page. It
/// shows only after a moment, so a quick read does not flash it, and
/// breathes slowly unless motion is reduced.
struct HomeSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var isRow = false
    @State private var isShown = false
    @State private var isDim = false

    var body: some View {
        Group {
            if isRow {
                HStack(spacing: 12) {
                    ForEach(0..<3, id: \.self) { _ in
                        card(HomeRecent.height)
                            .frame(width: HomeRecent.pageWidth)
                    }
                }
                .padding(.leading, HomeLook.inset)
                // The last one leaves the screen, as the notes do.
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
            } else {
                HStack(alignment: .top, spacing: 12) {
                    column([150, 210, 120])
                    column([220, 130, 180])
                }
            }
        }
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

    private func column(_ heights: [CGFloat]) -> some View {
        VStack(spacing: 12) {
            ForEach(Array(heights.enumerated()), id: \.offset) { _, height in card(height) }
        }
    }

    private func card(_ height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
            .fill(Theme.fill)
            .frame(height: height)
    }
}

// MARK: Wall

/// The recent notes in columns, as on the Mac: each in the shortest
/// column, a wide picture across two, holes filled by the pages.
struct HomeWall: View {
    @Environment(MobileModel.self) private var model
    let kind: WallKind
    let prefs: HomePrefs
    /// The shapes, width over height, of the pictures whose shape was not
    /// known before they were read, as those of the web.
    @State private var aspects: [String: CGFloat] = [:]
    /// The first notes alone while the page slides in, more than it shows:
    /// all at once held it up.
    @State private var isWhole = false

    private static let first = 12

    var body: some View {
        let items = model.homeWallItems(kind)
        Group {
            if items.isEmpty {
                Text(kind.emptyMessage)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 30)
            } else {
                // Two columns: an iPhone holds no more.
                WallLayout(columns: 2, spacing: HomePrefs().spacing) {
                    ForEach(isWhole ? items : Array(items.prefix(Self.first))) { item in
                        let shape = aspects[item.id] ?? model.homeCoverURL(item).flatMap(CoverCache.shared.shape(of:))
                        HomeWallCard(item: item, prefs: prefs) { aspect in
                            if shape == nil {
                                withAnimation(Theme.motion) { aspects[item.id] = aspect }
                            }
                        }
                        .transition(.opacity)
                        .layoutValue(key: WallSpan.self, value: (shape ?? 0) >= 0.9 ? 2 : 1)
                        // A page until its picture is read.
                        .layoutValue(key: WallStretches.self, value: shape == nil)
                    }
                }
            }
        }
        .animation(Theme.motion, value: items.map(\.id))
        .animation(Theme.motion, value: prefs)
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            isWhole = true
        }
    }
}

/// A recent note: its picture with its words on a rising blur, or a page
/// of its text. It gives a little under a press.
private struct HomeWallCard: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let item: BaseItem
    let prefs: HomePrefs
    /// In Home's row, where every card has the same height; as tall as
    /// what it shows on the wall.
    var isInRow = false
    var onAspect: (CGFloat) -> Void = { _ in }
    @State private var loaded: UIImage?
    /// Read again once web images are turned on.
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    var body: some View {
        let url = model.homeCoverURL(item)
        // At once when it is already in memory: the row does not shift.
        let image = url.flatMap { loaded ?? CoverCache.shared.cached($0, maxPixel: 700) }
            .flatMap { $0.size.width > 0 && $0.size.height > 0 ? $0 : nil }
        // Known before the picture is here, it already has its place.
        let shape = image.map { $0.size.width / $0.size.height } ?? url.flatMap(CoverCache.shared.shape(of:))
        Button {
            router.open(.note(item.id))
        } label: {
            Group {
                // Its page of text until the picture is here, which may
                // still be coming down from iCloud, rather than an empty card.
                if let image {
                    WallPictureArt(
                        image: Image(uiImage: image), aspect: shape ?? 1,
                        hasCaption: prefs.showsTitle || prefs.showsBase || prefs.showsDate
                    ) {
                        if prefs.showsTitle {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                        }
                        meta.foregroundStyle(.white.opacity(0.7))
                    }
                } else if let shape {
                    Theme.fill
                        .aspectRatio(shape, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    WallPageArt(item: item, prefs: prefs, isCompact: true, isCut: isInRow) { meta }
                }
            }
            .frame(
                width: isInRow ? shape.map(HomeRecent.width(of:)) ?? HomeRecent.pageWidth : nil,
                height: isInRow ? HomeRecent.height : nil)
            .animation(Theme.motion, value: image != nil)
            .clipShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
            // A page of a PDF, white, shows its edge on the white page.
            .overlay {
                if image != nil {
                    RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: Theme.hairline)
                }
            }
            .contentShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
        }
        .buttonStyle(.pressable)
        .contextMenu { ItemActionButtons(item: item) }
        .task(id: "\(loadsWebImages)|\(url?.absoluteString ?? "")") {
            guard let url else {
                loaded = nil
                return
            }
            loaded = await CoverCache.shared.load(url, maxPixel: 700)
            if let loaded, loaded.size.height > 0 { onAspect(loaded.size.width / loaded.size.height) }
        }
    }

    private var meta: some View {
        let node = model.homeBase(of: item)
        return WallMetaArt(item: item, prefs: prefs, baseName: model.baseName(ofItemAt: item.id), size: 11) {
            if let node {
                BaseIcon(color: model.baseColor(node), icon: model.baseIcon(node), size: 10)
            }
        }
    }
}

// MARK: Options

/// Home's options, in the panel under their button: the folders' columns,
/// how the recent notes are sorted, whether they show, and what their cards
/// say. Kept for each vault, applied at once.
struct HomeOptions: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        PanelPickerLine(symbol: "square.grid.3x2", title: String(localized: "Columns"), options: [2, 3],
                        selection: binding(\.folderColumns)) { "\($0)" }
        PanelPickerLine(symbol: "arrow.up.arrow.down", title: String(localized: "Sort By"), options: HomePrefs.Sort.allCases,
                        selection: binding(\.sort)) { $0.title }
        PanelToggleLine(symbol: "clock", title: String(localized: "Show Recent"), isOn: binding(\.showsRecent))
        PanelDivider()
        PanelSection(title: String(localized: "Cards Show"))
            .padding(.top, -10)
        PanelToggleLine(symbol: "textformat", title: String(localized: "Title"), isOn: binding(\.showsTitle))
        PanelToggleLine(symbol: "square.stack", title: String(localized: "Base"), isOn: binding(\.showsBase))
        PanelToggleLine(symbol: "calendar", title: String(localized: "Date"), isOn: binding(\.showsDate))
        PanelToggleLine(symbol: "text.alignleft", title: String(localized: "Excerpt"), isOn: binding(\.showsExcerpt))
    }

    private func binding<Value>(_ path: WritableKeyPath<HomePrefs, Value>) -> Binding<Value> {
        Binding(
            get: { model.homePrefs[keyPath: path] },
            set: { value in
                var prefs = model.homePrefs
                prefs[keyPath: path] = value
                withAnimation(Theme.motion) { model.homePrefs = prefs }
            })
    }
}
