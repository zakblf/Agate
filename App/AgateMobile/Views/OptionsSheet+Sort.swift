import SwiftUI
import VaultKit

// MARK: Sort

/// The view's sort, one rule a line: its field and its order. A tap opens
/// the rule on its own page.
struct SortPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        let config = model.config(of: node)
        let rules = view.sort ?? []
        let unused = ViewEngine.allFields(config).filter { field in !rules.contains { $0.field == field.id } }
        OptionsForm {
            OptionsSection(hint: rules.isEmpty ? String(localized: "Notes show the most recently changed first.") : nil) {
                ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                    let field = ViewEngine.field(rule.field, in: config)
                    PageLine(field.name, symbol: field.type.symbol, value: rule.dir.label, page: .sortRule(index))
                }
                if let field = unused.first {
                    ActionLine(rules.isEmpty ? String(localized: "Sort By") : String(localized: "Then Sort By"), symbol: "plus") {
                        let index = rules.count
                        Task {
                            await model.updateView(view.id, of: node) { $0.sort = ($0.sort ?? []) + [SortRule(field: field.id, dir: .asc)] }
                        }
                        // Once the rule is there, a turn later.
                        Task { model.options.push(.sortRule(index)) }
                    }
                }
            }
            if !rules.isEmpty {
                OptionsSection {
                    ActionLine(String(localized: "Clear Sort"), symbol: "xmark") {
                        Task { await model.updateView(view.id, of: node) { $0.sort = nil } }
                    }
                }
            }
        }
    }
}

/// One rule of the view's sort: its order, the field it is on, and
/// removing it.
struct SortRulePage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    let index: Int

    var body: some View {
        let rules = view.sort ?? []
        if index < rules.count {
            let rule = rules[index]
            // A field another rule sorts on is not offered again.
            let others = Set(rules.enumerated().filter { $0.offset != index }.map(\.element.field))
            OptionsForm {
                OptionsSection(title: String(localized: "Order")) {
                    ForEach([SortRule.Direction.asc, .desc], id: \.self) { dir in
                        CheckLine(title: dir.label, isOn: rule.dir == dir) { edit { $0.dir = dir } }
                    }
                }
                OptionsSection(title: String(localized: "Field")) {
                    ForEach(ViewEngine.allFields(model.config(of: node)).filter { !others.contains($0.id) }) { field in
                        CheckLine(title: field.name, symbol: field.type.symbol, isOn: rule.field == field.id) {
                            edit { $0.field = field.id }
                        }
                    }
                }
                OptionsSection {
                    DeleteLine(String(localized: "Remove This Sort")) {
                        let index = index
                        model.options.back()
                        Task {
                            await model.updateView(view.id, of: node) { view in
                                guard var sort = view.sort, index < sort.count else { return }
                                sort.remove(at: index)
                                view.sort = sort.isEmpty ? nil : sort
                            }
                        }
                    }
                }
            }
        } else {
            PageGone()
        }
    }

    /// Changes the rule at its place, as the view is then.
    private func edit(_ apply: @escaping @Sendable (inout SortRule) -> Void) {
        let index = index
        Task {
            await model.updateView(view.id, of: node) { view in
                guard var sort = view.sort, index < sort.count else { return }
                apply(&sort[index])
                view.sort = sort
            }
        }
    }
}

// MARK: Filter

/// The view's filters, one a line: its field, condition and value. A tap
/// opens the filter on its own page.
struct FilterPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    /// The field a new filter starts on: one whose value is typed, the
    /// title if the base has none.
    private var firstField: FieldDefinition {
        let config = model.config(of: node)
        return ViewEngine.allFields(config).first { $0.id != "title" && [.text, .number, .url].contains($0.type) }
            ?? ViewEngine.field("title", in: config)
    }

    var body: some View {
        let rules = model.options.filterRules(of: view)
        OptionsForm {
            OptionsSection(hint: rules.isEmpty
                ? String(localized: "No filters: \(view.name) shows every note of \(model.displayName(node)).")
                : String(localized: "New notes made in this view get the “is” values.")
            ) {
                ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                    let field = ViewEngine.field(rule.field, in: model.config(of: node))
                    PageLine(field.name, symbol: field.type.symbol, value: rule.summary(on: field), page: .filterRule(index))
                }
                ActionLine(String(localized: "Add Filter"), symbol: "plus") {
                    let field = firstField
                    model.options.editFilters(of: view, in: node, model: model) { $0.append(.new(for: field)) }
                    model.options.push(.filterRule(rules.count))
                }
            }
            if !rules.isEmpty {
                OptionsSection {
                    ActionLine(String(localized: "Clear All"), symbol: "xmark") {
                        model.options.editFilters(of: view, in: node, model: model) { $0.removeAll() }
                    }
                }
            }
        }
    }
}

/// One of the view's filters: the field it is on, its condition, its
/// value, and removing it.
struct FilterRulePage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    let index: Int

    var body: some View {
        let rules = model.options.filterRules(of: view)
        if index < rules.count {
            let rule = rules[index]
            let field = ViewEngine.field(rule.field, in: model.config(of: node))
            OptionsForm {
                OptionsSection {
                    PageLine(String(localized: "Field"), symbol: field.type.symbol, value: field.name, page: .filterField(index))
                }
                OptionsSection(title: String(localized: "Condition")) {
                    ForEach(FilterRule.Operator.available(for: field.type), id: \.self) { op in
                        CheckLine(title: op.label, isOn: rule.op == op) { edit { $0.op = op } }
                    }
                }
                if rule.op.needsValue {
                    OptionsSection(title: String(localized: "Value")) { valueEditor(rule, field) }
                }
                OptionsSection {
                    DeleteLine(String(localized: "Remove Filter")) {
                        let index = index
                        model.options.back()
                        model.options.editFilters(of: view, in: node, model: model) { if index < $0.count { $0.remove(at: index) } }
                    }
                }
            }
        } else {
            PageGone()
        }
    }

    @ViewBuilder
    private func valueEditor(_ rule: FilterRule, _ field: FieldDefinition) -> some View {
        let options = field.options ?? []
        switch field.type {
        case .select where !options.isEmpty, .multiSelect where !options.isEmpty:
            ForEach(options, id: \.self) { option in
                CheckLine(title: option, isOn: rule.value == option) { edit { $0.value = option } }
            }
        case .checkbox:
            CheckLine(title: String(localized: "Checked"), isOn: rule.value == "true") { edit { $0.value = "true" } }
            CheckLine(title: String(localized: "Unchecked"), isOn: rule.value == "false") { edit { $0.value = "false" } }
        case .date:
            DatePicker(selection: Binding {
                DateParsing.parse(rule.value ?? "") ?? Date()
            } set: { date in
                edit { $0.value = DateParsing.dayString(date) }
            }, displayedComponents: .date) {
                Label("Value", systemImage: "calendar")
            }
            .accentTint()
        default:
            TextField("Value", text: Binding { rule.value ?? "" } set: { text in edit { $0.value = text } })
                .submitLabel(.done)
        }
    }

    /// Changes the filter at its place, as the filters are then.
    private func edit(_ apply: (inout FilterRule) -> Void) {
        model.options.editFilters(of: view, in: node, model: model) { rules in
            if index < rules.count { apply(&rules[index]) }
        }
    }
}

/// The fields one of the view's filters can be on, the one it is checked.
/// A pick starts the filter over on that field and goes back.
struct FilterFieldPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    let index: Int

    var body: some View {
        let rules = model.options.filterRules(of: view)
        if index < rules.count {
            let current = rules[index].field
            OptionsForm {
                OptionsSection {
                    ForEach(ViewEngine.allFields(model.config(of: node))) { field in
                        CheckLine(title: field.name, symbol: field.type.symbol, isOn: field.id == current) {
                            if field.id != current {
                                model.options.editFilters(of: view, in: node, model: model) { rules in
                                    if index < rules.count { rules[index] = .new(for: field) }
                                }
                            }
                            model.options.back()
                        }
                    }
                }
            }
        } else {
            PageGone()
        }
    }
}
