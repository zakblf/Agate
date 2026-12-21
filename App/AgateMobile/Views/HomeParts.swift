import SwiftUI
import VaultKit

// Home's favorites as folders and its wall of recent notes, as on the Mac:
// the folders, the wall's layout, its cards and the settings are shared
// (App/Shared); here, the iPhone's pictures, taps and settings sheet.

extension MobileModel {
    /// The open vault's Home settings.
    var homePrefs: HomePrefs {
        get { HomePrefsStore.shared.prefs(for: store?.root.path ?? "") }
        set { HomePrefsStore.shared.set(newValue, for: store?.root.path ?? "") }
    }

    /// The base a note is in.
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
        return Array(items.sorted { $0.modified > $1.modified }.prefix(3))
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

// MARK: Favorites

/// The favorite bases as folders, side by side, scrolling sideways.
struct HomeFolders: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(model.favoriteBases) { node in
                    HomeFolder(node: node)
                }
            }
            .padding(.horizontal, Theme.margin + 4)
        }
        .scrollClipDisabled()
    }
}

extension EnvironmentValues {
    /// Whether a finger rests on a Home folder.
    @Entry var isFolderPressed = false
}

/// A folder opens under the finger, as under the Mac's pointer.
private struct FolderPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.isFolderPressed, configuration.isPressed)
    }
}

/// A favorite base as a folder, at seven tenths of the Mac's, its icon
/// and name under it. A tap opens the base, or asks for its key.
private struct HomeFolder: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let node: SidebarNode

    var body: some View {
        Button {
            router.open(.base(node.id))
        } label: {
            HomeFolderLabel(node: node)
        }
        .buttonStyle(FolderPressStyle())
        .accessibilityLabel(model.displayName(node))
    }
}

private struct HomeFolderLabel: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.isFolderPressed) private var isPressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let node: SidebarNode

    private static let scale: CGFloat = 0.7

    var body: some View {
        let isOpen = model.canOpen(node)
        let notes = isOpen ? model.homeLastNotes(node) : []
        let size = FolderMetrics.size
        VStack(alignment: .leading, spacing: 8) {
            FavoriteFolderArt(count: isOpen ? String(model.noteCount(of: node)) : nil, isOpen: isPressed && !reduceMotion, cardIDs: notes.map(\.id)) { index in
                HomeFolderCard(item: notes[index])
            }
            .animation(reduceMotion ? nil : FolderMetrics.spring, value: isPressed)
            // No gap over the back's tab; drawn smaller than on the Mac.
            .padding(.top, -FolderMetrics.topInset)
            .scaleEffect(Self.scale, anchor: .topLeading)
            .frame(width: size.width * Self.scale, height: (size.height - FolderMetrics.topInset) * Self.scale, alignment: .topLeading)
            HStack(spacing: 5) {
                if isOpen {
                    BaseIcon(color: model.baseColor(node), icon: model.baseIcon(node), size: 13)
                } else {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryText)
                }
                Text(model.displayName(node))
                    .lineLimit(1)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.primary)
            .frame(maxWidth: size.width * Self.scale, alignment: .leading)
            .padding(.leading, 3)
        }
        .contentShape(.rect)
    }
}

/// A note standing in a folder: its picture filling the card, or its
/// title on its shape.
private struct HomeFolderCard: View {
    @Environment(MobileModel.self) private var model
    let item: BaseItem

    var body: some View {
        let size = FolderMetrics.card
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        ZStack(alignment: .topLeading) {
            // The page under the card's gray, so a card hides the ones
            // behind it.
            Theme.page
            Theme.card
            if let url = model.homeCoverURL(item) {
                CoverImage(url: url, maxPixel: 300)
            } else {
                FavoriteShape(title: item.title)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.border, lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.25), radius: 5, y: 3)
    }
}

// MARK: Wall

/// The recent notes in columns, as on the Mac: each in the shortest
/// column, a wide picture across two, holes filled by the pages.
struct HomeWall: View {
    @Environment(MobileModel.self) private var model
    let kind: WallKind
    let prefs: HomePrefs
    /// Each picture's shape, width over height, once it is read.
    @State private var aspects: [String: CGFloat] = [:]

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
                WallLayout(columns: 2, spacing: prefs.spacing) {
                    ForEach(items) { item in
                        HomeWallCard(item: item, prefs: prefs) { aspect in
                            if aspects[item.id] != aspect {
                                withAnimation(Theme.motion) { aspects[item.id] = aspect }
                            }
                        }
                        .transition(.opacity)
                        .layoutValue(key: WallSpan.self, value: (aspects[item.id] ?? 0) >= 0.9 ? 2 : 1)
                        // A page until its picture is read.
                        .layoutValue(key: WallStretches.self, value: aspects[item.id] == nil)
                    }
                }
            }
        }
        .animation(Theme.motion, value: items.map(\.id))
        .animation(Theme.motion, value: prefs)
    }
}

/// A note on the wall: its picture with its words on a rising blur, or a
/// page of its text. It gives a little under a press.
private struct HomeWallCard: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let item: BaseItem
    let prefs: HomePrefs
    let onAspect: (CGFloat) -> Void
    @State private var image: UIImage?
    /// Read again once web images are turned on.
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    var body: some View {
        let url = model.homeCoverURL(item)
        Button {
            router.open(.note(item.id))
        } label: {
            Group {
                // Its page of text until the picture is here, which may
                // still be coming down from iCloud, rather than an empty card.
                if url != nil, let image, image.size.width > 0, image.size.height > 0 {
                    WallPictureArt(
                        image: Image(uiImage: image), aspect: image.size.width / image.size.height,
                        hasCaption: prefs.showsTitle || prefs.showsBase || prefs.showsDate
                    ) {
                        if prefs.showsTitle {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                        }
                        meta.foregroundStyle(.white.opacity(0.7))
                    }
                } else {
                    WallPageArt(item: item, prefs: prefs, isCompact: true) { meta }
                }
            }
            .animation(Theme.motion, value: image != nil)
            .clipShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
            .contentShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
        }
        .buttonStyle(.pressable)
        .contextMenu { ItemActionButtons(item: item) }
        .task(id: "\(loadsWebImages)|\(url?.absoluteString ?? "")") {
            guard let url else { return }
            var loaded = CoverCache.shared.cached(url, maxPixel: 700)
            if loaded == nil { loaded = await CoverCache.shared.load(url, maxPixel: 700) }
            image = loaded
            if let loaded, loaded.size.height > 0 { onAspect(loaded.size.width / loaded.size.height) }
        }
    }

    private var meta: some View {
        let node = model.homeBase(of: item)
        return WallMetaArt(item: item, prefs: prefs, baseName: node.map(model.displayName), size: 11) {
            if let node {
                BaseIcon(color: model.baseColor(node), icon: model.baseIcon(node), size: 10)
            }
        }
    }
}

// MARK: Settings

/// Home's settings, in a sheet as a base's Options: the wall's spacing
/// and sort, whether the favorites show, and what the cards say.
/// Kept for each vault, applied at once.
struct HomeOptionsSheet: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent {
                        HStack(spacing: 10) {
                            Slider(value: binding(\.spacing), in: 8...24, step: 2)
                                .frame(maxWidth: 150)
                            // As the Mac's Text Size: always there,
                            // dimmed at the default.
                            Button {
                                binding(\.spacing).wrappedValue = HomePrefs().spacing
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(Theme.secondaryText)
                            .accessibilityLabel(String(localized: "Reset"))
                            .disabled(model.homePrefs.spacing == HomePrefs().spacing)
                        }
                    } label: {
                        Label("Spacing", systemImage: "arrow.left.and.right")
                    }
                    Picker(selection: binding(\.sort)) {
                        ForEach(HomePrefs.Sort.allCases, id: \.self) { Text($0.title).tag($0) }
                    } label: {
                        Label("Sort By", systemImage: "arrow.up.arrow.down")
                    }
                    Toggle(isOn: binding(\.showsFavorites)) {
                        Label("Show Favorites", systemImage: "star")
                    }
                }
                .listRowBackground(Color.clear)
                Section("Cards Show") {
                    Toggle(isOn: binding(\.showsTitle)) { Label("Title", systemImage: "textformat") }
                    Toggle(isOn: binding(\.showsBase)) { Label("Base", systemImage: "square.stack") }
                    Toggle(isOn: binding(\.showsDate)) { Label("Date", systemImage: "calendar") }
                    Toggle(isOn: binding(\.showsExcerpt)) { Label("Excerpt", systemImage: "text.alignleft") }
                }
                .listRowBackground(Color.clear)
            }
            .panelBackground()
            .labelStyle(.row)
            .tint(Theme.accent)
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    CloseButton { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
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
