import SwiftUI
import VaultKit

// The Filter page of Options: the open view's filters, each a group with
// its field, its condition and its value.

extension WindowModel {
    /// The open view's filters as edited: the draft while it is about the
    /// view and has news for it or agrees with it, else the view's own.
    func filterRules(of view: ViewConfig) -> [FilterRule] {
        guard let draft = filterDraft, draft.viewID == view.id,
              filterSaveTask != nil || draft.rules.filter(\.isComplete) == (view.filter ?? [])
        else { return view.filter ?? [] }
        return draft.rules
    }

    /// Changes the open view's filters: at once on the pages, in the view
    /// after a pause, not on every key.
    func editFilters(of view: ViewConfig, model: AppModel, _ change: (inout [FilterRule]) -> Void) {
        var rules = filterRules(of: view)
        change(&rules)
        filterDraft = FilterDraft(viewID: view.id, rules: rules)
        filterSaveTask?.cancel()
        filterSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveFilters(model: model)
        }
    }

    /// Gives the view the filters edited that filter anything.
    func saveFilters(model: AppModel) {
        filterSaveTask?.cancel()
        filterSaveTask = nil
        guard let draft = filterDraft, var current = currentView, current.id == draft.viewID else { return }
        current.filter = draft.rules.filter(\.isComplete).nilIfEmpty
        if current != currentView { model.updateView(current) }
    }
}

// MARK: Page

/// The view's filters, a group each: its field, condition and value.
struct FilterEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let view: ViewConfig

    /// The field a new filter starts on: one whose value is typed, the
    /// title if the base has none.
    private var firstField: FieldDefinition {
        ViewEngine.allFields(base.config).first { $0.id != "title" && [.text, .number, .url].contains($0.type) }
            ?? ViewEngine.field("title", in: base.config)
    }

    var body: some View {
        let rules = window.filterRules(of: view)
        OptionsForm {
            ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                OptionsSection { lines(rule, at: index) }
            }
            OptionsSection(hint: rules.isEmpty
                ? String(localized: "No filters: \(view.name) shows every note of \(base.name).")
                : String(localized: "New notes made in this view get the “is” values.")
            ) {
                ActionLine(String(localized: "Add Filter"), symbol: "plus") {
                    let field = firstField
                    window.editFilters(of: view, model: model) { $0.append(.new(for: field)) }
                }
                if !rules.isEmpty {
                    ActionLine(String(localized: "Clear All"), symbol: "xmark") {
                        window.editFilters(of: view, model: model) { $0.removeAll() }
                    }
                }
            }
        }
        .onDisappear { window.saveFilters(model: model) }
    }

    @ViewBuilder
    private func lines(_ rule: FilterRule, at index: Int) -> some View {
        let field = ViewEngine.field(rule.field, in: base.config)
        FieldPickLine(
            title: String(localized: "Field"), symbol: field.symbol, allowsNone: false, fields: ViewEngine.allFields(base.config),
            selection: Binding(get: { rule.field }, set: { id in
                // Another field starts the filter over.
                guard let id, id != rule.field else { return }
                edit(index) { $0 = .new(for: ViewEngine.field(id, in: base.config)) }
            }))
        PickLine(
            title: String(localized: "Condition"), symbol: "equal", values: FilterRule.Operator.available(for: field.type),
            selection: Binding(get: { rule.op }, set: { op in edit(index) { $0.op = op } })
        ) { $0.label }
        if rule.op.needsValue { value(rule, field, at: index) }
        ActionLine(String(localized: "Remove Filter"), symbol: "trash", isDestructive: true) {
            window.editFilters(of: view, model: model) { if index < $0.count { $0.remove(at: index) } }
        }
    }

    @ViewBuilder
    private func value(_ rule: FilterRule, _ field: FieldDefinition, at index: Int) -> some View {
        let title = String(localized: "Value")
        let options = field.options ?? []
        let text = Binding(get: { rule.value ?? "" }, set: { value in edit(index) { $0.value = value } })
        switch field.type {
        case .select where !options.isEmpty, .multiSelect where !options.isEmpty:
            // Nothing picked yet is a choice of its own, or the menu would
            // show none.
            PickLine(
                title: title, symbol: "tag", values: options.contains(text.wrappedValue) ? options : [text.wrappedValue] + options,
                selection: text
            ) { $0.isEmpty ? String(localized: "Choose") : $0 }
        case .checkbox:
            PickLine(title: title, symbol: "checkmark.square", values: ["true", "false"], selection: Binding(
                get: { rule.value == "false" ? "false" : "true" }, set: { text.wrappedValue = $0 })
            ) { $0 == "true" ? String(localized: "Checked") : String(localized: "Unchecked") }
        case .date:
            DatePicker(selection: Binding(
                get: { DateParsing.parse(rule.value ?? "") ?? Date() },
                set: { text.wrappedValue = DateParsing.dayString($0) }), displayedComponents: .date) {
                Label(title, systemImage: "calendar")
            }
            .accentTint()
        default:
            LabeledContent {
                TextField(title, text: text, prompt: Text(title))
                    .textFieldStyle(.plain)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
            } label: {
                Label(title, systemImage: "text.cursor")
            }
        }
    }

    /// Changes the filter at its place, as the filters are then.
    private func edit(_ index: Int, _ apply: (inout FilterRule) -> Void) {
        window.editFilters(of: view, model: model) { rules in
            if index < rules.count { apply(&rules[index]) }
        }
    }
}
