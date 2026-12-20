import AppKit
import SwiftUI
import VaultKit

// The toolbar's Options panel, laid out as Notion's: the base's icon and
// name at the top, then a line for each of its settings; the open view's
// settings show the same way in the views' menu (`ViewsPanel`). A line
// with a chevron opens its own page, which the chevron at the top leaves.
// The window keeps the pages open, so a menu item or a command can open
// the panel at one of them.

/// A page of the Options panel.
enum OptionsPage: Hashable {
    /// The view's name and layout, then the view's settings and the base's.
    case root
    /// The base's views, to open, move, rename or add one.
    case views
    /// The page that makes a view, from the base's views.
    case newView
    /// The open view alone: its name and layout, then its settings, as
    /// the views' menu shows them.
    case view
    /// The fields the view shows, in order, then the base's others.
    case fields
    /// One field of the base, by id: its name, type and options.
    case field(String)
    /// The types a field of the base, by id, can be.
    case fieldType(String)
    /// The base's fields, to open one or make a new one.
    case baseFields
    /// One field of the base, opened from the base's Fields.
    case baseField(String)
    /// The open view's icon.
    case viewIcon
    case sort
    /// One rule of the view's sort, by its place: its field and order.
    case sortRule(Int)
    case filter
    /// One of the view's filters, by its place: its field, condition and
    /// value.
    case filterRule(Int)
    /// The fields one of the view's filters, by its place, can be on.
    case filterField(Int)
    /// The field the view groups by, puts in columns, or shows as covers
    /// or boxes.
    case choice(ViewChoice)
    case openNotes
    /// The three layouts the view can take.
    case layout
    case category
    /// What new notes of the base can start from.
    case template
    /// One template of the base, by id.
    case templateEditor(String)
    case icon
    /// What a line of the Options can be set to, by the line's name, each
    /// choice on its line.
    case pick(String)

    /// The page's name, at its top and on the back button of the pages it
    /// opens.
    func title(in base: SidebarNode) -> String {
        switch self {
        case .root: String(localized: "Options")
        case .views: String(localized: "Views")
        case .newView: String(localized: "New View")
        case .view: base.isOpen ? String(localized: "View") : String(localized: "Options")
        case .fields: String(localized: "Visible Fields")
        case .field(let id), .baseField(let id): base.config?.field(id)?.name ?? String(localized: "Field")
        case .fieldType: String(localized: "Type")
        case .baseFields: String(localized: "Fields")
        case .viewIcon: String(localized: "Icon")
        case .sort: String(localized: "Sort")
        case .sortRule: String(localized: "Sort By")
        case .filter: String(localized: "Filter")
        case .filterRule: String(localized: "Filter By")
        case .filterField: String(localized: "Field")
        case .choice(let choice): choice.title
        case .openNotes: String(localized: "Open Notes")
        case .layout: String(localized: "Layout")
        case .category: String(localized: "Collection")
        case .template: String(localized: "Templates")
        case .templateEditor(let id): base.config?.templates.first { $0.id == id }?.name ?? String(localized: "Template")
        case .icon: String(localized: "Icon & Color")
        case .pick(let title): title
        }
    }

    /// Whether the page is about the open view, in the views' menu, rather
    /// than about the base, in the Options panel.
    var isViewPage: Bool {
        switch self {
        case .view, .fields, .field, .fieldType, .sort, .sortRule, .filter, .filterRule, .filterField,
             .choice, .openNotes, .layout, .viewIcon: true
        default: false
        }
    }

    /// The pages from the view's options to this one, in the views' menu.
    var viewPath: [OptionsPage] {
        path.map { $0 == .root ? .view : $0 }
    }

    /// The pages from the panel's first one to this one.
    var path: [OptionsPage] {
        switch self {
        case .root: [.root]
        case .view: [.view]
        case .field: [.root, .fields, self]
        case .fieldType(let id): [.root, .fields, .field(id), self]
        case .sortRule: [.root, .sort, self]
        case .filterRule: [.root, .filter, self]
        case .filterField(let index): [.root, .filter, .filterRule(index), self]
        case .baseField: [.root, .baseFields, self]
        case .templateEditor: [.root, .template, self]
        case .newView: [.root, .views, self]
        default: [.root, self]
        }
    }
}

extension AppModel {
    /// Opens the Options panel at a page, about a base: the active window
    /// shows the base first, so the panel has its button to hang from.
    func showOptions(_ page: OptionsPage, of base: SidebarNode) {
        guard let window = activeWindow else { return }
        if window.selectedBaseID != base.id { window.selectedBaseID = base.id }
        if page.isViewPage {
            window.showViewOptions(page)
        } else {
            window.optionsInViews = false
            window.optionsPath = page.path
        }
    }
}

/// The panel under the toolbar's Options button, at the window's page.
struct OptionsPanel: View {
    @Environment(WindowModel.self) private var window
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let path = window.optionsPath
        if window.selectedBaseID == nil {
            // On Home, Home's own settings.
            HomeOptionsPanel()
        } else if let base = window.selectedBase, let page = path.last {
            VStack(alignment: .leading, spacing: 0) {
                if path.count > 1 {
                    PanelHeader(back: path[path.count - 2].title(in: base), title: page.title(in: base)) {
                        window.optionsPath.removeLast()
                    }
                }
                // A page opened slides in from the right, as a note does,
                // and one gone back to from the left.
                ZStack(alignment: .topLeading) {
                    PageContent(page: page, base: base)
                        .id(page)
                        .transition(Theme.pageSlide(back: window.optionsWentBack))
                }
                .clipped()
            }
            .animation(reduceMotion ? nil : Theme.slide, value: path)
        }
    }
}

/// One page, about the window's base and its open view.
struct PageContent: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let page: OptionsPage
    let base: SidebarNode

    var body: some View {
        let view = base.isOpen ? window.currentView : nil
        switch page {
        case .root:
            RootPage(base: base)
                .panelPage()
        case .views where base.isOpen:
            ViewsPanel(inOptions: true) { window.optionsPath = [] }
        case .newView where base.isOpen:
            NewViewPage(showsHeader: false, cancel: { window.optionsPath.removeLast() }) { type, name in
                model.addView(type, named: name)
                window.optionsPath = []
            }
        case .icon:
            BaseIconPicker(baseID: base.id)
        case .viewIcon:
            if let view {
                ViewIconPage(base: base, view: view)
            }
        case .baseFields where base.isOpen:
            BaseFieldsPage(base: base)
                .panelPage()
        case .baseField(let id) where base.isOpen:
            if let field = base.config?.field(id) {
                FieldPage(base: base, field: field)
                    .panelPage()
            } else {
                // Deleted meanwhile, here or elsewhere.
                Color.clear
                    .frame(height: 1)
                    .onAppear { window.optionsPath = OptionsPage.baseFields.path }
            }
        case .fieldType(let id) where base.isOpen:
            if let field = base.config?.field(id) {
                FieldTypePage(base: base, field: field)
                    .panelPage()
            } else {
                // Deleted meanwhile, here or elsewhere.
                Color.clear
                    .frame(height: 1)
                    .onAppear { window.optionsPath = Array(window.optionsPath.dropLast(2)) }
            }
        case .category:
            CategoryPage(base: base)
                .panelPage()
        case .template where base.isOpen:
            TemplatesPage(base: base)
                .panelPage()
        case .templateEditor(let id) where base.isOpen:
            if base.config?.templates.contains(where: { $0.id == id }) == true {
                TemplateEditorPage(base: base, id: id)
                    .panelPage()
            } else {
                // Deleted meanwhile, here or elsewhere.
                Color.clear
                    .frame(height: 1)
                    .onAppear { window.optionsPath = OptionsPage.template.path }
            }
        case .filter:
            if let view {
                FilterEditor(base: base, view: view)
                    .id(view.id)
                    .panelPage()
            }
        case .filterRule(let index):
            if let view {
                FilterRulePage(base: base, view: view, index: index)
                    .panelPage()
            }
        case .filterField(let index):
            if let view {
                FilterFieldPage(base: base, view: view, index: index)
                    .panelPage()
            }
        default:
            if let view {
                viewPage(view)
                    .panelPage()
            }
        }
    }

    @ViewBuilder
    private func viewPage(_ view: ViewConfig) -> some View {
        switch page {
        case .fields:
            FieldsPage(base: base, view: view)
        case .field(let id):
            if let field = base.config?.field(id) {
                FieldPage(base: base, field: field)
            } else {
                // Deleted meanwhile, here or elsewhere.
                Color.clear
                    .frame(height: 1)
                    .onAppear { window.optionsPath = [window.optionsPath.first ?? .root, .fields] }
            }
        case .sort:
            SortPage(base: base, view: view)
        case .sortRule(let index):
            SortRulePage(base: base, view: view, index: index)
        case .choice(let choice):
            ChoicePage(base: base, view: view, choice: choice)
        default:
            EmptyView()
        }
    }
}
