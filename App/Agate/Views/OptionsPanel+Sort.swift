import SwiftUI
import VaultKit

/// The view's sort, one rule a line: its field and its order, each in its
/// menu.
struct SortPage: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        let rules = view.sort ?? []
        let fields = ViewEngine.allFields(base.config)
        let unused = fields.filter { field in !rules.contains { $0.field == field.id } }
        OptionsForm {
            OptionsSection(hint: rules.isEmpty ? String(localized: "Notes show the most recently changed first.") : nil) {
                ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                    // A field another rule sorts on is not offered again.
                    line(rule, at: index, fields: fields.filter { $0.id == rule.field || unused.contains($0) })
                }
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

    private func line(_ rule: SortRule, at index: Int, fields: [FieldDefinition]) -> some View {
        HStack(spacing: 6) {
            ValueMenu(value: fields.first { $0.id == rule.field }?.name ?? rule.field) {
                Picker("Field", selection: Binding(get: { rule.field }, set: { id in edit(index) { $0.field = id } })) {
                    ForEach(fields) { Label($0.name, systemImage: $0.symbol).tag($0.id) }
                }
            }
            Spacer(minLength: 0)
            ValueMenu(value: rule.dir.label) {
                Picker("Order", selection: Binding(get: { rule.dir }, set: { dir in edit(index) { $0.dir = dir } })) {
                    ForEach([SortRule.Direction.asc, .desc], id: \.self) { Text($0.label) }
                }
            }
            Button("Remove This Sort", systemImage: "minus.circle") {
                change { view in
                    guard var sort = view.sort, index < sort.count else { return }
                    sort.remove(at: index)
                    view.sort = sort.nilIfEmpty
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Remove This Sort")
        }
    }

    private func change(_ apply: (inout ViewConfig) -> Void) {
        ViewChanger(model: model, baseID: base.id, viewID: view.id).apply(apply)
    }

    /// Changes the rule at its place, as the view is then.
    private func edit(_ index: Int, _ apply: (inout SortRule) -> Void) {
        change { view in
            guard var sort = view.sort, index < sort.count else { return }
            apply(&sort[index])
            view.sort = sort
        }
    }
}
