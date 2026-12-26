import SwiftUI
import UniformTypeIdentifiers
import VaultKit

/// A base's options, the sheet's first page: the view it shows, then its
/// views, fields and templates, then the base itself.
struct BasePage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    @State private var addsFiles = false

    var body: some View {
        // One behind a padlock can only be put away, unlocked or thrown
        // away.
        let isOpen = model.canOpen(node)
        OptionsForm {
            if isOpen {
                let config = model.config(of: node)
                let current = model.currentView(of: node)
                OptionsSection {
                    PageLine(title: current.name, value: String(localized: "Current View"), page: .view(current.id)) {
                        IconGlyph(icon: current.iconChoice)
                    }
                }
                OptionsSection {
                    PageLine(String(localized: "Views"), symbol: "square.stack", value: count(max(config?.views.count ?? 0, 1)), page: .views)
                    viewTabs(config)
                    PageLine(String(localized: "Fields"), symbol: "list.bullet.rectangle", value: count(config?.fields.count), page: .baseFields)
                    if config?.shownPictures.isEmpty == false { banner(config) }
                    PageLine(String(localized: "Note Templates"), symbol: "doc.text", value: count(config?.templates.count), page: .templates)
                }
            }
            OptionsSection {
                FavoriteButton(node: node)
                    .foregroundStyle(Color.primary)
                if isOpen {
                    ActionLine(String(localized: "Rename Base…"), symbol: "pencil") { model.basePrompt = .rename(node.id) }
                    NavigationLink(value: OptionsPage.baseIcon) {
                        LabeledContent {
                            BaseIcon(icon: model.baseIcon(node), size: 17)
                        } label: {
                            Label("Icon", systemImage: "face.smiling")
                        }
                    }
                }
                MenuLine(
                    title: String(localized: "Collection"), symbol: "rectangle.stack",
                    value: model.category(of: node) ?? String(localized: "None")
                ) {
                    CollectionChoices(node: node)
                }
                if node.kind == .base {
                    ActionLine(String(localized: "Add Files…"), symbol: "doc.badge.plus") { addsFiles = true }
                        // PDFs and images kept in the base beside its
                        // notes, as the Mac's drop from the Finder.
                        .fileImporter(
                            isPresented: $addsFiles,
                            allowedContentTypes: [.pdf, .image, .plainText] + [UTType(filenameExtension: "md")].compactMap(\.self),
                            allowsMultipleSelection: true,
                            onCompletion: add)
                }
                LockButtons(node: node)
                    .foregroundStyle(Color.primary)
            }
            OptionsSection {
                DeleteLine(String(localized: "Move to Trash…")) { model.basePrompt = .trash(node.id) }
            }
        }
    }

    /// How the base shows its views, kept with it: the page changes behind
    /// the sheet as it is picked.
    private func viewTabs(_ config: BaseConfig?) -> some View {
        PickLine(
            title: String(localized: "Show Views As"), symbol: "rectangle.split.3x1", values: ViewTabsStyle.allCases,
            selection: Binding(
                get: { config?.viewTabs ?? .names },
                set: { style in Task { await model.updateConfig(of: node) { $0.viewTabs = style == .names ? nil : style } } })
        ) { $0.title }
    }

    /// How every note of the base shows its picture.
    private func banner(_ config: BaseConfig?) -> some View {
        PickLine(
            title: String(localized: "Note Banner"), symbol: "photo", values: BannerStyle.allCases,
            selection: Binding(
                get: { config?.bannerStyle ?? .whole },
                set: { style in Task { await model.updateConfig(of: node) { $0.bannerStyle = style } } })
        ) { $0.title }
    }

    private func count(_ number: Int?) -> String { (number ?? 0).formatted() }

    private func add(_ result: Result<[URL], any Error>) {
        switch result {
        case .success(let urls):
            model.options.close()
            Task { await model.addFiles(urls, to: node) }
        case .failure(let error): model.show(error)
        }
    }
}
