import SwiftUI
import VaultKit

/// The bases of the vault, those in no category first, then each
/// category under its name, like the Mac sidebar: each group in a gray
/// panel, as Home's recent notes.
struct BasesTab: View {
    @Environment(MobileModel.self) private var model
    @State private var router = Router(path: SnapshotMode.basesPath)
    @State private var newFolderKind: SidebarNode.Kind?
    @State private var newFolderName = ""

    var body: some View {
        NavigationStack(path: $router.path) {
            BasesPage { kind in
                newFolderName = ""
                newFolderKind = kind
            }
            .refreshable { await model.reloadEverything() }
            .toolbar(.hidden, for: .navigationBar)
            .agateDestinations()
            .nameCapsule(
                newFolderTitle,
                isPresented: Binding(get: { newFolderKind != nil }, set: { if !$0 { newFolderKind = nil } }),
                name: $newFolderName,
                placeholder: newFolderKind == .category ? String(localized: "Collection Name") : String(localized: "Base Name"),
                action: String(localized: "Create")
            ) {
                let name = newFolderName
                let kind = newFolderKind
                Task {
                    if kind == .category {
                        await model.createCategory(named: name)
                    } else {
                        await model.createBase(named: name)
                    }
                }
            }
        }
        .environment(router)
    }

    private var newFolderTitle: String {
        newFolderKind == .category ? String(localized: "New Collection") : String(localized: "New Base")
    }
}

/// The Bases page, apart from its navigation: search shows it blurred
/// behind its results.
struct BasesPage: View {
    @Environment(MobileModel.self) private var model
    /// Asks for the name of a new base or collection.
    var newFolder: (SidebarNode.Kind) -> Void = { _ in }

    /// The bases in no category, then each category with its bases, each
    /// group in its own glass panel.
    private var groups: [(category: SidebarNode?, bases: [SidebarNode])] {
        var groups: [(category: SidebarNode?, bases: [SidebarNode])] = []
        for node in model.sidebar {
            if node.kind == .category {
                groups.append((node, node.children))
            } else if let last = groups.last, last.category == nil {
                groups[groups.count - 1].bases.append(node)
            } else {
                groups.append((nil, [node]))
            }
        }
        return groups
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageHeader(title: String(localized: "Bases")) {
                    Menu {
                        Button("New Base", systemImage: "square.stack.3d.up") { newFolder(.base) }
                        Button("New Collection", systemImage: "rectangle.stack.badge.plus") { newFolder(.category) }
                    } label: {
                        RoundIcon(systemImage: "plus")
                    }
                    .accessibilityLabel("New")
                }
                SyncIndicator()
                    .padding(.horizontal, Theme.margin + 4)
                    .padding(.top, 10)
                list
                    .padding(.horizontal, Theme.margin)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
            }
        }
        .background(Theme.page)
    }

    @ViewBuilder
    private var list: some View {
        let groups = self.groups
        if groups.isEmpty {
            EmptyState(
                systemImage: "square.stack",
                message: String(localized: "No bases yet."),
                actionTitle: String(localized: "New Base")
            ) {
                newFolder(.base)
            }
            .padding(.top, 24)
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                    if let category = group.category {
                        CategoryRow(node: category)
                            .padding(.top, index == 0 ? 4 : 14)
                    }
                    if !group.bases.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(group.bases) { node in
                                BaseRow(node: node)
                                    .overlay(alignment: .top) {
                                        if node.id != group.bases.first?.id {
                                            Rectangle()
                                                .fill(Theme.border)
                                                .frame(height: Theme.hairline)
                                                .padding(.leading, 50)
                                                .padding(.trailing, 14)
                                        }
                                    }
                            }
                        }
                        .padding(.vertical, 4)
                        .cardBackground(Theme.groupRadius)
                        .padding(.top, group.category == nil && index == 0 ? 4 : 0)
                    }
                }
            }
        }
    }
}

/// A category's name over its bases. Deleting it keeps them, in no
/// category.
private struct CategoryRow: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var isTargeted = false

    var body: some View {
        HStack(spacing: 8) {
            SectionTitle(node.name)
            Spacer()
        }
        .padding(.horizontal, 6)
        .frame(minHeight: 34)
        .background(isTargeted ? Theme.accentFill : .clear, in: .capsule)
        .contentShape(.rect)
        // Dragged to reorder the collections; a base dropped here goes
        // last in it, a collection before it.
        .draggable(BaseDrag.text(collection: node.name))
        .onDrop(of: [.plainText], delegate: MoveDrop(isTargeted: $isTargeted) { [model, node] text in
            switch BaseDrag(text) {
            case .base(let id): Task { await model.placeBase(id, before: nil, in: node.name) }
            case .collection(let name): Task { await model.moveCategory(name, before: node.name) }
            case nil: break
            }
        })
        .contextMenu {
            Button("Rename Collection…", systemImage: "pencil") { isRenaming = true }
            Divider()
            Button("Delete Collection", systemImage: "minus.circle", role: .destructive) {
                Task { await model.deleteCategory(node.name) }
            }
        }
        .nameCapsule(
            String(localized: "Rename Collection"), isPresented: $isRenaming, name: $newName,
            placeholder: String(localized: "Collection Name"), action: String(localized: "Rename")
        ) {
            let name = newName
            Task { await model.renameCategory(node.name, to: name) }
        }
        .onChange(of: isRenaming) { _, renaming in if renaming { newName = node.name } }
    }
}

private struct BaseRow: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let node: SidebarNode
    @State private var isTargeted = false

    var body: some View {
        Button {
            router.open(.base(node.id))
        } label: {
            HStack(spacing: 12) {
                // A locked base keeps its icon, kept in clear beside it:
                // the padlock takes the place of its count.
                BaseIcon(color: model.baseColor(node), icon: model.baseIcon(node), size: 17)
                    .frame(width: 22)
                Text(model.displayName(node))
                    .font(.callout.weight(.medium))
                    .foregroundStyle(model.canOpen(node) ? Color.primary : Theme.secondaryText)
                    .nameLines()
                if model.isFavorite(node) {
                    Image(systemName: "sparkle")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 4)
                if !model.canOpen(node) {
                    Image(systemName: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.tertiaryText)
                        .accessibilityLabel("Locked")
                } else if node.kind == .base {
                    Text("\(model.noteCount(of: node))")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.tertiaryText)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 50)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(isTargeted ? Theme.accentFill : .clear)
        // Dragged to another place among the bases, or into a
        // collection; a base dropped here goes just before it.
        .draggable(BaseDrag.text(base: node.id)) {
            HStack(spacing: 10) {
                BaseIcon(color: model.baseColor(node), icon: model.baseIcon(node), size: 17)
                Text(model.displayName(node))
                    .font(.callout.weight(.medium))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .cardBackground(Theme.cardRadius)
        }
        .onDrop(of: [.plainText], delegate: MoveDrop(isTargeted: $isTargeted) { [model, node] text in
            if case .base(let id) = BaseDrag(text) {
                Task { await model.placeBase(id, before: node, in: nil) }
            }
        })
        .contextMenu {
            BaseActionButtons(node: node)
        }
    }
}

/// What a base or a collection carries while it is dragged on the Bases
/// page, as text.
enum BaseDrag {
    case base(String)
    case collection(String)

    init?(_ text: String) {
        if text.hasPrefix("base:") {
            self = .base(String(text.dropFirst(5)))
        } else if text.hasPrefix("collection:") {
            self = .collection(String(text.dropFirst(11)))
        } else {
            return nil
        }
    }

    static func text(base id: String) -> String { "base:" + id }
    static func text(collection name: String) -> String { "collection:" + name }
}

/// Favorite, Rename, Icon & Color, its category, Lock Base or Remove
/// Lock, and Move to Trash once confirmed, for a base's context menu and
/// its page's "…" menu.
struct BaseActionButtons: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        let favoriteTitle: String = model.isFavorite(node) ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites")
        Button(favoriteTitle, systemImage: "sparkle") {
            Task { await model.toggleFavorite(node) }
        }
        if model.canOpen(node) {
            Divider()
            Button("Rename Base…", systemImage: "pencil") { model.basePrompt = .rename(node.id) }
            Button("Icon & Color…", systemImage: "face.smiling") { model.basePrompt = .icon(node.id) }
        }
        CategoryPicker(node: node)
        switch node.kind {
        case .base:
            Button("Lock Base", systemImage: "lock") {
                Task { await model.lock(node) }
            }
        case .lockedBase:
            if model.canOpen(node) {
                Button("Lock Base Now", systemImage: "lock") { model.relock(node) }
            } else {
                Button("Unlock", systemImage: "lock.open") {
                    Task { await model.unlock(node) }
                }
            }
            Button("Remove Lock", systemImage: "lock.open") {
                Task { await model.removeLock(from: node) }
            }
        case .category:
            EmptyView()
        }
        Divider()
        Button("Move to Trash…", systemImage: "trash", role: .destructive) {
            model.basePrompt = .trash(node.id)
        }
    }
}

/// The category of a base, picked in a submenu.
private struct CategoryPicker: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        let current = model.category(of: node)
        Menu {
            Picker("Collection", selection: Binding(
                get: { current },
                set: { category in Task { await model.setCategory(category, of: node) } }
            )) {
                Text("None").tag(String?.none)
                ForEach(model.categoryNames, id: \.self) { name in
                    Text(name).tag(String?.some(name))
                }
            }
        } label: {
            Label("Collection", systemImage: "rectangle.stack")
        }
    }
}

/// What a base's menus ask over the app: its new name, its icon, or
/// whether to move it to the Trash.
struct BasePrompts: ViewModifier {
    @Environment(MobileModel.self) private var model
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .nameCapsule(
                String(localized: "Rename Base"), isPresented: isAsking { if case .rename = $0 { true } else { false } }, name: $name,
                placeholder: String(localized: "Base Name"), action: String(localized: "Rename"),
                icon: {
                    if let id = model.basePrompt?.baseID, let node = model.node(id: id) {
                        BaseIcon(color: model.baseColor(node), icon: model.baseIcon(node), size: 17)
                    }
                }
            ) {
                guard let id = model.basePrompt?.baseID, let node = model.node(id: id) else { return }
                let newName = name
                Task { await model.renameBase(node, to: newName) }
            }
            .sheet(item: Binding(
                get: { if case .icon(let id) = model.basePrompt { IconSheet(baseID: id) } else { nil } },
                set: { if $0 == nil { model.basePrompt = nil } })) { sheet in
                NavigationStack {
                    BaseIconPicker(baseID: sheet.baseID)
                        .navigationTitle("Icon & Color")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                CloseButton { model.basePrompt = nil }
                            }
                        }
                }
                .presentationDetents([.medium, .large])
            }
            .alert(
                trashTitle, isPresented: isAsking { if case .trash = $0 { true } else { false } }
            ) {
                Button("Move to Trash", role: .destructive) {
                    guard let id = model.basePrompt?.baseID, let node = model.node(id: id) else { return }
                    Task { await model.trash(node) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The base and its notes go to the Trash of iCloud Drive.")
            }
            .onChange(of: model.basePrompt) { _, prompt in
                if case .rename(let id) = prompt, let node = model.node(id: id) { name = model.displayName(node) }
            }
    }

    private var trashTitle: String {
        guard let id = model.basePrompt?.baseID, let node = model.node(id: id) else { return String(localized: "Move to the Trash?") }
        return String(localized: "Move “\(model.displayName(node))” to the Trash?")
    }

    private func isAsking(_ matches: @escaping (BasePrompt) -> Bool) -> Binding<Bool> {
        Binding(
            get: { model.basePrompt.map(matches) ?? false },
            set: { if !$0, model.basePrompt.map(matches) == true { model.basePrompt = nil } })
    }

    private struct IconSheet: Identifiable {
        let baseID: String
        var id: String { baseID }
    }
}
