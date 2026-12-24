import SwiftUI
import VaultKit

/// A page of the Options panel. The base's first page, then one for each
/// line that opens, as on the Mac.
enum OptionsPage: Hashable {
    /// The base's settings, the first page.
    case root
    /// The base's views, to open one, move it or make a new one.
    case views
    case newView
    /// The open view's settings.
    case view
    case viewIcon
    case layout
    case coverFormat
    case fieldStyle
    /// The fields the view shows.
    case fields
    case filter
    case filterRule(Int)
    case filterField(Int)
    case sort
    case sortRule(Int)
    case choice(ViewChoice)
    /// The base's fields, to open one or make a new one.
    case baseFields
    case field(String)
    case fieldType(String)
    /// The base's templates.
    case template
    /// One template of the base, by id.
    case templateEditor(String)
    case category
    case icon
}

/// The Options panel over the app: whose options it shows, and the page
/// it is at. One for the whole app, as only one can be open.
@MainActor @Observable
final class OptionsPanel {
    enum Subject: Equatable {
        case home
        /// A base, by id.
        case base(String)
    }

    /// Nil while it is closed.
    private(set) var subject: Subject?
    private(set) var path: [OptionsPage] = [.root]
    /// Whether the page shown was gone back to, and comes from the left.
    private(set) var wentBack = false
    /// Where the view's tab held is on the screen, for the panel to hang
    /// from it; nil out of the Options button.
    private(set) var tab: CGRect?
    /// Where Home's Options button is on the screen, which scrolls.
    @ObservationIgnored var homeButton: CGRect?

    /// The filters being edited, with those still waiting for a value,
    /// which the view does not keep.
    private var draft: FilterDraft?
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    var isOpen: Bool { subject != nil }
    /// Whether the button that opens it is gone, the panel in its place.
    var replacesButton: Bool { isOpen && tab == nil }
    /// Whether it is Home's, also while it closes.
    private(set) var isHome = false

    func open(_ subject: Subject, at path: [OptionsPage] = [.root], under tab: CGRect? = nil) {
        draft = nil
        wentBack = false
        self.path = path
        self.tab = tab
        self.subject = subject
        isHome = subject == .home
    }

    /// The page stays as it is while the panel fades.
    func close() {
        subject = nil
    }

    func push(_ page: OptionsPage) {
        wentBack = false
        path.append(page)
    }

    func back() {
        guard path.count > 1 else { return close() }
        wentBack = true
        path.removeLast()
    }

    // MARK: Filters

    /// The view's filters as edited: the draft while it is about the view,
    /// else the view's own.
    func filterRules(of view: ViewConfig) -> [FilterRule] {
        guard let draft, draft.viewID == view.id else { return view.filter ?? [] }
        return draft.rules
    }

    /// Changes the view's filters: at once on the pages, in the view after
    /// a pause, not on every key, with those that filter anything.
    func editFilters(of view: ViewConfig, in node: SidebarNode, model: MobileModel, _ change: (inout [FilterRule]) -> Void) {
        var rules = filterRules(of: view)
        change(&rules)
        draft = FilterDraft(viewID: view.id, rules: rules)
        let complete = rules.filter(\.isComplete)
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await model.updateView(view.id, of: node) { $0.filter = complete.isEmpty ? nil : complete }
        }
    }
}
