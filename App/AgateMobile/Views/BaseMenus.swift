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

/// Open in New Tab, Favorite, Rename, Icon, its collection, Lock Base or
/// Remove Lock, and Move to Trash once confirmed: a base's menu, held on
/// Home. Its Options have the same lines.
struct BaseActionButtons: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        Button("Open in New Tab", systemImage: "plus.square.on.square") { model.openInNewTab(.base(node.id)) }
        Divider()
        FavoriteButton(node: node)
        if model.canOpen(node) {
            Button("Rename Base…", systemImage: "pencil") { model.basePrompt = .rename(node.id) }
            Button("Icon…", systemImage: "face.smiling") { model.basePrompt = .icon(node.id) }
        }
        Menu {
            CollectionChoices(node: node)
        } label: {
            Text("Collection")
            if let current = model.category(of: node) { Text(current) }
            Image(systemName: "rectangle.stack")
        }
        LockButtons(node: node)
        Divider()
        Button("Move to Trash…", systemImage: "trash", role: .destructive) {
            model.basePrompt = .trash(node.id)
        }
    }
}

struct FavoriteButton: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        let isFavorite = model.isFavorite(node)
        let title: String = isFavorite ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites")
        Button(title, systemImage: isFavorite ? "star.slash" : "star") {
            Task { await model.toggleFavorite(node) }
        }
    }
}

/// Lock Base, or what a locked one has: opening or closing it for now, and
/// Remove Lock. From Options, once they are closed, as each may ask for
/// something.
struct LockButtons: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        switch node.kind {
        case .base:
            Button("Lock Base", systemImage: "lock") {
                run { await model.lock(node) }
            }
        case .lockedBase:
            if model.canOpen(node) {
                Button("Lock Base Now", systemImage: "lock") {
                    run { model.relock(node) }
                }
            } else {
                Button("Unlock", systemImage: "lock.open") {
                    run { await model.unlock(node) }
                }
            }
            Button("Remove Lock", systemImage: "lock.open") {
                run { await model.removeLock(from: node) }
            }
        case .category:
            EmptyView()
        }
    }

    private func run(_ action: @escaping @MainActor () async -> Void) {
        model.options.close { Task { await action() } }
    }
}

/// The collections a base can be in, the one it is in checked, after one
/// to make.
struct CollectionChoices: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        Button("New Collection…", systemImage: "plus") { model.basePrompt = .newCollection(with: node.id) }
        Picker("Collection", selection: Binding(
            get: { model.category(of: node) },
            set: { category in Task { await model.setCategory(category, of: node) } }
        )) {
            Text("None").tag(String?.none)
            ForEach(model.categoryNames, id: \.self) { name in
                Text(name).tag(String?.some(name))
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

/// What the menus of the bases and the bar's + ask over the app: a name
/// for something new or renamed, a base's icon, or whether to move it to
/// the Trash, or to delete a view. Once on the app, and once on the sheet
/// of Options, which is what they show over while it is open.
struct BasePrompts: ViewModifier {
    @Environment(MobileModel.self) private var model
    var isOverOptions = false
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
                        BaseIcon(icon: model.baseIcon(node), size: 17)
                    }
                    if case .renameView(let id, let base) = asked, let view = findView(id, of: base) {
                        IconGlyph(icon: view.iconChoice)
                    }
                }
            ) {
                guard let prompt = model.basePrompt else { return }
                let name = name
                Task { await answer(prompt, name) }
            }
            .sheet(item: Binding(
                get: { if isActive, case .icon(let id) = model.basePrompt { IconSheet(baseID: id) } else { nil } },
                set: { if $0 == nil, isActive { model.basePrompt = nil } })) { sheet in
                NavigationStack {
                    BaseIconPicker(baseID: sheet.baseID)
                        .navigationTitle("Icon")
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
                    guard case .trash(let id) = asked, let node = model.node(id: id) else { return }
                    Task { await model.trash(node) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The base and its notes go to the Trash of iCloud Drive.")
            }
            .alert(deleteViewTitle, isPresented: isAsking(\.asksToDeleteView)) {
                Button("Delete View", role: .destructive) {
                    guard case .deleteView(let id, let base) = asked, let node = model.node(id: base) else { return }
                    Task { await model.deleteView(id, of: node) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its notes stay in the base.")
            }
            .onChange(of: model.basePrompt) { _, prompt in
                guard let prompt else { return }
                asked = prompt
                name = switch prompt {
                case .rename(let id): model.node(id: id).map(model.displayName) ?? ""
                case .renameCollection(let name): name
                case .renameView(let id, let base): findView(id, of: base)?.name ?? ""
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
        case .renameView: (String(localized: "Rename View"), String(localized: "View Name"), String(localized: "Rename"))
        default: (String(localized: "Rename Base"), base, String(localized: "Rename"))
        }
    }

    private func answer(_ prompt: BasePrompt, _ name: String) async {
        switch prompt {
        case .newBase: await model.createBase(named: name)
        case .newCollection(let base):
            await model.createCategory(named: name)
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if let base, let node = model.node(id: base), model.categoryNames.contains(name) {
                await model.setCategory(name, of: node)
            }
        case .renameCollection(let old): await model.renameCategory(old, to: name)
        case .rename(let id): if let node = model.node(id: id) { await model.renameBase(node, to: name) }
        case .renameView(let id, let base): if let node = model.node(id: base) { await model.renameView(id, of: node, to: name) }
        case .icon, .trash, .deleteView: break
        }
    }

    private var trashTitle: String {
        guard case .trash(let id) = model.basePrompt ?? asked, let node = model.node(id: id) else {
            return String(localized: "Move to the Trash?")
        }
        return String(localized: "Move “\(model.displayName(node))” to the Trash?")
    }

    private var deleteViewTitle: String {
        guard case .deleteView(let id, let base) = model.basePrompt ?? asked, let view = findView(id, of: base) else {
            return String(localized: "Delete the view?")
        }
        return String(localized: "Delete the view “\(view.name)”?")
    }

    private func findView(_ id: String, of base: String) -> ViewConfig? {
        model.node(id: base).flatMap(model.config(of:))?.views.first { $0.id == id }
    }

    private var isActive: Bool { isOverOptions == (model.options.subject != nil) }

    private func isAsking(_ kind: KeyPath<BasePrompt, Bool>) -> Binding<Bool> {
        Binding(
            get: { isActive && (model.basePrompt?[keyPath: kind] ?? false) },
            set: { if !$0, isActive, model.basePrompt?[keyPath: kind] == true { model.basePrompt = nil } })
    }

    private struct IconSheet: Identifiable {
        let baseID: String
        var id: String { baseID }
    }
}
