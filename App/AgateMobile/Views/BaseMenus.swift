import SwiftUI
import VaultKit

/// What a base or a collection carries while it is dragged on Home, as
/// text.
enum BaseDrag: Equatable {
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

    var text: String {
        switch self {
        case .base(let id): "base:" + id
        case .collection(let name): "collection:" + name
        }
    }
}

/// Favorite, Rename, Icon & Color, its category, Lock Base or Remove
/// Lock, and Move to Trash once confirmed, for a base's context menu and
/// its page's "…" menu.
struct BaseActionButtons: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        let favoriteTitle: String = model.isFavorite(node) ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites")
        Button("Open in New Tab", systemImage: "plus.square.on.square") { model.openInNewTab(.base(node.id)) }
        Divider()
        Button(favoriteTitle, systemImage: model.isFavorite(node) ? "star.slash" : "star") {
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

/// What the menus of the bases and the bar's + ask over the app: a name
/// for something new or renamed, a base's icon, or whether to move it to
/// the Trash.
struct BasePrompts: ViewModifier {
    @Environment(MobileModel.self) private var model
    @State private var name = ""
    /// The last thing asked, whose words stay while the capsule fades.
    @State private var asked: BasePrompt?

    func body(content: Content) -> some View {
        let words = words
        content
            .nameCapsule(
                words.title, isPresented: isAsking(\.asksName), name: $name,
                placeholder: words.placeholder, action: words.action,
                icon: {
                    if case .rename(let id) = asked, let node = model.node(id: id) {
                        BaseIcon(color: model.baseColor(node), icon: model.baseIcon(node), size: 17)
                    }
                }
            ) {
                guard let prompt = model.basePrompt else { return }
                let name = name
                Task { await answer(prompt, name) }
            }
            .sheet(item: Binding(
                get: { if case .icon(let id) = model.basePrompt { IconSheet(baseID: id) } else { nil } },
                set: { if $0 == nil { model.basePrompt = nil } })) { sheet in
                NavigationStack {
                    BaseIconPicker(baseID: sheet.baseID)
                        .navigationTitle("Icon & Color")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                CloseButton { model.basePrompt = nil }
                            }
                        }
                }
                .presentationDetents([.medium, .large])
            }
            .alert(trashTitle, isPresented: isAsking(\.asksToTrash)) {
                Button("Move to Trash", role: .destructive) {
                    guard case .trash(let id) = model.basePrompt, let node = model.node(id: id) else { return }
                    Task { await model.trash(node) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The base and its notes go to the Trash of iCloud Drive.")
            }
            .onChange(of: model.basePrompt) { _, prompt in
                guard let prompt else { return }
                asked = prompt
                name = switch prompt {
                case .rename(let id): model.node(id: id).map(model.displayName) ?? ""
                case .renameCollection(let name): name
                default: ""
                }
            }
    }

    private var words: (title: String, placeholder: String, action: String) {
        let base = String(localized: "Base Name"), collection = String(localized: "Collection Name")
        return switch model.basePrompt ?? asked {
        case .newBase: (String(localized: "New Base"), base, String(localized: "Create"))
        case .newCollection: (String(localized: "New Collection"), collection, String(localized: "Create"))
        case .renameCollection: (String(localized: "Rename Collection"), collection, String(localized: "Rename"))
        default: (String(localized: "Rename Base"), base, String(localized: "Rename"))
        }
    }

    private func answer(_ prompt: BasePrompt, _ name: String) async {
        switch prompt {
        case .newBase: await model.createBase(named: name)
        case .newCollection: await model.createCategory(named: name)
        case .renameCollection(let old): await model.renameCategory(old, to: name)
        case .rename(let id): if let node = model.node(id: id) { await model.renameBase(node, to: name) }
        case .icon, .trash: break
        }
    }

    private var trashTitle: String {
        guard case .trash(let id) = model.basePrompt ?? asked, let node = model.node(id: id) else {
            return String(localized: "Move to the Trash?")
        }
        return String(localized: "Move “\(model.displayName(node))” to the Trash?")
    }

    private func isAsking(_ kind: KeyPath<BasePrompt, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.basePrompt?[keyPath: kind] ?? false },
            set: { if !$0, model.basePrompt?[keyPath: kind] == true { model.basePrompt = nil } })
    }

    private struct IconSheet: Identifiable {
        let baseID: String
        var id: String { baseID }
    }
}
