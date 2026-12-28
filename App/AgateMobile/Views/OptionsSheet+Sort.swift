import SwiftUI
import VaultKit

// MARK: Sort

/// The view's sort, a group for each rule, as on the Mac: its field and its
/// order.
struct SortPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        let rules = view.sort ?? []
        let unused = ViewEngine.allFields(model.config(of: node)).filter { field in !rules.contains { $0.field == field.id } }
        OptionsForm {
            ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                OptionsSection { lines(rule, at: index) }
            }
            OptionsSection(hint: rules.isEmpty ? String(localized: "Notes show the most recently changed first.") : nil) {
                if let field = unused.first {
                    ActionLine(rules.isEmpty ? String(localized: "Sort By") : String(localized: "Then Sort By"), symbol: "plus") {
                        change { $0.sort = ($0.sort ?? []) + [SortRule(field: field.id, dir: .asc)] }
                    }
                }
            }
            if !rules.isEmpty {
                OptionsSection {
                    ActionLine(String(localized: "Clear Sort"), symbol: "xmark") { change { $0.sort = nil } }
                }
            }
        }
    }

    @ViewBuilder
    private func lines(_ rule: SortRule, at index: Int) -> some View {
        // A field another rule sorts on is not offered again.
        let taken = Set((view.sort ?? []).map(\.field)).subtracting([rule.field])
        FieldLine(
            title: String(localized: "Sort By"), fields: ViewEngine.allFields(model.config(of: node)).filter { !taken.contains($0.id) },
            selection: Binding(get: { rule.field }, set: { id in edit(index) { $0.field = id } }))
        PickLine(
            title: String(localized: "Order"), symbol: rule.dir.symbol, values: [SortRule.Direction.asc, .desc],
            selection: Binding(get: { rule.dir }, set: { dir in edit(index) { $0.dir = dir } })) { $0.label }
        DeleteLine(String(localized: "Remove This Sort")) {
            change { view in
                guard var sort = view.sort, index < sort.count else { return }
                sort.remove(at: index)
                view.sort = sort.nilIfEmpty
            }
        }
    }

    /// Changes the rule at its place, as the view is then.
    private func edit(_ index: Int, _ apply: @escaping @Sendable (inout SortRule) -> Void) {
        change { view in
            guard var sort = view.sort, index < sort.count else { return }
            apply(&sort[index])
            view.sort = sort
        }
    }

    private func change(_ apply: @escaping @Sendable (inout ViewConfig) -> Void) {
        Task { await model.updateView(view.id, of: node, apply) }
    }
}

/// The field a sort or a filter is on, picked from a menu.
private struct FieldLine: View {
    let title: String
    let fields: [FieldDefinition]
    @Binding var selection: String

    var body: some View {
        let current = fields.first { $0.id == selection }
        MenuLine(title: title, symbol: current?.symbol ?? "questionmark", value: current?.name) {
            Picker(title, selection: $selection) {
                ForEach(fields) { Label($0.name, systemImage: $0.symbol).tag($0.id) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }
}

// MARK: Filter

/// The view's filters, a group each, as on the Mac: its field, its
/// condition and its value.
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
            ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                OptionsSection { lines(rule, at: index) }
            }
            OptionsSection(hint: rules.isEmpty
                ? String(localized: "No filters: \(view.name) shows every note of \(node.name).")
                : String(localized: "New notes made in this view get the “is” values.")
            ) {
                ActionLine(String(localized: "Add Filter"), symbol: "plus") {
                    let field = firstField
                    change { $0.append(.new(for: field)) }
                }
            }
            if !rules.isEmpty {
                OptionsSection {
                    ActionLine(String(localized: "Clear All"), symbol: "xmark") { change { $0.removeAll() } }
                }
            }
        }
    }

    @ViewBuilder
    private func lines(_ rule: FilterRule, at index: Int) -> some View {
        let config = model.config(of: node)
        let field = ViewEngine.field(rule.field, in: config)
        FieldLine(
            title: String(localized: "Field"), fields: ViewEngine.allFields(config),
            selection: Binding(
                get: { rule.field },
                set: { id in
                    // Another field starts the filter over.
                    if id != rule.field { edit(index) { $0 = .new(for: ViewEngine.field(id, in: config)) } }
                }))
        PickLine(
            title: String(localized: "Condition"), symbol: "equal", values: FilterRule.Operator.available(for: field.type),
            selection: Binding(get: { rule.op }, set: { op in edit(index) { $0.op = op } })) { $0.label }
        if rule.op.needsValue { value(rule, field, at: index) }
        DeleteLine(String(localized: "Remove Filter")) {
            change { if index < $0.count { $0.remove(at: index) } }
        }
    }

    @ViewBuilder
    private func value(_ rule: FilterRule, _ field: FieldDefinition, at index: Int) -> some View {
        let title = String(localized: "Value")
        let options = field.options ?? []
        let text = Binding(get: { rule.value ?? "" }, set: { value in edit(index) { $0.value = value } })
        switch field.type {
        case .select where !options.isEmpty, .multiSelect where !options.isEmpty:
            PickLine(title: title, symbol: "tag", values: options, selection: text) {
                $0.isEmpty ? String(localized: "Choose") : $0
            }
        case .checkbox:
            PickLine(title: title, symbol: "checkmark.square", values: ["true", "false"], selection: text) {
                FilterRule.checkboxTitle($0)
            }
        case .date:
            DatePicker(selection: Binding {
                DateParsing.parse(rule.value ?? "") ?? Date()
            } set: { date in
                text.wrappedValue = DateParsing.dayString(date)
            }, displayedComponents: .date) {
                Label(title, systemImage: "calendar")
            }
            .accentTint()
        default:
            LabeledContent {
                TextField(title, text: text)
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
            } label: {
                Label(title, systemImage: "text.cursor")
            }
        }
    }

    private func change(_ apply: (inout [FilterRule]) -> Void) {
        model.options.editFilters(of: view, in: node, model: model, apply)
    }

    /// Changes the filter at its place, as the filters are then.
    private func edit(_ index: Int, _ apply: (inout FilterRule) -> Void) {
        change { rules in
            if index < rules.count { apply(&rules[index]) }
        }
    }
}
