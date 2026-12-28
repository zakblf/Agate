import SwiftUI
import VaultKit

// The pages of Options that list what one line can be: a line says what it
// is now, and opens its choices, the one made checked.

/// What such a page is about.
enum OptionsChoice: Hashable {
    /// Home's collections and cards, and Recent's lines.
    case homeCollections, homeCoverFormat, homeCardSize, recentSort, recentRowSize, recentCoverFormat
    /// How a base's views show in the toolbar.
    case viewTabs
    /// How much of its picture a note's banner shows, and the field it
    /// takes it from.
    case bannerStyle, bannerImage
    case collection
    /// The color of a base's folder on Home.
    case baseColor
    /// The type of one of the base's fields, by id.
    case fieldType(String)
    /// The layout of a view to make.
    case newView
    /// The field one setting of the open view uses.
    case viewField(ViewChoice)
    case coverFormat, fieldStyle, rowSize, openNotes
    /// What the open view's filter at this place looks at, and how.
    case filterField(Int), filterCondition(Int), filterValue(Int)
    /// What the open view's sort at this place goes by, and its order.
    case sortField(Int), sortOrder(Int)

    var title: String {
        switch self {
        case .homeCollections: String(localized: "Show Collections As")
        case .recentSort, .sortField: String(localized: "Sort By")
        case .recentRowSize, .rowSize: String(localized: "Row Size")
        case .viewTabs: String(localized: "Show Views As")
        case .bannerStyle: String(localized: "Note Banner")
        case .bannerImage: String(localized: "Banner Image")
        case .collection: String(localized: "Collection")
        case .baseColor: String(localized: "Color")
        case .fieldType: String(localized: "Type")
        case .newView: String(localized: "New View")
        case .viewField(let choice): choice.title
        case .homeCoverFormat, .recentCoverFormat, .coverFormat: String(localized: "Cover Format")
        case .homeCardSize: String(localized: "Card Size")
        case .fieldStyle: String(localized: "Field Style")
        case .openNotes: String(localized: "Open Notes")
        case .filterField: String(localized: "Field")
        case .filterCondition: String(localized: "Condition")
        case .filterValue: String(localized: "Value")
        case .sortOrder: String(localized: "Order")
        }
    }
}

extension PageLine where Icon == Image {
    /// A line that opens its choices, the one made on the right.
    init(_ choice: OptionsChoice, symbol: String, value: String) {
        self.init(choice.title, symbol: symbol, value: value, page: .choice(choice))
    }
}

// MARK: The choices

/// Choices, one a line. Picking one goes back to the line they are for, as
/// the system's own pages of choices do.
struct ChoiceList<Value: Hashable>: View {
    let values: [Value]
    let current: Value?
    /// A line under a name that does not say what it does.
    var detail: ((Value) -> String)?
    var symbol: ((Value) -> String)?
    /// A dot of its color before a name.
    var color: ((Value) -> Color?)?
    let name: (Value) -> String
    let pick: (Value) -> Void

    var body: some View {
        OptionsForm {
            OptionsSection {
                ForEach(values, id: \.self) { value in
                    ChoiceLine(
                        title: name(value), detail: detail?(value), symbol: symbol?(value), color: color?(value),
                        isOn: value == current
                    ) { pick(value) }
                }
            }
        }
    }
}

/// One choice, checked once it is the one.
private struct ChoiceLine: View {
    @Environment(WindowModel.self) private var window
    let title: String
    let detail: String?
    let symbol: String?
    var color: Color?
    let isOn: Bool
    let pick: () -> Void

    var body: some View {
        Button {
            pick()
            if case .choice = window.optionsPath.last { window.optionsPath.removeLast() }
        } label: {
            HStack(spacing: 8) {
                if let symbol {
                    Label(title, systemImage: symbol)
                } else if let color {
                    Label { Text(title) } icon: { Image(nsImage: MenuIcon.dot(color)) }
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

// MARK: Home and Recent

/// What a line of Home's or Recent's options can be.
struct HomeChoicePage: View {
    @Environment(AppModel.self) private var model
    let choice: OptionsChoice

    var body: some View {
        switch choice {
        case .homeCollections: list(HomePrefs.collectionTabsStyles, \.collectionTabs) { $0.title }
        case .homeCoverFormat: list(HomePrefs.homeCoverFormats, \.homeCoverFormat, symbol: { $0.symbol }) { $0.fullTitle }
        case .homeCardSize: list(HomeCardSize.allCases, \.homeCardSize) { $0.title }
        case .recentSort: list(HomePrefs.Sort.allCases, \.sort) { $0.title }
        case .recentRowSize: list(RowSize.allCases, \.recentRowSize) { $0.title }
        case .recentCoverFormat: list(CoverFormat.allCases, \.coverFormat, symbol: { $0.symbol }) { $0.fullTitle }
        default: PageGone()
        }
    }

    private func list<Value: Hashable>(
        _ values: [Value], _ path: WritableKeyPath<HomePrefs, Value>, symbol: ((Value) -> String)? = nil,
        name: @escaping (Value) -> String
    ) -> some View {
        let selection = model.homePref(path)
        return ChoiceList(values: values, current: selection.wrappedValue, symbol: symbol, name: name) {
            selection.wrappedValue = $0
        }
    }
}

// MARK: A base

/// What a line of a base's options, or of its open view's, can be.
struct ChoicePage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let choice: OptionsChoice
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        switch choice {
        case .homeCollections, .homeCoverFormat, .homeCardSize, .recentSort, .recentRowSize, .recentCoverFormat: PageGone()
        case .viewTabs:
            ChoiceList(
                values: ViewTabsStyle.allCases, current: base.config?.viewTabs ?? .auto, name: { $0.title }
            ) { style in
                model.updateConfig(of: base) { $0.viewTabs = style == .auto ? nil : style }
            }
        case .bannerStyle:
            ChoiceList(
                values: BannerStyle.allCases, current: base.config?.bannerStyle ?? .whole, detail: { $0.example },
                name: { $0.title }
            ) { style in model.updateConfig(of: base) { $0.bannerStyle = style } }
        case .bannerImage:
            fields(base.config?.shownPictures ?? [], base.config?.bannerField) { id in
                model.updateConfig(of: base) { $0.banner = id }
            }
        case .collection: collection
        case .baseColor:
            ChoiceList(
                values: [nil] + BaseColor.ofFolders, current: .some(base.config?.color.flatMap(BaseColor.init)),
                color: { $0?.color ?? Theme.accent }, name: { $0?.label ?? String(localized: "Accent Color") }
            ) { color in model.updateConfig(of: base) { $0.color = color?.rawValue } }
        case .fieldType(let id): fieldType(id)
        case .newView: newView
        case .viewField(let choice): viewField(choice)
        case .coverFormat:
            ChoiceList(
                values: CoverFormat.allCases, current: view.coverFormat ?? .landscape, symbol: { $0.symbol },
                name: { $0.fullTitle }
            ) { format in
                change { view in
                    view.coverFormat = format
                    view.coverRatio = nil
                    view.coverSize = nil
                }
            }
        case .fieldStyle:
            ChoiceList(
                values: FieldStyle.allCases, current: view.shownFieldStyle, detail: { $0.example }, name: { $0.title }
            ) { style in change { $0.fieldStyle = style == $0.defaultFieldStyle ? nil : style } }
        case .rowSize:
            ChoiceList(values: RowSize.allCases, current: view.rowSize ?? .large, name: { $0.title }) { size in
                change { $0.rowSize = size == .large ? nil : size }
            }
        case .openNotes:
            ChoiceList(
                values: [false, true], current: view.open == .full,
                symbol: { $0 ? "rectangle.inset.filled" : "rectangle.righthalf.inset.filled" }, name: { ViewPage.openTitle($0) }
            ) { full in change { $0.open = full ? .full : nil } }
        case .filterField(let index): filterField(index)
        case .filterCondition(let index): filterCondition(index)
        case .filterValue(let index): filterValue(index)
        case .sortField(let index): sortField(index)
        case .sortOrder(let index): sortOrder(index)
        }
    }

    private func fields(_ fields: [FieldDefinition], _ current: String?, pick: @escaping (String) -> Void) -> some View {
        ChoiceList(values: fields, current: fields.first { $0.id == current }, symbol: { $0.symbol }, name: { $0.name }) {
            pick($0.id)
        }
    }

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

    /// The base's collection in the sidebar, none, or a new one named.
    private var collection: some View {
        let current = model.category(of: base)
        return OptionsForm {
            OptionsSection {
                ChoiceLine(title: String(localized: "None"), detail: nil, symbol: nil, isOn: current == nil) { put(nil) }
                ForEach(model.categoryNames, id: \.self) { name in
                    ChoiceLine(title: name, detail: nil, symbol: nil, isOn: name == current) { put(name) }
                }
            }
            OptionsSection {
                ActionLine(String(localized: "New Collection…"), symbol: "rectangle.stack.badge.plus") {
                    // The bubble goes before what acts on the window.
                    window.optionsPath = []
                    model.sheet = .name(.newCategory(with: base.id))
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
            ChoiceList(
                values: FieldType.choosable.contains(field.type) ? FieldType.choosable : FieldType.choosable + [field.type],
                current: field.type, symbol: { $0.symbol }, name: { $0.label }
            ) { type in
                guard type != field.type else { return }
                var changed = field
                changed.type = type
                model.updateField(changed, in: base)
            }
        } else {
            PageGone()
        }
    }

    // MARK: The open view

    private func change(_ apply: (inout ViewConfig) -> Void) {
        model.changeView(view.id, in: base.id, apply)
    }

    /// None, then the fields the setting can be.
    private func viewField(_ choice: ViewChoice) -> some View {
        let fields = choice.fields(in: base.config)
        func field(_ id: String?) -> FieldDefinition? { fields.first { $0.id == id } }
        return ChoiceList(
            values: [nil] + fields.map { String?.some($0.id) }, current: .some(field(choice.field(of: view, in: base.config))?.id),
            symbol: { field($0)?.symbol ?? "nosign" }, name: { field($0)?.name ?? String(localized: "None") }
        ) { id in change { choice.set(id, of: &$0) } }
    }

    // MARK: A sort

    @ViewBuilder
    private func sortField(_ index: Int) -> some View {
        let rules = view.sort ?? []
        if rules.indices.contains(index) {
            // A field another rule sorts on is not offered again.
            let taken = Set(rules.map(\.field)).subtracting([rules[index].field])
            fields(ViewEngine.allFields(base.config).filter { !taken.contains($0.id) }, rules[index].field) { id in
                editSort(index) { $0.field = id }
            }
        } else {
            PageGone()
        }
    }

    @ViewBuilder
    private func sortOrder(_ index: Int) -> some View {
        if let rules = view.sort, rules.indices.contains(index) {
            ChoiceList(
                values: [SortRule.Direction.asc, .desc], current: rules[index].dir, symbol: { $0.symbol }, name: { $0.label }
            ) { dir in editSort(index) { $0.dir = dir } }
        } else {
            PageGone()
        }
    }

    /// Changes the rule at its place, as the view is then.
    private func editSort(_ index: Int, _ apply: (inout SortRule) -> Void) {
        change { view in
            guard var sort = view.sort, index < sort.count else { return }
            apply(&sort[index])
            view.sort = sort
        }
    }

    // MARK: A filter

    private func rule(_ index: Int) -> FilterRule? {
        let rules = window.filterRules(of: view, in: base)
        return rules.indices.contains(index) ? rules[index] : nil
    }

    private func editFilter(_ index: Int, _ apply: (inout FilterRule) -> Void) {
        window.editFilters(of: view, in: base) { rules in
            if index < rules.count { apply(&rules[index]) }
        }
    }

    @ViewBuilder
    private func filterField(_ index: Int) -> some View {
        if let rule = rule(index) {
            fields(ViewEngine.allFields(base.config), rule.field) { id in
                // Another field starts the filter over.
                guard id != rule.field else { return }
                editFilter(index) { $0 = .new(for: ViewEngine.field(id, in: base.config)) }
            }
        } else {
            PageGone()
        }
    }

    @ViewBuilder
    private func filterCondition(_ index: Int) -> some View {
        if let rule = rule(index) {
            ChoiceList(
                values: FilterRule.Operator.available(for: ViewEngine.field(rule.field, in: base.config).type),
                current: rule.op, name: { $0.label }
            ) { op in editFilter(index) { $0.op = op } }
        } else {
            PageGone()
        }
    }

    @ViewBuilder
    private func filterValue(_ index: Int) -> some View {
        if let rule = rule(index) {
            let field = ViewEngine.field(rule.field, in: base.config)
            let isCheckbox = field.type == .checkbox
            ChoiceList(
                values: isCheckbox ? ["true", "false"] : field.options ?? [], current: rule.value,
                name: { isCheckbox ? FilterRule.checkboxTitle($0) : $0 }
            ) { value in editFilter(index) { $0.value = value } }
        } else {
            PageGone()
        }
    }
}
