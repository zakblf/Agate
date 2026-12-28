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
                            IconImage(icon: view.iconChoice, style: AnyShapeStyle(.primary), size: 14)
                        }
                    }
                }
                OptionsSection {
                    PageLine(String(localized: "Views"), symbol: "square.stack", value: count(max(config?.views.count ?? 0, 1)), page: .views)
                    PageLine(
                        .viewTabs, symbol: "rectangle.split.3x1",
                        value: (config?.viewTabs ?? .auto).title)
                    PageLine(String(localized: "Fields"), symbol: "list.bullet.rectangle", value: count(config?.fields.count), page: .baseFields)
                    if let pictures = config?.shownPictures, !pictures.isEmpty {
                        PageLine(.bannerStyle, symbol: "photo", value: (config?.bannerStyle ?? .whole).title)
                        if pictures.count > 1, let field = config?.bannerField {
                            PageLine(
                                .bannerImage, symbol: "photo.stack", value: ViewEngine.field(field, in: config).name)
                        }
                    }
                    PageLine(String(localized: "Note Templates"), symbol: "doc.text", value: count(config?.templates.count), page: .template)
                }
            }
            OptionsSection {
                Toggle("Favorite", systemImage: "star", isOn: Binding(
                    get: { model.isFavorite(base) }, set: { _ in model.toggleFavorite(base) }))
                if base.isOpen {
                    ActionLine(String(localized: "Rename Base…"), symbol: "pencil") {
                        close { model.sheet = .name(.renameFolder(base)) }
                    }
                    IconLine(page: .icon) { BaseIcon(base: base, size: 14) }
                    PageLine(
                        .baseColor, symbol: "paintpalette",
                        value: base.config?.color.flatMap(BaseColor.init)?.label ?? String(localized: "Accent Color"))
                }
                PageLine(
                    .collection, symbol: "rectangle.stack", value: model.category(of: base) ?? String(localized: "None"))
                lock
                if base.isOpen {
                    ActionLine(String(localized: "Show in Finder"), symbol: "folder") {
                        close { model.revealInFinder(base.url) }
                    }
                }
            }
            OptionsSection {
                ActionLine(String(localized: "Move to Trash…"), symbol: "trash", isDestructive: true) {
                    close { model.trash(base) }
                }
            }
        }
    }

    /// Lock Base, or what a locked one has: opening or closing it for now,
    /// and Remove Lock. Asks for Touch ID or the password, over the window.
    @ViewBuilder
    private var lock: some View {
        if base.kind == .lockedBase {
            if base.isOpen {
                ActionLine(String(localized: "Lock Now"), symbol: "lock") { close { model.relock(base) } }
            } else {
                ActionLine(String(localized: "Unlock"), symbol: "lock.open") { close { model.unlock(base) } }
            }
            ActionLine(String(localized: "Remove Lock"), symbol: "lock.open") { close { model.removeLock(base) } }
        } else {
            ActionLine(String(localized: "Lock Base"), symbol: "lock") { close { model.lock(base) } }
        }
    }

    /// The bubble goes before what acts on the window.
    private func close(_ action: () -> Void) {
        window.optionsPath = []
        action()
    }

    private func count(_ number: Int?) -> String { (number ?? 0).formatted() }
}
