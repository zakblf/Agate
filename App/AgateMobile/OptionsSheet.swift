import SwiftUI
import VaultKit

/// A page of a base's Options.
enum OptionsPage: Hashable {
    /// The first: the base itself, and what leads to the others.
    case base
    case baseIcon
    /// The base's views, to open one's options or move them.
    case views
    /// One view, by id.
    case view(String)
    /// The open view's icon.
    case viewIcon
    /// The fields the view shows, to move them.
    case fields
    case filter
    case filterRule(Int)
    case filterField(Int)
    case sort
    case sortRule(Int)
    /// The base's fields, to open one or make a new one.
    case baseFields
    case field(String)
    case fieldType(String)
    /// The base's templates.
    case templates
    /// One template of the base, by id.
    case templateEditor(String)
}

/// The sheet of options over the app: whose, and the page it is at. One for the whole app, as only one can be open.
@MainActor @Observable
final class OptionsSheet {
    /// Whose options it shows.
    enum Subject: Identifiable {
        /// A base's, by id, from one of its pages.
        case base(String, first: OptionsPage)
        case home
        case recent

        var id: String {
            switch self {
            case .base(let id, _): id
            // No base has a name that starts so.
            case .home: "/home"
            case .recent: "/recent"
            }
        }
    }

    /// Nil while it is closed.
    var subject: Subject?
    /// The pages opened after the first.
    var path: [OptionsPage] = []

    /// The filters being edited, with those still waiting for a value,
    /// which the view does not keep.
    private var draft: FilterDraft?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var afterClose: (() -> Void)?

    func open(_ base: String, at first: OptionsPage = .base, then path: [OptionsPage] = []) {
        draft = nil
        self.path = path
        subject = .base(base, first: first)
    }

    /// Home's or Recent's, one page each.
    func open(_ subject: Subject) {
        path = []
        self.subject = subject
    }

    func close() { subject = nil }

    /// Closes it, then does what may ask something over the app, once
    /// nothing is over it; at once when it is closed.
    func close(then action: @escaping () -> Void) {
        guard subject != nil else { return action() }
        afterClose = action
        close()
    }

    /// The sheet is gone, closed or swiped down.
    func closed() {
        let action = afterClose
        afterClose = nil
        action?()
    }

    func push(_ page: OptionsPage) { path.append(page) }

    func back() {
        if path.isEmpty { close() } else { path.removeLast() }
    }

    /// Back from `page`, unless it was left already.
    func leave(_ page: OptionsPage) {
        if case .base(_, let first) = subject, (path.last ?? first) == page { back() }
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
