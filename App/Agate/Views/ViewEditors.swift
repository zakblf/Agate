import SwiftUI
import VaultKit

// The Filter pages of the Options panel: the open view's filters, one a
// line, each opening its own page with its field, its condition and its
// value, as the Sort pages do.

/// The open view's filters as the Filter pages edit them, with those
/// still waiting for a value, which the view does not keep.
struct FilterDraft: Equatable {
    let viewID: String
    var rules: [FilterRule]
}

extension FilterRule {
    /// Whether it filters anything: it has its value, or needs none.
    var isComplete: Bool {
        !op.needsValue || !(value ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Its condition and value, as its line on the Filter page shows them.
    func summary(on field: FieldDefinition) -> String {
        guard op.needsValue else { return op.label }
        let value = (value ?? "").trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return "\(op.label) …" }
        guard field.type == .checkbox else { return "\(op.label) \(value)" }
        return op.label + " " + (value == "true" ? String(localized: "Checked") : String(localized: "Unchecked"))
    }
}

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

// MARK: Pages

/// The view's filters, one a line: its field, condition and value. A
/// click opens the filter on its own page.
struct FilterEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let view: ViewConfig

    /// The field a new filter starts on: one whose value is typed, the
    /// title if the base has none.
    private var firstField: FieldDefinition {
        let fields = ViewEngine.allFields(base.config)
        return fields.first { $0.id != "title" && [.text, .number, .url].contains($0.type) }
            ?? ViewEngine.field("title", in: base.config)
    }

    var body: some View {
        let rules = window.filterRules(of: view)
        VStack(alignment: .leading, spacing: 0) {
            if rules.isEmpty {
                PanelHint(text: String(localized: "No filters: \(view.name) shows every note of \(base.name)."))
                    .padding(.top, 4)
            }
            ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                let field = ViewEngine.field(rule.field, in: base.config)
                PanelRow(title: field.name, symbol: field.symbol, value: rule.summary(on: field), opensPage: true) {
                    window.optionsPath.append(.filterRule(index))
                }
            }
            PanelDivider()
            PanelRow(title: String(localized: "Add Filter"), symbol: "plus") {
                let field = firstField
                window.editFilters(of: view, model: model) { $0.append(.new(for: field)) }
                window.optionsPath.append(.filterRule(rules.count))
            }
            if !rules.isEmpty {
                PanelRow(title: String(localized: "Clear All"), symbol: "xmark") {
                    window.editFilters(of: view, model: model) { $0.removeAll() }
                }
                PanelHint(text: String(localized: "New notes made in this view get the “is” values."))
                    .padding(.top, 6)
            }
        }
        .onDisappear { window.saveFilters(model: model) }
    }
}

/// One of the view's filters: the field it is on, its condition, its
/// value, and removing it.
struct FilterRulePage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let view: ViewConfig
    let index: Int

    var body: some View {
        let rules = window.filterRules(of: view)
        if index < rules.count {
            let rule = rules[index]
            let field = ViewEngine.field(rule.field, in: base.config)
            VStack(alignment: .leading, spacing: 0) {
                PanelRow(title: String(localized: "Field"), symbol: field.symbol, value: field.name, opensPage: true) {
                    window.optionsPath.append(.filterField(index))
                }
                PanelSection(title: String(localized: "Condition"))
                ForEach(FilterRule.Operator.available(for: field.type), id: \.self) { op in
                    CheckRow(title: op.label, isOn: rule.op == op) { edit { $0.op = op } }
                }
                if rule.op.needsValue {
                    PanelSection(title: String(localized: "Value"))
                    valueEditor(rule, field)
                }
                PanelDivider()
                PanelRow(title: String(localized: "Remove Filter"), isDestructive: true) {
                    let index = index
                    window.optionsPath.removeLast()
                    window.editFilters(of: view, model: model) { if index < $0.count { $0.remove(at: index) } }
                }
            }
            .onDisappear { window.saveFilters(model: model) }
        } else {
            // Removed meanwhile, here or elsewhere.
            Color.clear
                .frame(height: 1)
                .onAppear { window.optionsPath.removeLast() }
        }
    }

    @ViewBuilder
    private func valueEditor(_ rule: FilterRule, _ field: FieldDefinition) -> some View {
        let options = field.options ?? []
        switch field.type {
        case .select where !options.isEmpty, .multiSelect where !options.isEmpty:
            PanelScroll(isLong: options.count > 8, height: 240) {
                ForEach(options, id: \.self) { option in
                    CheckRow(title: option, isOn: rule.value == option) { edit { $0.value = option } }
                }
            }
        case .checkbox:
            CheckRow(title: String(localized: "Checked"), isOn: rule.value == "true") { edit { $0.value = "true" } }
            CheckRow(title: String(localized: "Unchecked"), isOn: rule.value == "false") { edit { $0.value = "false" } }
        case .date:
            DatePicker(String(localized: "Value"), selection: Binding(
                get: { DateParsing.parse(rule.value ?? "") ?? Date() },
                set: { date in edit { $0.value = DateParsing.dayString(date) } }), displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.graphical)
                .accentTint()
                .padding(.horizontal, 8)
        default:
            TextField("Value", text: Binding(get: { rule.value ?? "" }, set: { text in edit { $0.value = text } }))
                .textFieldStyle(.plain)
                .panelBox()
                .padding(.horizontal, 8)
        }
    }

    /// Changes the filter at its place, as the filters are then.
    private func edit(_ apply: (inout FilterRule) -> Void) {
        let index = index
        window.editFilters(of: view, model: model) { rules in
            if index < rules.count { apply(&rules[index]) }
        }
    }
}

/// The fields one of the view's filters can be on, the one it is
/// checked. A pick starts the filter over on that field and goes back.
struct FilterFieldPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let view: ViewConfig
    let index: Int

    var body: some View {
        let rules = window.filterRules(of: view)
        let fields = ViewEngine.allFields(base.config)
        if index < rules.count {
            let current = rules[index].field
            PanelScroll(isLong: fields.count > 12, height: 360) {
                ForEach(fields) { field in
                    CheckRow(title: field.name, symbol: field.symbol, isOn: field.id == current) {
                        if field.id != current {
                            let index = index
                            window.editFilters(of: view, model: model) { rules in
                                if index < rules.count { rules[index] = .new(for: field) }
                            }
                        }
                        window.optionsPath.removeLast()
                    }
                }
            }
            .onDisappear { window.saveFilters(model: model) }
        } else {
            // Removed meanwhile, here or elsewhere.
            Color.clear
                .frame(height: 1)
                .onAppear { window.optionsPath.removeLast() }
        }
    }
}
