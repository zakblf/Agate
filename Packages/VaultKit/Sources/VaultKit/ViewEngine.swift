import Foundation

/// A run of items sharing one value of the field a view is grouped by.
public struct ItemGroup: Sendable, Hashable, Identifiable {
    /// The value, or nil for items where the field is empty.
    public var value: String?
    public var items: [BaseItem]

    public var id: String { value ?? "\u{0}" }

    public init(value: String?, items: [BaseItem]) {
        self.value = value
        self.items = items
    }
}

/// Turns a base's items into what a view shows: filtered, sorted and
/// optionally grouped. Pure functions, so every view behaves the same way
/// and the rules can be tested without an interface.
public enum ViewEngine {
    /// Fields every item has, whatever its base defines. Tags are not one
    /// of them: a base that wants tags defines a field for them.
    public static let builtInFields: [FieldDefinition] = [
        FieldDefinition(id: "title", name: L10n.string("Title"), type: .text),
        FieldDefinition(id: "created", name: L10n.string("Created"), type: .date),
        FieldDefinition(id: "modified", name: L10n.string("Modified"), type: .date),
    ]

    public static func isBuiltIn(_ field: String) -> Bool {
        builtInFields.contains { $0.id == field }
    }

    /// The base's own fields followed by the built-in ones.
    public static func allFields(_ config: BaseConfig?) -> [FieldDefinition] {
        let own = config?.fields ?? []
        return own + builtInFields.filter { builtIn in !own.contains { $0.id == builtIn.id } }
    }

    public static func field(_ id: String, in config: BaseConfig?) -> FieldDefinition {
        allFields(config).first { $0.id == id } ?? FieldDefinition(id: id, name: id, type: .text)
    }

    /// The value of `field` for `item`; empty values are nil.
    public static func value(of item: BaseItem, field: String) -> PropertyValue? {
        let value: PropertyValue?
        switch field {
        case "title": value = .text(item.title)
        case "tags": value = .list(item.tags)
        case "created": value = .text(DateParsing.format(item.created))
        case "modified": value = .text(DateParsing.format(item.modified))
        default: value = item.properties[field]
        }
        switch value {
        case nil, .null?: return nil
        case .text(let s)? where s.trimmingCharacters(in: .whitespaces).isEmpty: return nil
        case .list(let l)? where l.isEmpty: return nil
        default: return value
        }
    }

    // MARK: Filter and sort

    public static func apply(_ view: ViewConfig, to items: [BaseItem], config: BaseConfig?) -> [BaseItem] {
        let rules = view.filter ?? []
        // Each rule's field looked up once, not once per note.
        let types = rules.map { field($0.field, in: config).type }
        let filtered = rules.isEmpty ? items : items.filter { item in
            rules.indices.allSatisfy { matches(item, rules[$0], type: types[$0]) }
        }
        return sort(filtered, by: view.sort ?? [], config: config)
    }

    public static func matches(_ item: BaseItem, _ rule: FilterRule, type: FieldType) -> Bool {
        let current = Self.value(of: item, field: rule.field)
        let target = (rule.value ?? "").trimmingCharacters(in: .whitespaces)
        switch rule.op {
        case .isEmpty:
            return isEmpty(current, type: type)
        case .isNotEmpty:
            return !isEmpty(current, type: type)
        case .is:
            return equals(current, target, type: type)
        case .isNot:
            return !equals(current, target, type: type)
        case .contains:
            guard let current else { return target.isEmpty }
            if case .list(let list) = current {
                return list.contains { $0.localizedStandardContains(target) }
            }
            return (current.textValue ?? "").localizedStandardContains(target)
        case .before, .after:
            guard current != nil, let left = orderKey(of: item, field: rule.field, type: type),
                  let right = orderKey(.text(target), type: type)
            else { return false }
            let result = compareKeys(left, right)
            return rule.op == .before ? result == .orderedAscending : result == .orderedDescending
        }
    }

    /// A box said to be checked, as typed.
    private static func isYes(_ text: String) -> Bool { ["true", "oui", "yes", "1", "x"].contains(text.lowercased()) }

    private static func isEmpty(_ value: PropertyValue?, type: FieldType) -> Bool {
        // An unchecked box counts as empty, so "is empty" finds the to-dos.
        if type == .checkbox { return value?.boolValue != true }
        return value == nil
    }

    private static func equals(_ value: PropertyValue?, _ target: String, type: FieldType) -> Bool {
        if type == .checkbox {
            return (value?.boolValue ?? false) == isYes(target)
        }
        guard let value else { return target.isEmpty }
        if case .list(let list) = value {
            return list.contains { same($0, target) }
        }
        if type == .number || type == .rating, let n = value.numberValue, let t = Double(target.replacingOccurrences(of: ",", with: ".")) {
            return n == t
        }
        if type == .date, let a = value.textValue.flatMap(DateParsing.parse), let b = DateParsing.parse(target) {
            return Calendar.current.isDate(a, inSameDayAs: b)
        }
        return same(value.textValue ?? "", target)
    }

    private static let dayStyle = Date.FormatStyle.dateTime.year().month().day()

    private static func folded(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    /// Sorts by each rule in turn. Empty values always come last; items
    /// that compare equal keep the newest first.
    public static func sort(_ items: [BaseItem], by rules: [SortRule], config: BaseConfig?) -> [BaseItem] {
        let rules = rules.isEmpty ? [SortRule(field: "modified", dir: .desc)] : rules
        let types = rules.map { field($0.field, in: config).type }
        // Positions are sorted, not the notes: moving a small key is far
        // cheaper than moving a note with all its values.
        let keys: [[OrderKey?]] = items.map { item in
            rules.indices.map { index in orderKey(of: item, field: rules[index].field, type: types[index]) }
        }
        let modified = items.map(\.modified)
        let ascending = rules.map { $0.dir == .asc }
        let order = items.indices.sorted { a, b in
            for index in rules.indices {
                switch (keys[a][index], keys[b][index]) {
                case (nil, nil): continue
                case (nil, _): return false
                case (_, nil): return true
                case let (x?, y?):
                    let result = compareKeys(x, y)
                    if result == .orderedSame { continue }
                    return ascending[index] ? result == .orderedAscending : result == .orderedDescending
                }
            }
            return modified[a] > modified[b]
        }
        return order.map { items[$0] }
    }

    enum OrderKey {
        case number(Double)
        case text(String)
    }

    /// The key `item` sorts by for `field`. The built-in dates are read
    /// as dates, not written out and parsed back.
    static func orderKey(of item: BaseItem, field: String, type: FieldType) -> OrderKey? {
        switch field {
        case "created": .number(item.created.timeIntervalSinceReferenceDate)
        case "modified": .number(item.modified.timeIntervalSinceReferenceDate)
        default: value(of: item, field: field).flatMap { orderKey($0, type: type) }
        }
    }

    static func orderKey(_ value: PropertyValue, type: FieldType) -> OrderKey? {
        switch type {
        case .number, .rating:
            return value.numberValue.map(OrderKey.number)
        case .date:
            return value.textValue.flatMap(DateParsing.parse).map { .number($0.timeIntervalSinceReferenceDate) }
        case .checkbox:
            return .number(value.boolValue == true ? 1 : 0)
        default:
            if case .number(let n) = value { return .number(n) }
            return value.textValue.map(OrderKey.text)
        }
    }

    static func compareKeys(_ a: OrderKey, _ b: OrderKey) -> ComparisonResult {
        switch (a, b) {
        case let (.number(x), .number(y)): x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame)
        case let (.text(x), .text(y)): x.localizedStandardCompare(y)
        case (.number, .text): .orderedAscending
        case (.text, .number): .orderedDescending
        }
    }

    // MARK: Groups

    /// Splits sorted items by the value of `fieldID`. A Choice field gives
    /// one group per option, in the base's order, even when empty (the
    /// Kanban columns); other values follow, then the items with no value.
    /// An item with several values (tags) appears in each of its groups.
    public static func groups(_ items: [BaseItem], by fieldID: String, config: BaseConfig?, includeEmptyOptions: Bool = true) -> [ItemGroup] {
        let definition = field(fieldID, in: config)
        var order: [String] = includeEmptyOptions ? (definition.options ?? []) : []
        var buckets: [String: [BaseItem]] = [:]
        var none: [BaseItem] = []
        // Values that differ only by case or accents share a group, named
        // like the base's option when there is one, else like the first.
        var keys: [String: String] = [:]
        for option in (definition.options ?? []).reversed() { keys[folded(option)] = option }
        var dayNames: [String: String] = [:]
        for item in items {
            let values = groupValues(of: item, field: definition, dayNames: &dayNames)
            if values.isEmpty {
                none.append(item)
                continue
            }
            for value in values {
                let fold = folded(value)
                let key = keys[fold] ?? value
                if keys[fold] == nil { keys[fold] = value }
                if buckets[key] == nil {
                    if !order.contains(key) { order.append(key) }
                    buckets[key] = []
                }
                buckets[key]!.append(item)
            }
        }
        if !includeEmptyOptions, let options = definition.options {
            order.sort { (options.firstIndex(of: $0) ?? .max) < (options.firstIndex(of: $1) ?? .max) }
        }
        var result = order.map { ItemGroup(value: $0, items: buckets[$0] ?? []) }
        if !none.isEmpty || (definition.type == .select && includeEmptyOptions) {
            result.append(ItemGroup(value: nil, items: none))
        }
        return result
    }

    /// `dayNames` keeps each date's written-out day, since many notes share one.
    private static func groupValues(of item: BaseItem, field: FieldDefinition, dayNames: inout [String: String]) -> [String] {
        if field.type == .checkbox {
            return [Self.value(of: item, field: field.id)?.boolValue == true ? "true" : "false"]
        }
        guard let current = Self.value(of: item, field: field.id) else { return [] }
        if case .list(let list) = current { return list }
        if field.type == .date, let text = current.textValue {
            if let name = dayNames[text] { return [name] }
            guard let date = DateParsing.parse(text) else { return [text] }
            let name = dayStyle.format(date)
            dayNames[text] = name
            return [name]
        }
        return current.textValue.map { [$0] } ?? []
    }

    // MARK: New items

    /// The properties a new item needs to show up in the view: the values
    /// its "is" filters ask for.
    public static func newItemProperties(for view: ViewConfig, config: BaseConfig?) -> [Property] {
        var properties: [Property] = []
        for rule in view.filter ?? [] where rule.op == .is {
            guard let target = rule.value?.trimmingCharacters(in: .whitespaces), !target.isEmpty,
                  !isBuiltIn(rule.field)
            else { continue }
            let definition = field(rule.field, in: config)
            let value = typedValue(target, for: definition)
            // Two "is" rules on a list, tags = a and tags = b, ask for both.
            if let index = properties.firstIndex(where: { $0.key == rule.field }),
               case .list(let had) = properties[index].value, case .list(let more) = value {
                properties[index] = Property(key: rule.field, value: .list(had + more.filter { !had.contains($0) }))
                continue
            }
            properties.append(Property(key: rule.field, value: value))
        }
        return properties
    }

    /// Text typed by the user, stored with the shape its field expects.
    public static func typedValue(_ text: String, for field: FieldDefinition) -> PropertyValue {
        switch field.type {
        case .number, .rating:
            if let n = Double(text.replacingOccurrences(of: ",", with: ".")), n.isFinite { return .number(n) }
        case .checkbox:
            return .bool(isYes(text))
        case .multiSelect:
            return .list(text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        default:
            break
        }
        return .text(text)
    }

    // MARK: Field ids

    /// A frontmatter key for a new field: the name in lower case without
    /// accents or spaces, made unique among `existing`.
    public static func makeFieldID(for name: String, existing: [String]) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        var id = String(folded.map { $0.isLetter || $0.isNumber ? $0 : "_" })
            .split(separator: "_").joined(separator: "_")
        if id.isEmpty { id = "field" }
        let reserved = Set(existing + builtInFields.map(\.id))
        var candidate = id
        var n = 2
        while reserved.contains(candidate) {
            candidate = "\(id)_\(n)"
            n += 1
        }
        return candidate
    }
}
