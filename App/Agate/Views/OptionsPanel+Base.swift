import SwiftUI
import VaultKit

/// A base's options, the first page: the view it shows, then its views,
/// fields and templates, then the base itself.
struct BasePage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode

    var body: some View {
        OptionsForm {
            if base.isOpen {
                let config = base.config
                if let view = window.currentView {
                    OptionsSection {
                        PageLine(title: view.name, value: String(localized: "Current View"), page: .view) {
                            IconImage(icon: view.iconChoice, style: AnyShapeStyle(Theme.secondaryText), size: 14)
                        }
                    }
                }
                OptionsSection {
                    PageLine(String(localized: "Views"), symbol: "square.stack", value: count(max(config?.views.count ?? 0, 1)), page: .views)
                    // An iPhone can show them in a menu too; here, that is
                    // their icons.
                    PickLine(
                        title: String(localized: "Show Views As"), symbol: "rectangle.split.3x1", values: [ViewTabsStyle.names, .icons],
                        selection: Binding(
                            get: { (config?.viewTabs ?? .names) == .names ? .names : .icons },
                            set: { style in model.updateConfig(of: base) { $0.viewTabs = style == .names ? nil : style } })) { $0.title }
                    PageLine(String(localized: "Fields"), symbol: "list.bullet.rectangle", value: count(config?.fields.count), page: .baseFields)
                    if let pictures = config?.shownPictures, !pictures.isEmpty {
                        PickLine(
                            title: String(localized: "Note Banner"), symbol: "photo", values: BannerStyle.allCases,
                            selection: Binding(
                                get: { config?.bannerStyle ?? .whole },
                                set: { style in model.updateConfig(of: base) { $0.bannerStyle = style } })) { $0.title }
                        if pictures.count > 1, config?.bannerField != nil {
                            FieldPickLine(
                                title: String(localized: "Banner Image"), symbol: "photo.stack", allowsNone: false, fields: pictures,
                                selection: Binding(
                                    get: { config?.bannerField },
                                    set: { id in model.updateConfig(of: base) { $0.banner = id } }))
                        }
                    }
                    PageLine(String(localized: "Note Templates"), symbol: "doc.text", value: count(config?.templates.count), page: .template)
                }
                OptionsSection {
                    Toggle("Favorite", systemImage: "star", isOn: Binding(
                        get: { model.isFavorite(base) }, set: { _ in model.toggleFavorite(base) }))
                    ActionLine(String(localized: "Rename Base…"), symbol: "pencil") {
                        close { model.sheet = .name(.renameFolder(base)) }
                    }
                    PageLine(title: String(localized: "Icon"), page: .icon) { BaseIcon(base: base, size: 14) }
                    collection
                    lock
                    ActionLine(String(localized: "Show in Finder"), symbol: "folder") {
                        close { model.revealInFinder(base.url) }
                    }
                }
            } else {
                OptionsSection {
                    ActionLine(String(localized: "Unlock"), symbol: "lock.open") { close { model.unlock(base) } }
                }
            }
            OptionsSection {
                ActionLine(String(localized: "Move to Trash"), symbol: "trash", isDestructive: true) {
                    close { model.trash(base) }
                }
            }
        }
    }

    /// Asks for Touch ID or the password, over the window.
    private var lock: some View {
        let isLocked = base.kind == .lockedBase
        return ActionLine(
            isLocked ? String(localized: "Remove Lock") : String(localized: "Lock Base"), symbol: isLocked ? "lock.open" : "lock"
        ) {
            close { if isLocked { model.removeLock(base) } else { model.lock(base) } }
        }
    }

    /// The base's collection in the sidebar, none, or a new one named.
    private var collection: some View {
        let category = model.category(of: base)
        return ValueLine(
            title: String(localized: "Collection"), symbol: "rectangle.stack", value: category ?? String(localized: "None")
        ) {
            Picker("Collection", selection: Binding(get: { CollectionChoice.of(category) }, set: { choice in
                switch choice {
                case .none: put(nil)
                case .named(let name): put(name)
                case .new: close { model.sheet = .name(.newCategory) }
                }
            })) {
                Text("None").tag(CollectionChoice.none)
                ForEach(model.categoryNames, id: \.self) { Text($0).tag(CollectionChoice.named($0)) }
                Divider()
                Text("New Collection…").tag(CollectionChoice.new)
            }
        }
    }

    private enum CollectionChoice: Hashable {
        case none, new
        case named(String)

        static func of(_ category: String?) -> CollectionChoice { category.map(CollectionChoice.named) ?? .none }
    }

    private func put(_ category: String?) {
        if let base = model.base(id: base.id) { model.move(base, to: category, before: nil) }
    }

    /// The bubble goes before what acts on the window.
    private func close(_ action: () -> Void) {
        window.optionsPath = []
        action()
    }

    private func count(_ number: Int?) -> String { (number ?? 0).formatted() }
}
