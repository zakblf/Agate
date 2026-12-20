import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// MARK: Sort, filter and choices

/// The view's sort, one rule a line: its field and its order. Swipe to
/// remove one.
struct SortPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        let rules = view.sort ?? []
        let fields = ViewEngine.allFields(model.config(of: node))
        let unused = fields.filter { field in !rules.contains { $0.field == field.id } }
        Form {
            Section {
                ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                    HStack(spacing: 10) {
                        Picker("Field", selection: Binding(get: { rule.field }, set: { id in edit { if index < $0.count { $0[index].field = id } } })) {
                            ForEach(fields) { field in
                                Text(field.name).tag(field.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .fixedSize()
                        Spacer(minLength: 8)
                        Picker("Order", selection: Binding(get: { rule.dir }, set: { dir in edit { if index < $0.count { $0[index].dir = dir } } })) {
                            Text("Asc").tag(SortRule.Direction.asc)
                            Text("Desc").tag(SortRule.Direction.desc)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 120)
                    }
                }
                .onDelete { offsets in
                    edit { $0.remove(atOffsets: offsets) }
                }
                Menu {
                    ForEach(unused) { field in
                        Button(field.name) {
                            edit { $0.append(SortRule(field: field.id, dir: .asc)) }
                        }
                    }
                } label: {
                    Label(rules.isEmpty ? "Sort By" : "Then Sort By", systemImage: "plus")
                }
                .foregroundStyle(unused.isEmpty ? Theme.tertiaryText : Color.primary)
                .disabled(unused.isEmpty)
            } footer: {
                if rules.isEmpty {
                    Text("Notes show the most recently changed first.")
                }
            }
            .listRowBackground(Color.clear)
            if !rules.isEmpty {
                Section {
                    Button(role: .destructive) {
                        edit { $0.removeAll() }
                    } label: {
                        DestructiveLabel(String(localized: "Clear Sort"))
                    }
                }
                .listRowBackground(Color.clear)
            }
        }
        .panelBackground()
        .labelStyle(.row)
        .navigationTitle("Sort")
    }

    /// Changes the rules as they are then; none left means the default.
    private func edit(_ apply: @escaping @Sendable (inout [SortRule]) -> Void) {
        Task {
            await model.updateView(view.id, of: node) { view in
                var sort = view.sort ?? []
                apply(&sort)
                view.sort = sort.isEmpty ? nil : sort
            }
        }
    }
}

/// The view's filters, each a field, a condition and a value. Saved after
/// a pause and when the page closes; a filter without its value yet
/// filters nothing.
struct FilterPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    @State private var rules: [FilterRule] = []
    @State private var isLoaded = false
    @State private var saveTask: Task<Void, Never>?

    private var fields: [FieldDefinition] { ViewEngine.allFields(model.config(of: node)) }

    /// The field a new filter starts on: one whose value is typed, the
    /// title if the base has none.
    private var firstField: FieldDefinition {
        fields.first { $0.id != "title" && [.text, .number, .url].contains($0.type) }
            ?? fields.first { $0.id == "title" } ?? fields[0]
    }

    var body: some View {
        Form {
            if rules.isEmpty {
                Section {
                    Text("No filters: \(view.name) shows every note of \(model.displayName(node)).")
                        .foregroundStyle(Theme.secondaryText)
                }
                .listRowBackground(Color.clear)
            }
            ForEach(rules.indices, id: \.self) { index in
                Section {
                    FilterRuleRows(rule: binding(index), fields: fields)
                    Button(role: .destructive) {
                        if index < rules.count { rules.remove(at: index) }
                    } label: {
                        DestructiveLabel(String(localized: "Remove Filter"))
                    }
                }
                .listRowBackground(Color.clear)
            }
            Section {
                Button {
                    rules.append(FilterRule.new(for: firstField))
                } label: {
                    Label("Add Filter", systemImage: "plus")
                }
                .foregroundStyle(Color.primary)
                if !rules.isEmpty {
                    Button(role: .destructive) { rules.removeAll() } label: {
                        DestructiveLabel(String(localized: "Clear All"))
                    }
                }
            } footer: {
                if !rules.isEmpty {
                    Text("New notes made in this view get the “is” values.")
                }
            }
            .listRowBackground(Color.clear)
        }
        .panelBackground()
        .labelStyle(.row)
        .navigationTitle("Filter")
        .onAppear {
            rules = view.filter ?? []
            isLoaded = true
        }
        .onChange(of: rules) { _, _ in scheduleSave() }
        .onDisappear(perform: save)
    }

    /// A rule's binding that stays harmless while a removed one is still
    /// on screen.
    private func binding(_ index: Int) -> Binding<FilterRule> {
        let fallback = index < rules.count ? rules[index] : FilterRule.new(for: firstField)
        return Binding(
            get: { index < rules.count ? rules[index] : fallback },
            set: { if index < rules.count { rules[index] = $0 } })
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            save()
        }
    }

    private func save() {
        saveTask?.cancel()
        guard isLoaded else { return }
        let complete = rules.filter { !$0.op.needsValue || !($0.value ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        let filter = complete.isEmpty ? nil : complete
        guard filter != model.currentView(of: node).filter else { return }
        let id = view.id
        Task { await model.updateView(id, of: node) { $0.filter = filter } }
    }
}

/// One filter: its field, its condition and its value.
struct FilterRuleRows: View {
    @Binding var rule: FilterRule
    let fields: [FieldDefinition]

    var body: some View {
        let field = fields.first { $0.id == rule.field } ?? fields[0]
        Picker("Field", selection: Binding(
            get: { rule.field },
            set: { id in
                guard id != rule.field, let field = fields.first(where: { $0.id == id }) else { return }
                rule = FilterRule.new(for: field)
            })) {
            ForEach(fields) { field in
                Text(field.name).tag(field.id)
            }
        }
        Picker("Condition", selection: $rule.op) {
            ForEach(FilterRule.Operator.available(for: field.type), id: \.self) { op in
                Text(op.label).tag(op)
            }
        }
        if rule.op.needsValue {
            valueEditor(field)
        }
    }

    @ViewBuilder
    private func valueEditor(_ field: FieldDefinition) -> some View {
        let value = Binding(get: { rule.value ?? "" }, set: { rule.value = $0 })
        let options = field.options ?? []
        switch field.type {
        case .select where !options.isEmpty, .multiSelect where !options.isEmpty:
            Picker("Value", selection: value) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
        case .checkbox:
            Picker("Value", selection: value) {
                Text("Checked").tag("true")
                Text("Unchecked").tag("false")
            }
        case .date:
            DatePicker(String(localized: "Value"), selection: Binding(
                get: { DateParsing.parse(rule.value ?? "") ?? Date() },
                set: { rule.value = DateParsing.dayString($0) }), displayedComponents: .date)
        default:
            TextField("Value", text: value)
        }
    }
}

/// The fields one setting of the view can be, the one it is checked. A
/// pick goes back to the first page.
struct ChoicePage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    let choice: ViewChoice
    @Binding var path: [OptionsPage]

    var body: some View {
        let candidates = ViewEngine.allFields(model.config(of: node)).filter { field in
            field.id != "title" && (choice.types.map { $0.contains(field.type) } ?? true)
        }
        let current = view[keyPath: choice.keyPath]
        Form {
            Section {
                if let noField = choice.noFieldTitle {
                    CheckRow(title: noField, isOn: current == nil) { set(nil) }
                }
                ForEach(candidates) { field in
                    CheckRow(title: field.name, symbol: field.type.symbol, isOn: current == field.id) { set(field.id) }
                }
            } footer: {
                if candidates.isEmpty, choice.noFieldTitle == nil {
                    Text("Columns are the options of a Select field, such as Status. Add one in Fields.")
                }
            }
            .listRowBackground(Color.clear)
        }
        .panelBackground()
        .labelStyle(.row)
        .navigationTitle(choice.title)
    }

    private func set(_ id: String?) {
        let choice = choice
        let viewID = view.id
        Task { await model.updateView(viewID, of: node) { $0[keyPath: choice.keyPath] = id } }
        if !path.isEmpty { path.removeLast() }
    }
}

/// The category the base is in, or a new one.
struct CategoryPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    @Binding var path: [OptionsPage]
    @State private var addsCategory = false
    @State private var newName = ""

    var body: some View {
        let current = model.category(of: node)
        Form {
            Section {
                CheckRow(title: String(localized: "None"), isOn: current == nil) { put(nil) }
                ForEach(model.categoryNames, id: \.self) { name in
                    CheckRow(title: name, isOn: current == name) { put(name) }
                }
            }
            .listRowBackground(Color.clear)
            Section {
                Button {
                    newName = ""
                    addsCategory = true
                } label: {
                    Label("New Collection", systemImage: "plus")
                }
                .foregroundStyle(Color.primary)
            }
            .listRowBackground(Color.clear)
        }
        .panelBackground()
        .labelStyle(.row)
        .navigationTitle("Collection")
        .nameCapsule(
            String(localized: "New Collection"), isPresented: $addsCategory, name: $newName,
            placeholder: String(localized: "Collection Name"), action: String(localized: "Create")
        ) {
            let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
            Task {
                await model.createCategory(named: name)
                if model.categoryNames.contains(name) { await model.setCategory(name, of: node) }
            }
        }
    }

    private func put(_ category: String?) {
        Task { await model.setCategory(category, of: node) }
        if !path.isEmpty { path.removeLast() }
    }
}

/// A row with a checkmark when it is the one picked.
struct CheckRow: View {
    let title: String
    var symbol: String?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                if let symbol {
                    Label(title, systemImage: symbol)
                } else {
                    Text(title)
                }
                Spacer(minLength: 8)
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .contentShape(.rect)
        }
        .foregroundStyle(Color.primary)
    }
}
