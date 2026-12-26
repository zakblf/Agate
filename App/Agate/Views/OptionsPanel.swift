import AppKit
import SwiftUI
import VaultKit

// The bubble under the toolbar's Options button, as the iPhone's sheet of
// options: a base's settings, those of Home or of Recent. A line with a
// chevron opens its own page, which the chevron at the top leaves. The
// window keeps the pages open, so a menu item or a command can open the
// bubble at one of them.

/// A page of Options.
enum OptionsPage: Hashable {
    /// The base's settings; on Home and on Recent, theirs.
    case root
    /// The base's views, to open, move or add one.
    case views
    /// The open view's settings.
    case view
    /// The fields the view shows, in order, then the base's others.
    case fields
    case filter
    case sort
    case viewIcon
    /// The base's fields, to open one or make a new one.
    case baseFields
    /// One field of the base, by id: its name, type and options.
    case baseField(String)
    /// What new notes of the base can start from.
    case template
    /// One template of the base, by id.
    case templateEditor(String)
    case icon

    /// The page's name, at its top.
    @MainActor
    func title(in window: WindowModel) -> String {
        let base = window.selectedBase
        switch self {
        case .root: return String(localized: "Options")
        case .views: return String(localized: "Views")
        case .view: return window.currentView?.name ?? String(localized: "View")
        case .fields: return String(localized: "Visible Fields")
        case .filter: return String(localized: "Filter")
        case .sort: return String(localized: "Sort")
        case .viewIcon, .icon: return String(localized: "Icon")
        case .baseFields: return String(localized: "Fields")
        case .baseField(let id): return base?.config?.field(id)?.name ?? String(localized: "Field")
        case .template: return String(localized: "Note Templates")
        case .templateEditor(let id):
            return base?.config?.templates.first { $0.id == id }?.name ?? String(localized: "Template")
        }
    }

    /// The pages from the first one to this one.
    var path: [OptionsPage] {
        switch self {
        case .root: [.root]
        case .fields, .filter, .sort, .viewIcon: [.root, .view, self]
        case .baseField: [.root, .baseFields, self]
        case .templateEditor: [.root, .template, self]
        default: [.root, self]
        }
    }
}

extension AppModel {
    /// Opens Options at a page, about a base: the active window shows the
    /// base first, so the bubble has its button to hang from.
    func showOptions(_ page: OptionsPage, of base: SidebarNode) {
        guard let window = activeWindow else { return }
        if window.selectedBaseID != base.id { window.selectedBaseID = base.id }
        window.optionsPath = page.path
    }
}

/// What the bubble holds: the window's page of Options, under its title
/// and the way back once it is not the first.
struct OptionsPanel: View {
    @Environment(WindowModel.self) private var window
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 320
    /// Around a page's groups.
    static let margin: CGFloat = 12

    var body: some View {
        let path = window.optionsPath
        VStack(spacing: 0) {
            if path.count > 1, let page = path.last {
                OptionsHeader(title: page.title(in: window)) { window.optionsPath.removeLast() }
            }
            // A page opened slides in from the right, as a note does, and
            // one gone back to from the left.
            ZStack(alignment: .topLeading) {
                if let page = path.last {
                    OptionsPageContent(page: page)
                        .id(page)
                        .transition(Theme.pageSlide(back: window.optionsWentBack))
                }
            }
            .clipped()
        }
        .animation(reduceMotion ? nil : Theme.slide, value: path)
        // Over covers, the bubble's glass alone lets too much through to
        // read its lines.
        .background(Theme.page.opacity(0.8))
        .accentTint()
    }
}

/// A page's top: back to the page before, and the page's name.
private struct OptionsHeader: View {
    let title: String
    let goBack: () -> Void

    var body: some View {
        Text(title)
            .font(Theme.bodySemibold)
            .lineLimit(1)
            .padding(.horizontal, 44)
            .frame(maxWidth: .infinity)
            .frame(height: 22)
            .overlay(alignment: .leading) {
                Button("Back", systemImage: "chevron.left", action: goBack)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .fontWeight(.semibold)
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Back")
                    .padding(.leading, 18)
            }
            .padding(.top, 11)
    }
}

/// One page, about what the window shows.
private struct OptionsPageContent: View {
    @Environment(WindowModel.self) private var window
    let page: OptionsPage

    var body: some View {
        if let base = window.selectedBase {
            if base.isOpen, let view = window.currentView {
                content(base, view)
            } else {
                // One behind a padlock can only be unlocked or put away.
                BasePage(base: base)
            }
        } else if window.isRecentOpen {
            RecentOptionsPage()
        } else {
            HomeOptionsPage()
        }
    }

    @ViewBuilder
    private func content(_ base: SidebarNode, _ view: ViewConfig) -> some View {
        switch page {
        case .root: BasePage(base: base)
        case .views: ViewsPage(base: base)
        case .view: ViewPage(base: base, view: view)
        case .fields: FieldsPage(base: base, view: view)
        case .filter: FilterEditor(base: base, view: view)
        case .sort: SortPage(base: base, view: view)
        case .viewIcon: ViewIconPage(base: base, view: view)
        case .baseFields: BaseFieldsPage(base: base)
        case .baseField(let id):
            if let field = base.config?.field(id) { FieldPage(base: base, field: field) } else { PageGone() }
        case .template: TemplatesPage(base: base)
        case .templateEditor(let id):
            if base.config?.templates.contains(where: { $0.id == id }) == true {
                TemplateEditorPage(base: base, id: id)
            } else {
                PageGone()
            }
        case .icon: BaseIconPicker(baseID: base.id)
        }
    }
}
