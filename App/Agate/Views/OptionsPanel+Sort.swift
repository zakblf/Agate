import AppKit
import SwiftUI
import VaultKit

// MARK: Sort and choices

/// The view's sort, one rule a line: its field and its order. A click
/// opens the rule on its own page.
struct SortPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        let rules = view.sort ?? []
        let fields = ViewEngine.allFields(base.config)
        let used = Set(rules.map(\.field))
        let unused = fields.filter { !used.contains($0.id) }
        VStack(alignment: .leading, spacing: 0) {
            if rules.isEmpty {
                PanelHint(text: String(localized: "Notes show the most recently changed first."))
                    .padding(.top, 4)
            }
            ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                let field = ViewEngine.field(rule.field, in: base.config)
                PanelRow(title: field.name, symbol: field.symbol, value: rule.dir.label, opensPage: true) {
                    window.optionsPath.append(.sortRule(index))
                }
            }
            PanelDivider()
            PanelRow(title: rules.isEmpty ? String(localized: "Sort By") : String(localized: "Then Sort By"), symbol: "plus", isEnabled: !unused.isEmpty) {
                guard let field = unused.first else { return }
                change.apply { $0.sort = ($0.sort ?? []) + [SortRule(field: field.id, dir: .asc)] }
                window.optionsPath.append(.sortRule(rules.count))
            }
            if !rules.isEmpty {
                PanelRow(title: String(localized: "Clear Sort"), symbol: "xmark") { change.apply { $0.sort = nil } }
            }
        }
    }

    private var change: ViewChanger {
        ViewChanger(model: model, baseID: base.id, viewID: view.id)
    }
}

/// One rule of the view's sort: the field it is on, its order, and
/// removing it.
struct SortRulePage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let view: ViewConfig
    let index: Int

    var body: some View {
        let rules = view.sort ?? []
        if index < rules.count {
            let rule = rules[index]
            let fields = ViewEngine.allFields(base.config)
            // A field another rule sorts on is not offered again.
            let others = Set(rules.enumerated().filter { $0.offset != index }.map(\.element.field))
            VStack(alignment: .leading, spacing: 0) {
                PanelSection(title: String(localized: "Order"))
                ForEach([SortRule.Direction.asc, .desc], id: \.self) { dir in
                    CheckRow(title: dir.label, isOn: rule.dir == dir) { edit { $0.dir = dir } }
                }
                PanelSection(title: String(localized: "Field"))
                let candidates = fields.filter { !others.contains($0.id) }
                PanelScroll(isLong: candidates.count > 8, height: 240) {
                    ForEach(candidates) { field in
                        CheckRow(title: field.name, symbol: field.symbol, isOn: rule.field == field.id) {
                            edit { $0.field = field.id }
                        }
                    }
                }
                PanelDivider()
                PanelRow(title: String(localized: "Remove This Sort"), isDestructive: true) {
                    window.optionsPath.removeLast()
                    change.apply { view in
                        guard var sort = view.sort, index < sort.count else { return }
                        sort.remove(at: index)
                        view.sort = sort.nilIfEmpty
                    }
                }
            }
        } else {
            // Removed meanwhile, here or elsewhere.
            Color.clear
                .frame(height: 1)
                .onAppear { window.optionsPath.removeLast() }
        }
    }

    private var change: ViewChanger {
        ViewChanger(model: model, baseID: base.id, viewID: view.id)
    }

    /// Changes the rule at its place, as the view is then.
    private func edit(_ apply: (inout SortRule) -> Void) {
        change.apply { view in
            guard var sort = view.sort, index < sort.count else { return }
            apply(&sort[index])
            view.sort = sort
        }
    }
}

extension SortRule.Direction {
    var label: String {
        switch self {
        case .asc: String(localized: "Ascending")
        case .desc: String(localized: "Descending")
        }
    }
}

/// The fields one setting of the view can be, the one it is checked. A
/// pick goes back to the panel's first page.
struct ChoicePage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let view: ViewConfig
    let choice: ViewChoice

    private var change: ViewChanger {
        ViewChanger(model: model, baseID: base.id, viewID: view.id)
    }

    var body: some View {
        let candidates = ViewEngine.allFields(base.config).filter { field in
            field.id != "title" && (choice.types.map { $0.contains(field.type) } ?? true)
        }
        let current = view[keyPath: choice.keyPath]
        VStack(alignment: .leading, spacing: 0) {
            if let noField = choice.noFieldTitle {
                CheckRow(title: noField, isOn: current == nil) { set(nil) }
            }
            ForEach(candidates) { field in
                CheckRow(title: field.name, symbol: field.symbol, isOn: current == field.id) { set(field.id) }
            }
            if candidates.isEmpty, choice.noFieldTitle == nil {
                PanelHint(text: String(localized: "Columns are the options of a Select field, such as Status. The base has none yet."))
                    .padding(.top, 4)
                PanelRow(title: String(localized: "Add a Field"), symbol: "plus") {
                    window.optionsPath = [window.optionsPath.first ?? .root, .fields]
                }
            }
        }
    }

    private func set(_ id: String?) {
        let keyPath = choice.keyPath
        change.apply { $0[keyPath: keyPath] = id }
        window.optionsPath.removeLast()
    }
}

/// The category the base is in, in the sidebar.
struct CategoryPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode

    var body: some View {
        let current = model.category(of: base)
        VStack(alignment: .leading, spacing: 0) {
            CheckRow(title: String(localized: "None"), isOn: current == nil) { put(nil) }
            ForEach(model.categoryNames, id: \.self) { name in
                CheckRow(title: name, isOn: current == name) { put(name) }
            }
            PanelDivider()
            PanelRow(title: String(localized: "New Collection…"), symbol: "rectangle.stack.badge.plus") {
                window.optionsPath = []
                model.sheet = .name(.newCategory)
            }
        }
    }

    private func put(_ category: String?) {
        if let base = model.base(id: self.base.id) { model.move(base, to: category, before: nil) }
        window.optionsPath.removeLast()
    }
}
