import Foundation

/// The kinds of field a base can define. Values live in each note's
/// frontmatter under the field's `id`.
public enum FieldType: String, Sendable, Hashable, Codable, CaseIterable {
    case text
    case number
    case rating
    case date
    case select
    case multiSelect
    case checkbox
    case url
    case image
    case link

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = FieldType(rawValue: raw) ?? .text
    }
}

public struct FieldDefinition: Sendable, Hashable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var type: FieldType
    public var options: [String]?
    public var max: Int?
    /// Whether the field shows in its notes' properties; nil for always.
    public var visibility: FieldVisibility?

    public init(
        id: String, name: String, type: FieldType, options: [String]? = nil, max: Int? = nil,
        visibility: FieldVisibility? = nil
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.options = options
        self.max = max
        self.visibility = visibility
    }

    /// The stars a Rating field can have, `max`; 5 when not picked.
    public static let starCounts: ClosedRange<Int> = 1...10
    /// How many stars it shows, whatever `base.json` says.
    public var starCount: Int { Swift.min(Swift.max(max ?? 5, Self.starCounts.lowerBound), Self.starCounts.upperBound) }

    /// Hidden from its notes' properties, under the others.
    public var isHidden: Bool { visibility == .never }
}

/// Whether a field shows in its notes' properties. Those hidden are a
/// click away, under the others.
public enum FieldVisibility: String, Sendable, Hashable, Codable, CaseIterable {
    case always
    case never

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = FieldVisibility(rawValue: raw) ?? .always
    }
}

public enum ViewType: String, Sendable, Hashable, Codable, CaseIterable {
    case list
    case table
    case cards

    /// The layouts a view can be given: a board is Cards grouped by a
    /// Select field, a checklist a List with a checkbox.
    public static let layouts: [ViewType] = [.list, .cards, .table]

    /// Older settings' Kanban, now Cards grouped by a Select field.
    static let oldBoard = "kanban"
    /// Older settings' Checklist, now a List with a checkbox.
    static let oldChecklist = "checklist"

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case Self.oldBoard: self = .cards
        default: self = ViewType(rawValue: raw) ?? .list
        }
    }
}

/// How a view's notes show: its layout, a List with a checkbox as a
/// checklist, Cards grouped by a Select field as a board.
public enum ViewLayout: Sendable, Hashable {
    case list, checklist, table, cards, board
}

public struct SortRule: Sendable, Hashable, Codable {
    public enum Direction: String, Sendable, Hashable, Codable, CaseIterable { case asc, desc }
    /// A field id, or one of the built-in keys `title`, `created`, `modified`.
    public var field: String
    public var dir: Direction

    public init(field: String, dir: Direction) {
        self.field = field
        self.dir = dir
    }
}

public struct FilterRule: Sendable, Hashable, Codable {
    public enum Operator: String, Sendable, Hashable, Codable, CaseIterable {
        case `is`, isNot, contains, before, after, isEmpty, isNotEmpty
    }
    public var field: String
    public var op: Operator
    public var value: String?

    public init(field: String, op: Operator, value: String? = nil) {
        self.field = field
        self.op = op
        self.value = value
    }
}

/// How a view opens a note: in a panel beside the items, or over the
/// whole view.
public enum OpenMode: String, Sendable, Hashable, Codable, CaseIterable {
    case side
    case full

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = OpenMode(rawValue: raw) ?? .side
    }
}

public struct ViewConfig: Sendable, Hashable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var type: ViewType
    /// An emoji or one of Apple's symbols picked for the view, as a base's
    /// `icon`; nil shows its layout's symbol.
    public var icon: String?
    public var sort: [SortRule]?
    public var filter: [FilterRule]?
    /// Field ids shown in the view (columns, card lines…).
    public var show: [String]?
    public var groupBy: String?
    public var cover: String?
    public var checkbox: String?
    /// Checklist only: checked items are hidden instead of listed last.
    public var hideChecked: Bool?
    /// How a note opens from this view; `nil` means beside the items.
    public var open: OpenMode?
    /// Table only: column widths in points, by field id.
    public var widths: [String: Double]?
    /// Table only: a last row with the sum of number fields.
    public var showsTotals: Bool?
    /// Cards and Kanban: the height of covers, from earlier builds; read
    /// when `coverRatio` is not set.
    public var coverSize: CoverSize?
    /// Cards and Kanban: a cover's height for each point of a card's
    /// width, picked on a slider; `nil` keeps the default.
    public var coverRatio: Double?
    /// Cards and Kanban: the covers' shape; `nil` keeps `coverRatio`.
    public var coverFormat: CoverFormat?
    /// Kanban: how wide cards are, in points, picked on a slider; `nil`
    /// keeps the view's own width. Cards of earlier builds kept one too,
    /// read as a number of columns until one is picked (`columnCount`).
    public var cardWidth: Double?
    /// Cards only: how many columns of cards fill the view's width, picked
    /// on the Mac; `nil` keeps the earlier `cardWidth`, or the default.
    public var cardsPerRow: Int?
    /// List, Cards and Kanban: whether the start of a note's text shows
    /// under its title, the field the Fields page calls Content; `nil`
    /// keeps the layout's default.
    public var showsContent: Bool?
    /// List, Cards and Kanban: how a note's fields show on its card;
    /// `nil` keeps the layout's default (`defaultFieldStyle`).
    public var fieldStyle: FieldStyle?
    /// List only, on iPhone: how much room a note takes; `nil` is large.
    public var rowSize: RowSize?
    /// `false` once no cover is wanted; else a List and a Table show
    /// `cover`'s, or the first Image field's (`coverField`).
    public var showsImage: Bool?

    public init(
        id: String, name: String, type: ViewType,
        sort: [SortRule]? = nil, filter: [FilterRule]? = nil, show: [String]? = nil,
        groupBy: String? = nil, cover: String? = nil, checkbox: String? = nil,
        hideChecked: Bool? = nil, open: OpenMode? = nil,
        widths: [String: Double]? = nil, showsTotals: Bool? = nil, coverSize: CoverSize? = nil,
        coverRatio: Double? = nil, coverFormat: CoverFormat? = nil, cardWidth: Double? = nil,
        showsContent: Bool? = nil, icon: String? = nil, cardsPerRow: Int? = nil, fieldStyle: FieldStyle? = nil,
        rowSize: RowSize? = nil, showsImage: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.icon = icon
        self.sort = sort
        self.filter = filter
        self.show = show
        self.groupBy = groupBy
        self.cover = cover
        self.checkbox = checkbox
        self.hideChecked = hideChecked
        self.open = open
        self.widths = widths
        self.showsTotals = showsTotals
        self.coverSize = coverSize
        self.coverRatio = coverRatio
        self.coverFormat = coverFormat
        self.cardWidth = cardWidth
        self.cardsPerRow = cardsPerRow
        self.showsContent = showsContent
        self.fieldStyle = fieldStyle
        self.rowSize = rowSize
        self.showsImage = showsImage
    }

    /// The field whose picture shows with each note, on its card or beside
    /// its title; nil for none. The one picked, or in a List and a Table
    /// the base's first Image field, unless the Table has it as a column.
    public func coverField(in config: BaseConfig?) -> String? {
        if type == .cards { return cover }
        guard showsImage != false else { return nil }
        if let cover { return cover }
        guard let first = config?.firstImageField else { return nil }
        return type == .table && show?.contains(first) == true ? nil : first
    }

    /// Picks the cover's field, or none, which another layout keeps.
    public mutating func setCover(_ id: String?) {
        cover = id
        showsImage = id == nil ? false : nil
    }

    /// The fields' style when the view picks none: each name over its
    /// value, on cards and boards; lists show their fields in columns.
    public var defaultFieldStyle: FieldStyle {
        type == .list ? .compact : .detailed
    }

    /// How a note's fields show on its card: as picked, or the layout's
    /// default.
    public var shownFieldStyle: FieldStyle {
        fieldStyle ?? defaultFieldStyle
    }

    /// Whether the layout can show the start of a note's text: cards and
    /// boards can; lists, a line for each note, and tables cannot.
    public var canShowContent: Bool {
        type == .cards
    }

    /// Whether the notes show as a board: cards in columns, one for each
    /// option of the Select field they are grouped by.
    public var isBoard: Bool {
        type == .cards && groupBy != nil
    }

    /// The layout the notes show in: a board, for Cards in columns; a
    /// checklist, for a List with a checkbox.
    public var layout: ViewLayout {
        switch type {
        case .list: checkbox == nil ? .list : .checklist
        case .table: .table
        case .cards: groupBy == nil ? .cards : .board
        }
    }

    /// The checkbox field of a checklist: the view's, the base's first,
    /// or `done`.
    public func checkField(in config: BaseConfig?) -> String {
        checkbox ?? config?.fields.first { $0.type == .checkbox }?.id ?? "done"
    }

    /// Whether the start of a note's text shows under its title: as
    /// picked, or by default on cards. Boards of older builds
    /// keep it off, as they showed it (`BaseConfig.merged`). Cards never
    /// show it under a cover.
    public var isContentShown: Bool {
        guard canShowContent else { return false }
        return showsContent ?? true
    }

    /// The covers' heights a slider can pick, for each point of width.
    public static let coverRatios: ClosedRange<Double> = 0.3...1
    public static let defaultCoverRatio = 0.56
    /// The cards' widths a slider can pick, in points.
    public static let cardWidths: ClosedRange<Double> = 160...600
    /// The cards a row of Cards can hold, as picked.
    public static let cardsPerRowRange: ClosedRange<Int> = 1...10
    /// The columns the Mac's Cards slider offers, and the default.
    public static let columnCounts: ClosedRange<Int> = 1...10
    public static let defaultColumnCount = 4
    /// The width a card size of earlier builds is turned into columns
    /// in: about a window's content beside the sidebar.
    static let legacyRowWidth = 1100.0

    /// A cover's height for each point of a card's width: its format's,
    /// or the ratio picked, or the size an earlier build saved, or the
    /// default (about 16:9).
    public var coverAspect: Double {
        if let coverFormat { return coverFormat.ratio }
        if let coverRatio {
            return min(max(coverRatio, Self.coverRatios.lowerBound), Self.coverRatios.upperBound)
        }
        return switch coverSize {
        case .small: 0.4
        case .large: 0.75
        case .medium, nil: Self.defaultCoverRatio
        }
    }

    public static let defaultList = ViewConfig(
        id: "list", name: "List", type: .list,
        sort: [SortRule(field: "modified", dir: .desc)]
    )

    /// Cards: how many columns of cards fill the width, as picked; for a
    /// view that kept a card size, as many of that size as a usual window
    /// held; otherwise the default.
    public var columnCount: Int {
        if let cardsPerRow {
            return min(max(cardsPerRow, Self.cardsPerRowRange.lowerBound), Self.cardsPerRowRange.upperBound)
        }
        if cardWidth != nil {
            let width = cardWidth(default: 0), spacing = 16.0
            let fit = Int((Self.legacyRowWidth + spacing) / (width + spacing))
            return min(max(fit, Self.columnCounts.lowerBound), Self.columnCounts.upperBound)
        }
        return Self.defaultColumnCount
    }

    /// A card's width picked on a slider, kept within the slider's range.
    public func cardWidth(default width: Double) -> Double {
        guard let cardWidth else { return width }
        return min(max(cardWidth, Self.cardWidths.lowerBound), Self.cardWidths.upperBound)
    }
}

/// The shape of card covers: wide, square, tall, or each picture's own
/// (`original`), shown whole.
public enum CoverFormat: String, Sendable, Hashable, Codable, CaseIterable {
    case landscape, square, portrait, original

    /// A cover's height for each point of its width; for `original`, the
    /// one a picture takes until its own is known.
    public var ratio: Double {
        switch self {
        case .landscape, .original: ViewConfig.defaultCoverRatio
        case .square: 1
        case .portrait: 1.5
        }
    }

    /// The heights a picture shown whole can take, for each point of its
    /// width: a panorama or a long scan is cut to them.
    public static let originalRatios: ClosedRange<Double> = 0.3...1.8

    /// A picture's height for each point of its width, as an `original`
    /// cover shows it.
    public static func originalRatio(width: Double, height: Double) -> Double {
        guard width > 0, height > 0 else { return ViewConfig.defaultCoverRatio }
        return min(max(height / width, originalRatios.lowerBound), originalRatios.upperBound)
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = CoverFormat(rawValue: raw) ?? .landscape
    }
}

/// How a card shows a note's fields: each name over its value
/// (`detailed`), each value on its own line after its type's symbol
/// (`inline`), or the values one after another, wrapping (`compact`).
public enum FieldStyle: String, Sendable, Hashable, Codable, CaseIterable {
    case detailed, inline, compact

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = FieldStyle(rawValue: raw) ?? .detailed
    }
}

/// How a List shows a note on iPhone: its picture and its values over
/// several lines (`large`), or on one, that scrolls (`compact`).
public enum RowSize: String, Sendable, Hashable, Codable, CaseIterable {
    case large, compact

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RowSize(rawValue: raw) ?? .large
    }
}

/// How a base shows its views on iPhone: tabs with their icons and names;
/// the open one's name alone, as on the Mac; or a menu.
public enum ViewTabsStyle: String, Sendable, Hashable, Codable, CaseIterable {
    case names, icons, menu

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ViewTabsStyle(rawValue: raw) ?? .names
    }
}

/// How tall card covers were, before `ViewConfig.coverRatio`.
public enum CoverSize: String, Sendable, Hashable, Codable, CaseIterable {
    case small, medium, large
}

/// Metadata for a file that cannot carry its own frontmatter (PDF, image).
/// Its tags stay under `tags`, as older builds read them; its other values
/// go under `properties` as plain JSON values, by name.
public struct FileMeta: Sendable, Hashable, Codable {
    public var tags: [String]?
    /// The values other than tags, in key order.
    public var properties: Frontmatter

    public init(tags: [String]? = nil, properties: Frontmatter = Frontmatter()) {
        self.tags = tags
        self.properties = properties
    }

    /// The file's values as a note's frontmatter would hold them: tags
    /// first, then the rest.
    public var frontmatter: Frontmatter {
        var frontmatter = Frontmatter()
        frontmatter.tags = tags ?? []
        for property in properties.properties where property.key != "tags" {
            frontmatter[property.key] = property.value
        }
        return frontmatter
    }

    /// What `base.json` keeps for a file with these values; nil when it
    /// has none.
    public init?(_ frontmatter: Frontmatter) {
        var rest = Frontmatter()
        for property in frontmatter.properties where property.key != "tags" {
            rest[property.key] = property.value
        }
        let tags = frontmatter.tags
        guard !tags.isEmpty || !rest.isEmpty else { return nil }
        self.init(tags: tags.isEmpty ? nil : tags, properties: rest)
    }

    private enum CodingKeys: String, CodingKey { case tags, properties }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ string: String) { stringValue = string }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tags = try c.decodeIfPresent([String].self, forKey: .tags)
        properties = Frontmatter()
        guard c.contains(.properties) else { return }
        let values = try c.nestedContainer(keyedBy: Key.self, forKey: .properties)
        for key in values.allKeys.sorted(by: { $0.stringValue < $1.stringValue }) {
            properties[key.stringValue] = try Self.decodeValue(values, key)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(tags, forKey: .tags)
        guard !properties.isEmpty else { return }
        var values = c.nestedContainer(keyedBy: Key.self, forKey: .properties)
        for property in properties.properties {
            let key = Key(property.key)
            switch property.value {
            case .text(let s), .raw(let s): try values.encode(s, forKey: key)
            case .number(let n): try values.encode(n, forKey: key)
            case .bool(let b): try values.encode(b, forKey: key)
            case .list(let l): try values.encode(l, forKey: key)
            case .null: try values.encodeNil(forKey: key)
            }
        }
    }

    /// A JSON value as the frontmatter value YAML would give: a string, a
    /// number, a boolean, a list of strings or nothing.
    private static func decodeValue(_ c: KeyedDecodingContainer<Key>, _ key: Key) throws -> PropertyValue {
        if try c.decodeNil(forKey: key) { return .null }
        if let b = try? c.decode(Bool.self, forKey: key) { return .bool(b) }
        if let n = try? c.decode(Double.self, forKey: key) { return .number(n) }
        if let s = try? c.decode(String.self, forKey: key) { return .text(s) }
        if let l = try? c.decode([String].self, forKey: key) { return .list(l) }
        if let l = try? c.decode([Double].self, forKey: key) { return .list(l.map(PropertyValue.format)) }
        return .null
    }
}

/// One of a base's templates for new notes, with the name it is picked by.
public struct NamedTemplate: Sendable, Hashable, Codable, Identifiable {
    public var id: String
    public var name: String
    /// Note text: an optional frontmatter block, then the body.
    public var text: String
    /// What new notes are named, with `{{date}}` and `{{time}}`; nil
    /// names them "Untitled".
    public var title: String?

    public init(id: String = UUID().uuidString.lowercased(), name: String, text: String = "", title: String? = nil) {
        self.id = id
        self.name = name
        self.text = text
        self.title = title
    }

    /// The id and name of the template a base had before it could have more.
    public static let defaultID = "default"
    public static let defaultName = "Default"
}

/// The content of a base's `base.json`.
public struct BaseConfig: Sendable, Hashable, Codable {
    public var version: Int
    public var icon: String?
    public var fields: [FieldDefinition]
    /// What new notes can start from, the first one by default.
    public var templates: [NamedTemplate]
    public var views: [ViewConfig]
    public var files: [String: FileMeta]
    public var encrypted: Bool
    /// Whether its notes show when they were modified; nil for always.
    public var modifiedVisibility: FieldVisibility?
    /// Whether its notes show when they were made; nil for always.
    public var createdVisibility: FieldVisibility?
    /// The order a note shows its properties in, as last put: the base's
    /// fields and the note's dates. Nil for the dates first, then the
    /// fields; see `noteProperties`.
    public var propertyOrder: [String]?
    /// The Image field a note shows across its top, as a banner; nil for
    /// the first one, empty (`noBanner`) for none. See `bannerField`.
    public var banner: String?
    /// Whether every banner fills the width, a picture taller than wide
    /// zoomed to it, rather than shown whole.
    public var bannerFills = false
    /// The width of the note opened beside the base's views on the Mac,
    /// as last dragged; nil until it is.
    public var notePanelWidth: Double?
    /// How the iPhone shows the base's views; nil for tabs with names.
    public var viewTabs: ViewTabsStyle?
    /// What the file holds that this build doesn't know, kept to be written
    /// back (`UnknownKeys`).
    var unknownKeys = UnknownKeys()

    public init(
        version: Int = 1, icon: String? = nil,
        fields: [FieldDefinition] = [], template: String? = nil,
        views: [ViewConfig] = [.defaultList], files: [String: FileMeta] = [:],
        encrypted: Bool = false
    ) {
        self.version = version
        self.icon = icon
        self.fields = fields
        self.templates = []
        self.views = views
        self.files = files
        self.encrypted = encrypted
        self.template = template
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case version, icon, fields, template, templates, views, files, encrypted, modifiedVisibility
        case createdVisibility, propertyOrder, banner, bannerFills, notePanelWidth, viewTabs
    }

    static let knownKeys = Set(CodingKeys.allCases.map(\.stringValue))

    /// What earlier builds wrote for a base and its views, and this one no
    /// longer reads: icons have no color. A file keeps it, as any key the
    /// app doesn't know (`UnknownKeys`).
    static let retiredKeys: Set<String> = ["color"]

    /// The default template's text. Kept as `template` in `base.json` too,
    /// so a build that knows only one template still starts notes from it.
    public var template: String? {
        get { templates.first?.text }
        set {
            if let newValue {
                if templates.isEmpty {
                    templates = [NamedTemplate(id: NamedTemplate.defaultID, name: NamedTemplate.defaultName, text: newValue)]
                } else {
                    templates[0].text = newValue
                }
            } else if templates.count <= 1 {
                templates = []
            } else {
                templates[0].text = ""
            }
        }
    }

    /// Asks for a blank note, where nil is the default template.
    public static let blankTemplateID = ""

    /// The template of that id, or the default one.
    public func template(id: String?) -> NamedTemplate? {
        if id == Self.blankTemplateID { return nil }
        return templates.first { $0.id == id } ?? templates.first
    }

    /// The name of a new note made from a template: the template's title
    /// filled in, or "Untitled".
    public func newNoteTitle(templateID: String? = nil, now: Date = Date()) -> String {
        NoteTemplate.title(template(id: templateID)?.title, now: now) ?? L10n.untitled
    }

    /// Missing keys fall back to defaults, so a hand-written or older
    /// `base.json` still opens.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        fields = try c.decodeIfPresent([FieldDefinition].self, forKey: .fields) ?? []
        var unknown = UnknownKeys()
        unknown.top = try UnknownKeys.top(of: decoder, known: Self.knownKeys)
        let rawFields: [JSONValue] = (try? c.decodeIfPresent([JSONValue].self, forKey: .fields)) ?? []
        unknown.fields = UnknownKeys.byID(rawFields, known: FieldDefinition.knownKeys)
        let rawTemplates: [JSONValue] = (try? c.decodeIfPresent([JSONValue].self, forKey: .templates)) ?? []
        unknown.templates = UnknownKeys.byID(rawTemplates, known: NamedTemplate.knownKeys)
        if let named = try c.decodeIfPresent([NamedTemplate].self, forKey: .templates), !named.isEmpty {
            templates = named
        } else if let text = try c.decodeIfPresent(String.self, forKey: .template) {
            templates = [NamedTemplate(id: NamedTemplate.defaultID, name: NamedTemplate.defaultName, text: text)]
        } else {
            templates = []
        }
        // A view with a sort or filter rule of a kind this build doesn't
        // know shows without it, rather than the whole base being unreadable.
        // Views that are not a list still make the settings unreadable.
        let rawViews = try c.decodeIfPresent([JSONValue].self, forKey: .views) ?? []
        unknown.views = UnknownKeys.byID(rawViews, known: ViewConfig.knownKeys)
        let decodedViews: [ViewConfig]
        if let typed = try? c.decodeIfPresent([ViewConfig].self, forKey: .views) {
            decodedViews = typed
        } else {
            decodedViews = try rawViews.map { try unknown.readableView($0) }
        }
        let storedTypes = decodedViews.indices.map { index in
            index < rawViews.count ? rawViews[index].object?["type"]?.string : nil
        }
        var merged: [ViewConfig] = []
        for (index, view) in decodedViews.enumerated() {
            // Bases made by the first French builds named their list "Liste".
            var view = view
            if view.id == "list", view.name == "Liste" { view.name = "List" }
            let stored = index < storedTypes.count ? storedTypes[index] : nil
            let others = merged + decodedViews[(index + 1)...]
            merged.append(BaseConfig.merged(view, storedType: stored, fields: fields, others: others))
        }
        views = merged.isEmpty ? [.defaultList] : merged
        files = try c.decodeIfPresent([String: FileMeta].self, forKey: .files) ?? [:]
        encrypted = try c.decodeIfPresent(Bool.self, forKey: .encrypted) ?? false
        modifiedVisibility = try c.decodeIfPresent(FieldVisibility.self, forKey: .modifiedVisibility)
        createdVisibility = try c.decodeIfPresent(FieldVisibility.self, forKey: .createdVisibility)
        propertyOrder = try c.decodeIfPresent([String].self, forKey: .propertyOrder)
        banner = try c.decodeIfPresent(String.self, forKey: .banner)
        bannerFills = try c.decodeIfPresent(Bool.self, forKey: .bannerFills) ?? false
        notePanelWidth = try c.decodeIfPresent(Double.self, forKey: .notePanelWidth)
        viewTabs = try c.decodeIfPresent(ViewTabsStyle.self, forKey: .viewTabs)
        unknownKeys = unknown
    }

    /// One template under its old name writes only `template`, as before.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encodeIfPresent(icon, forKey: .icon)
        var fieldList = c.nestedUnkeyedContainer(forKey: .fields)
        for field in fields {
            if let extra = unknownKeys.fields[field.id] {
                try fieldList.encode(UnknownKeys.merged(field, adding: extra))
            } else {
                try fieldList.encode(field)
            }
        }
        try c.encodeIfPresent(template, forKey: .template)
        let isPlain = templates.count == 1 && templates[0].id == NamedTemplate.defaultID
            && templates[0].name == NamedTemplate.defaultName && templates[0].title == nil
        if !templates.isEmpty, !isPlain {
            var templateList = c.nestedUnkeyedContainer(forKey: .templates)
            for template in templates {
                if let extra = unknownKeys.templates[template.id] {
                    try templateList.encode(UnknownKeys.merged(template, adding: extra))
                } else {
                    try templateList.encode(template)
                }
            }
        }
        var viewList = c.nestedUnkeyedContainer(forKey: .views)
        for view in views {
            if let kept = try unknownKeys.encodable(view) {
                try viewList.encode(kept)
            } else {
                try viewList.encode(view)
            }
        }
        try c.encode(files, forKey: .files)
        try c.encode(encrypted, forKey: .encrypted)
        try c.encodeIfPresent(modifiedVisibility, forKey: .modifiedVisibility)
        try c.encodeIfPresent(createdVisibility, forKey: .createdVisibility)
        try c.encodeIfPresent(propertyOrder, forKey: .propertyOrder)
        try c.encodeIfPresent(banner, forKey: .banner)
        if bannerFills { try c.encode(true, forKey: .bannerFills) }
        try c.encodeIfPresent(notePanelWidth, forKey: .notePanelWidth)
        try c.encodeIfPresent(viewTabs, forKey: .viewTabs)
        try unknownKeys.encodeTop(to: encoder, known: Self.knownKeys)
    }

    public func field(_ id: String) -> FieldDefinition? {
        fields.first { $0.id == id }
    }

    // MARK: A note's properties

    /// When a note was modified and made: shown with the base's fields,
    /// never changed by hand.
    public static let noteDates = ["modified", "created"]

    /// The ids of a note's properties in the order it shows them: as last
    /// put, a date missing from it first and a field missing from it last.
    public var noteProperties: [String] {
        let all = Self.noteDates + fields.map(\.id)
        var kept: [String] = []
        for id in propertyOrder ?? [] where all.contains(id) && !kept.contains(id) {
            kept.append(id)
        }
        let missing = all.filter { !kept.contains($0) }
        return missing.filter(Self.noteDates.contains) + kept + missing.filter { !Self.noteDates.contains($0) }
    }

    /// Puts a note's property before or after another. The base's fields
    /// take the same order, as a table's columns follow it.
    public mutating func moveProperty(_ id: String, to target: String, after: Bool) {
        var order = noteProperties
        guard id != target, let from = order.firstIndex(of: id) else { return }
        order.remove(at: from)
        guard let to = order.firstIndex(of: target) else { return }
        order.insert(id, at: after ? to + 1 : to)
        setNoteProperties(order)
    }

    /// Keeps `order` as the order of a note's properties.
    public mutating func setNoteProperties(_ order: [String]) {
        propertyOrder = order
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        fields = fields.enumerated()
            .sorted { (rank[$0.element.id] ?? Int.max, $0.offset) < (rank[$1.element.id] ?? Int.max, $1.offset) }
            .map(\.element)
    }

    /// Whether a note hides a property under the others.
    public func isHidden(_ id: String) -> Bool {
        switch id {
        case "modified": modifiedVisibility == .never
        case "created": createdVisibility == .never
        default: field(id)?.isHidden ?? false
        }
    }

    /// Hides a note's property under the others, or shows it again.
    public mutating func setHidden(_ hidden: Bool, _ id: String) {
        let visibility: FieldVisibility? = hidden ? .never : nil
        switch id {
        case "modified": modifiedVisibility = visibility
        case "created": createdVisibility = visibility
        default:
            if let index = fields.firstIndex(where: { $0.id == id }) { fields[index].visibility = visibility }
        }
    }

    /// Asks for no banner, where nil is the first Image field.
    public static let noBanner = ""

    /// The Image field whose picture a note shows as its banner: the one
    /// picked, or the first; none when it is hidden or turned off.
    public var bannerField: String? {
        guard banner != Self.noBanner else { return nil }
        let pictures = pictureFields.filter { !$0.isHidden }
        return (pictures.first { $0.id == banner } ?? pictures.first)?.id
    }

    /// The fields that hold a picture: the Image ones, and a link or a text
    /// a view takes its covers from, as many vaults keep them. Those are
    /// Image fields too in a note.
    public var pictureFields: [FieldDefinition] {
        let covers = Set(views.compactMap(\.cover))
        return fields.filter { $0.type == .image || covers.contains($0.id) }.map { field in
            var field = field
            field.type = .image
            return field
        }
    }

    /// A property as the base's notes show it.
    public func noteField(_ id: String) -> FieldDefinition {
        pictureFields.first { $0.id == id } ?? ViewEngine.field(id, in: self)
    }

    /// Shows a picture across the top of the base's notes: hidden from them,
    /// it comes back.
    public mutating func showAsBanner(_ id: String) {
        banner = id
        setHidden(false, id)
    }

    /// The icon picked for the base, or the one it shows without it.
    public var iconChoice: IconChoice {
        IconChoice(icon) ?? .baseDefault
    }
}

/// What a base, a view or a vault is drawn with: an emoji, or one of Apple's
/// symbols by its name. Both are one text, as `base.json`'s `icon`: a
/// symbol's name is plain ASCII, as "book", where an emoji never is.
public enum IconChoice: Sendable, Hashable {
    case emoji(String)
    case symbol(String)

    /// What a base shows until another icon is picked: a database.
    public static let baseDefault = IconChoice.symbol("cylinder.split.1x2")
    /// What a vault shows until another icon is picked: a box.
    public static let vaultDefault = IconChoice.symbol("archivebox")

    /// Nil for no text, or an empty one.
    public init?(_ text: String?) {
        guard let text, !text.isEmpty else { return nil }
        self = text.allSatisfy(\.isASCII) ? .symbol(text) : .emoji(text)
    }

    public var isEmoji: Bool {
        if case .emoji = self { true } else { false }
    }

    /// The text kept for it.
    public var text: String {
        switch self {
        case .emoji(let emoji): emoji
        case .symbol(let name): name
        }
    }
}

/// The content of `.agate/vault.json`.
public struct VaultConfig: Sendable, Hashable, Codable {
    /// 2 since bases are all at the top of the vault, with categories
    /// kept here; 1 when group folders held them.
    public var version: Int
    /// The vault's icon, as a base's (`IconChoice`): nil shows a box.
    public var icon: String?
    /// Tag name → color name.
    public var tagColors: [String: String]
    /// Folder names of favorite bases.
    public var favorites: [String]
    /// A stable identifier, set when encryption is turned on, under which
    /// each device keeps the vault key in its keychain.
    public var id: String?
    /// A known text sealed with the vault key, to check a key or recovery
    /// key before using it. Nil until encryption is set up.
    public var keyCheck: String?
    /// The sidebar's categories, in order.
    public var categories: [VaultCategory]
    /// The order of the bases in no category, by folder name, set by
    /// dragging them. Bases it does not name follow, by name.
    public var baseOrder: [String]
    /// The sidebar's order when group folders held the bases: for each
    /// folder ("" for the top of the vault), its children's names. Read
    /// once to bring the bases to the top, never written again.
    public var folderOrder: [String: [String]]
    /// What the file holds that this build doesn't know, kept to be written
    /// back (`UnknownKeys`).
    var unknownKeys = UnknownKeys()

    public init(
        version: Int = 2, icon: String? = nil, tagColors: [String: String] = [:], favorites: [String] = [],
        id: String? = nil, keyCheck: String? = nil, categories: [VaultCategory] = [], baseOrder: [String] = [],
        folderOrder: [String: [String]] = [:]
    ) {
        self.version = version
        self.icon = icon
        self.tagColors = tagColors
        self.favorites = favorites
        self.id = id
        self.keyCheck = keyCheck
        self.categories = categories
        self.baseOrder = baseOrder
        self.folderOrder = folderOrder
    }

    public var isEncryptionSetUp: Bool { id != nil && keyCheck != nil }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case version, icon, tagColors, favorites, id, keyCheck, categories, baseOrder
        case folderOrder = "order"
    }

    static let knownKeys = Set(CodingKeys.allCases.map(\.stringValue))

    /// What earlier builds wrote for a base and its views, and this one no
    /// longer reads: icons have no color. A file keeps it, as any key the
    /// app doesn't know (`UnknownKeys`).
    static let retiredKeys: Set<String> = ["color"]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        tagColors = try c.decodeIfPresent([String: String].self, forKey: .tagColors) ?? [:]
        favorites = try c.decodeIfPresent([String].self, forKey: .favorites) ?? []
        id = try c.decodeIfPresent(String.self, forKey: .id)
        keyCheck = try c.decodeIfPresent(String.self, forKey: .keyCheck)
        categories = try c.decodeIfPresent([VaultCategory].self, forKey: .categories) ?? []
        baseOrder = try c.decodeIfPresent([String].self, forKey: .baseOrder) ?? []
        folderOrder = try c.decodeIfPresent([String: [String]].self, forKey: .folderOrder) ?? [:]
        unknownKeys.top = try UnknownKeys.top(of: decoder, known: Self.knownKeys)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encodeIfPresent(icon, forKey: .icon)
        try c.encode(tagColors, forKey: .tagColors)
        try c.encode(favorites, forKey: .favorites)
        try c.encodeIfPresent(id, forKey: .id)
        try c.encodeIfPresent(keyCheck, forKey: .keyCheck)
        try c.encode(categories, forKey: .categories)
        try c.encode(baseOrder, forKey: .baseOrder)
        if !folderOrder.isEmpty { try c.encode(folderOrder, forKey: .folderOrder) }
        try unknownKeys.encodeTop(to: encoder, known: Self.knownKeys)
    }
}

enum JSONCoding {
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(value)
        data.append(0x0A)
        return data
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}
