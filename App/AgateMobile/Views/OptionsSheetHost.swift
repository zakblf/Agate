import SwiftUI
import VaultKit

extension View {
    /// Shows the pages of Options over the app, while `model.options` has a
    /// subject.
    func optionsSheet() -> some View {
        modifier(OptionsSheetHost())
    }
}

private struct OptionsSheetHost: ViewModifier {
    @Environment(MobileModel.self) private var model
    /// Home's and Recent's few lines, no taller than they need, to see the
    /// page follow.
    @ScaledMetric private var homeHeight: CGFloat = 316
    @ScaledMetric private var recentHeight: CGFloat = 476

    func body(content: Content) -> some View {
        @Bindable var options = model.options
        content.sheet(item: $options.subject, onDismiss: options.closed) { subject in
            NavigationStack(path: $options.path) {
                first(of: subject)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            CloseButton { options.close() }
                        }
                    }
                    .navigationDestination(for: OptionsPage.self) { OptionsPageView(baseID: subject.id, page: $0) }
            }
            // A sheet does not get the app's toggle style.
            .toggleStyle(.accentSwitch)
            .modifier(ErrorAlert())
            .modifier(BasePrompts(isOverOptions: true))
            .presentationDetents(detents(of: subject))
        }
    }

    @ViewBuilder
    private func first(of subject: OptionsSheet.Subject) -> some View {
        switch subject {
        case .base(let id, let first): OptionsPageView(baseID: id, page: first)
        case .home: HomeOptionsPage().navigationTitle("Options").navigationBarTitleDisplayMode(.inline)
        case .recent: RecentOptionsPage().navigationTitle("Options").navigationBarTitleDisplayMode(.inline)
        }
    }

    private func detents(of subject: OptionsSheet.Subject) -> Set<PresentationDetent> {
        switch subject {
        case .base: [.medium, .large]
        case .home: [.height(homeHeight)]
        case .recent: [.height(recentHeight)]
        }
    }
}

/// One page, its name on top.
private struct OptionsPageView: View {
    @Environment(MobileModel.self) private var model
    let baseID: String
    let page: OptionsPage

    var body: some View {
        Group {
            // A base behind a padlock has its first page only.
            if let node = model.node(id: baseID), page == .base || model.canOpen(node) {
                OptionsPageContent(node: node, page: page)
                    .navigationTitle(title(in: node))
                    .onAppear {
                        // The pages after a view's are about the view open.
                        if case .view(let id) = page { model.selectView(id, in: node) }
                    }
            } else {
                // Moved, deleted or locked meanwhile.
                Color.clear
                    .onAppear { model.options.close() }
            }
        }
        .environment(\.optionsPage, page)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func title(in node: SidebarNode) -> String {
        let config = model.config(of: node)
        return switch page {
        case .base: String(localized: "Options")
        case .baseIcon, .viewIcon: String(localized: "Icon")
        case .view(let id): config?.views.first { $0.id == id }?.name ?? String(localized: "View")
        case .views: String(localized: "Views")
        case .fields: String(localized: "Visible Fields")
        case .filter: String(localized: "Filter")
        case .filterRule: String(localized: "Filter By")
        case .filterField: String(localized: "Field")
        case .sort: String(localized: "Sort")
        case .sortRule: String(localized: "Sort By")
        case .baseFields: String(localized: "Fields")
        case .field(let id): config?.field(id)?.name ?? String(localized: "Field")
        case .fieldType: String(localized: "Type")
        case .templates: String(localized: "Note Templates")
        case .templateEditor(let id): config?.templates.first { $0.id == id }?.name ?? String(localized: "Template")
        }
    }
}

/// A page, about the base and its open view as they are.
private struct OptionsPageContent: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let page: OptionsPage

    var body: some View {
        let view = model.currentView(of: node)
        let config = model.config(of: node)
        switch page {
        case .base: BasePage(node: node)
        case .baseIcon: BaseIconPicker(baseID: node.id)
        case .views: ViewsPage(node: node)
        case .view(let id):
            // An older base lists no views and shows the default list.
            if let view = (config?.views ?? []).first(where: { $0.id == id }) ?? (view.id == id ? view : nil) {
                ViewPage(node: node, view: view)
            } else {
                PageGone()
            }
        case .viewIcon: ViewIconPage(node: node, view: view)
        case .fields: FieldsPage(node: node, view: view)
        case .filter: FilterPage(node: node, view: view)
        case .filterRule(let index): FilterRulePage(node: node, view: view, index: index)
        case .filterField(let index): FilterFieldPage(node: node, view: view, index: index)
        case .sort: SortPage(node: node, view: view)
        case .sortRule(let index): SortRulePage(node: node, view: view, index: index)
        case .baseFields: BaseFieldsPage(node: node)
        case .field(let id):
            if let field = config?.field(id) {
                FieldPage(node: node, field: field)
            } else {
                PageGone()
            }
        case .fieldType(let id):
            if let field = config?.field(id) {
                FieldTypePage(node: node, field: field)
            } else {
                PageGone()
            }
        case .templates: TemplatesPage(node: node)
        case .templateEditor(let id):
            if config?.templates.contains(where: { $0.id == id }) == true {
                TemplateEditorPage(node: node, id: id)
            } else {
                PageGone()
            }
        }
    }
}

extension EnvironmentValues {
    @Entry fileprivate var optionsPage: OptionsPage?
}

/// What a page was about was removed meanwhile, here or elsewhere: back to
/// the page before, unless it is on its way there.
struct PageGone: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.optionsPage) private var page

    var body: some View {
        Color.clear
            .frame(height: 1)
            .onAppear { if let page { model.options.leave(page) } }
    }
}
