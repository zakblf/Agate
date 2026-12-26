import SwiftUI
import VaultKit

// The pages of Options that list what one line can be, when its choices
// are too many to be side by side on the line.

/// What such a page is about.
enum OptionsChoice: Hashable {
    /// The layout of a view to make.
    case newView
    /// The field one setting of the open view uses.
    case viewField(ViewChoice)
    /// How a view's cards show their fields.
    case fieldStyle
    /// How much of its picture a note's banner shows.
    case bannerStyle
    /// The field it takes the picture from.
    case bannerImage
    case collection
    /// The type of one of the base's fields, by id.
    case fieldType(String)
    /// What the open view's filter at this place looks at, and how.
    case filterField(Int), filterCondition(Int), filterValue(Int)
    /// The field the open view's sort at this place goes by.
    case sortField(Int)

    var title: String {
        switch self {
        case .newView: String(localized: "New View")
        case .viewField(let choice): choice.title
        case .fieldStyle: String(localized: "Field Style")
        case .bannerStyle: String(localized: "Note Banner")
        case .bannerImage: String(localized: "Banner Image")
        case .collection: String(localized: "Collection")
        case .fieldType: String(localized: "Type")
        case .filterField: String(localized: "Field")
        case .filterCondition: String(localized: "Condition")
        case .filterValue: String(localized: "Value")
        case .sortField: String(localized: "Sort By")
        }
    }
}

/// The choices of a line, the one made checked. Picking one goes back to
/// the line, as the system's own pages of choices do.
struct ChoicePage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let choice: OptionsChoice
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        switch choice {
        case .newView: newView
        case .viewField(let choice): viewField(choice)
        case .fieldStyle: fieldStyle
        case .bannerStyle: bannerStyle
        case .bannerImage:
            fieldList(base.config?.shownPictures ?? [], base.config?.bannerField) { id in
                model.updateConfig(of: base) { $0.banner = id }
            }
        case .collection: collection
        case .fieldType(let id): fieldType(id)
        case .filterField(let index): filterField(index)
        case .filterCondition(let index): filterCondition(index)
        case .filterValue(let index): filterValue(index)
        case .sortField(let index): sortField(index)
        }
    }

    private func goBack() {
        if window.optionsPath.last == .choice(choice) { window.optionsPath.removeLast() }
    }

    private func line(
        _ title: String, detail: String? = nil, symbol: String? = nil, isOn: Bool, pick: @escaping () -> Void
    ) -> some View {
        ChoiceLine(title: title, detail: detail, symbol: symbol, isOn: isOn) {
            pick()
            goBack()
        }
    }

    private func fieldList(_ fields: [FieldDefinition], _ current: String?, pick: @escaping (String) -> Void) -> some View {
        OptionsForm {
            OptionsSection {
                ForEach(fields) { field in
                    line(field.name, symbol: field.symbol, isOn: field.id == current) { pick(field.id) }
                }
            }
        }
    }

    // MARK: The base

    private var newView: some View {
        OptionsForm {
            OptionsSection {
                ForEach(ViewType.layouts, id: \.self) { type in
                    ActionLine(type.defaultName, symbol: type.symbol) {
                        model.addView(type)
                        window.optionsPath = OptionsPage.views.path + [.view]
                    }
                }
            }
        }
    }

    private var bannerStyle: some View {
        let current = base.config?.bannerStyle ?? .whole
        return OptionsForm {
            OptionsSection {
                ForEach(BannerStyle.allCases, id: \.self) { style in
                    line(style.title, detail: style.example, isOn: style == current) {
                        model.updateConfig(of: base) { $0.bannerStyle = style }
                    }
                }
            }
        }
    }

    /// The base's collection in the sidebar, none, or a new one named.
    private var collection: some View {
        let current = model.category(of: base)
        return OptionsForm {
            OptionsSection {
                line(String(localized: "None"), isOn: current == nil) { put(nil) }
                ForEach(model.categoryNames, id: \.self) { name in
                    line(name, isOn: name == current) { put(name) }
                }
            }
            OptionsSection {
                ActionLine(String(localized: "New Collection…"), symbol: "plus") {
                    // The bubble goes before what acts on the window.
                    window.optionsPath = []
                    model.sheet = .name(.newCategory)
                }
            }
        }
    }

    private func put(_ category: String?) {
        if let base = model.base(id: base.id) { model.move(base, to: category, before: nil) }
    }

    @ViewBuilder
    private func fieldType(_ id: String) -> some View {
        if let field = base.config?.field(id) {
            let types = FieldType.choosable.contains(field.type) ? FieldType.choosable : FieldType.choosable + [field.type]
            OptionsForm {
                OptionsSection {
                    ForEach(types, id: \.self) { type in
                        line(type.label, symbol: type.symbol, isOn: type == field.type) {
                            var changed = field
                            changed.type = type
                            if changed != field { model.updateField(changed, in: base) }
                        }
                    }
                }
            }
        } else {
            PageGone()
        }
    }

    // MARK: The open view

    private func change(_ apply: (inout ViewConfig) -> Void) {
        ViewChanger(model: model, baseID: base.id, viewID: view.id).apply(apply)
    }

    private func viewField(_ choice: ViewChoice) -> some View {
        let current = choice.field(of: view, in: base.config)
        return OptionsForm {
            OptionsSection {
                line(String(localized: "None"), symbol: "nosign", isOn: current == nil) { change { choice.set(nil, of: &$0) } }
                ForEach(choice.fields(in: base.config)) { field in
                    line(field.name, symbol: field.symbol, isOn: field.id == current) {
                        change { choice.set(field.id, of: &$0) }
                    }
                }
            }
        }
    }

    private var fieldStyle: some View {
        OptionsForm {
            OptionsSection {
                ForEach(FieldStyle.allCases, id: \.self) { style in
                    line(style.title, detail: style.example, isOn: style == view.shownFieldStyle) {
                        change { $0.fieldStyle = style == $0.defaultFieldStyle ? nil : style }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func sortField(_ index: Int) -> some View {
        let rules = view.sort ?? []
        if rules.indices.contains(index) {
            // A field another rule sorts on is not offered again.
            let taken = Set(rules.map(\.field)).subtracting([rules[index].field])
            fieldList(ViewEngine.allFields(base.config).filter { !taken.contains($0.id) }, rules[index].field) { id in
                change { view in
                    guard var sort = view.sort, index < sort.count else { return }
                    sort[index].field = id
                    view.sort = sort
                }
            }
        } else {
            PageGone()
        }
    }

    // MARK: A filter

    private func rule(_ index: Int) -> FilterRule? {
        let rules = window.filterRules(of: view)
        return rules.indices.contains(index) ? rules[index] : nil
    }

    private func edit(_ index: Int, _ apply: (inout FilterRule) -> Void) {
        window.editFilters(of: view, model: model) { rules in
            if index < rules.count { apply(&rules[index]) }
        }
    }

    @ViewBuilder
    private func filterField(_ index: Int) -> some View {
        if let rule = rule(index) {
            fieldList(ViewEngine.allFields(base.config), rule.field) { id in
                // Another field starts the filter over.
                guard id != rule.field else { return }
                edit(index) { $0 = .new(for: ViewEngine.field(id, in: base.config)) }
            }
        } else {
            PageGone()
        }
    }

    @ViewBuilder
    private func filterCondition(_ index: Int) -> some View {
        if let rule = rule(index) {
            let field = ViewEngine.field(rule.field, in: base.config)
            OptionsForm {
                OptionsSection {
                    ForEach(FilterRule.Operator.available(for: field.type), id: \.self) { op in
                        line(op.label, isOn: op == rule.op) { edit(index) { $0.op = op } }
                    }
                }
            }
        } else {
            PageGone()
        }
    }

    @ViewBuilder
    private func filterValue(_ index: Int) -> some View {
        if let rule = rule(index) {
            let options = ViewEngine.field(rule.field, in: base.config).options ?? []
            OptionsForm {
                OptionsSection {
                    ForEach(options, id: \.self) { option in
                        line(option, isOn: option == rule.value) { edit(index) { $0.value = option } }
                    }
                }
            }
        } else {
            PageGone()
        }
    }
}

/// One choice of a page of them, checked once it is the one.
private struct ChoiceLine: View {
    let title: String
    /// What it does, under its name, when that does not say it.
    let detail: String?
    let symbol: String?
    let isOn: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                if let symbol {
                    Label(title, systemImage: symbol)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .lineLimit(1)
                        if let detail {
                            Text(detail)
                                .font(Theme.small)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.accent)
                    .opacity(isOn ? 1 : 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
