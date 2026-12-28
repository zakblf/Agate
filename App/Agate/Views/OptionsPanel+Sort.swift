import SwiftUI
import VaultKit

/// The view's sort, a group for each rule: its field and its order.
struct SortPage: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        let rules = view.sort ?? []
        let fields = ViewEngine.allFields(base.config)
        let unused = fields.filter { field in !rules.contains { $0.field == field.id } }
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
        let field = ViewEngine.field(rule.field, in: base.config)
        PageLine(.sortField(index), symbol: field.symbol, value: field.name)
        PageLine(.sortOrder(index), symbol: rule.dir.symbol, value: rule.dir.label)
        ActionLine(String(localized: "Remove This Sort"), symbol: "trash", isDestructive: true) {
            change { view in
                guard var sort = view.sort, index < sort.count else { return }
                sort.remove(at: index)
                view.sort = sort.nilIfEmpty
            }
        }
    }

    private func change(_ apply: (inout ViewConfig) -> Void) {
        model.changeView(view.id, in: base.id, apply)
    }
}
