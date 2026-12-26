import Foundation
import Testing
@testable import VaultKit

@Suite struct ViewEngineTests {
    let config = BaseConfig(fields: [
        FieldDefinition(id: "status", name: "Statut", type: .select, options: ["À lire", "En cours", "Lu"]),
        FieldDefinition(id: "rating", name: "Note", type: .rating, max: 5),
        FieldDefinition(id: "author", name: "Auteur", type: .text),
        FieldDefinition(id: "done", name: "Fait", type: .checkbox),
        FieldDefinition(id: "due", name: "Échéance", type: .date),
        FieldDefinition(id: "tags", name: "Tags", type: .multiSelect),
    ])

    func item(_ title: String, modified: Double = 0, tags: [String] = [], _ properties: [String: PropertyValue] = [:]) -> BaseItem {
        var frontmatter = Frontmatter()
        for (key, value) in properties.sorted(by: { $0.key < $1.key }) {
            frontmatter[key] = value
        }
        return BaseItem(
            id: "Reads/\(title).md", url: URL(fileURLWithPath: "/v/Reads/\(title).md"), title: title, kind: .note,
            modified: Date(timeIntervalSinceReferenceDate: modified), created: Date(timeIntervalSinceReferenceDate: 0),
            tags: tags, excerpt: "", properties: frontmatter)
    }

    var books: [BaseItem] {
        [
            item("Dune", modified: 3, tags: ["SF"], ["status": .text("Lu"), "rating": .number(5), "author": .text("Frank Herbert")]),
            item("Fondation", modified: 2, tags: ["SF", "Classique"], ["status": .text("En cours"), "rating": .number(4)]),
            item("Les Misérables", modified: 1, tags: ["Classique"], ["status": .text("à lire"), "author": .text("Victor Hugo")]),
            item("Sans statut", modified: 4),
        ]
    }

    @Test func defaultSortIsNewestFirst() {
        let view = ViewConfig(id: "v", name: "V", type: .table)
        #expect(ViewEngine.apply(view, to: books, config: config).map(\.title) == ["Sans statut", "Dune", "Fondation", "Les Misérables"])
    }

    @Test func sortsNumbersAndPutsEmptyValuesLast() {
        let desc = ViewConfig(id: "v", name: "V", type: .table, sort: [SortRule(field: "rating", dir: .desc)])
        #expect(ViewEngine.apply(desc, to: books, config: config).map(\.title) == ["Dune", "Fondation", "Sans statut", "Les Misérables"])
        let asc = ViewConfig(id: "v", name: "V", type: .table, sort: [SortRule(field: "rating", dir: .asc)])
        #expect(ViewEngine.apply(asc, to: books, config: config).map(\.title).prefix(2) == ["Fondation", "Dune"])
    }

    @Test func sortsTitlesNaturally() {
        let items = [item("Note 10"), item("note 2"), item("Note 1")]
        let view = ViewConfig(id: "v", name: "V", type: .list, sort: [SortRule(field: "title", dir: .asc)])
        #expect(ViewEngine.apply(view, to: items, config: nil).map(\.title) == ["Note 1", "note 2", "Note 10"])
    }

    @Test func filtersCombineWithAnd() {
        let view = ViewConfig(id: "v", name: "V", type: .table, filter: [
            FilterRule(field: "tags", op: .is, value: "classique"),
            FilterRule(field: "status", op: .isNot, value: "A lire"),
        ])
        #expect(ViewEngine.apply(view, to: books, config: config).map(\.title) == ["Fondation"])
    }

    @Test func filterOperators() {
        func titles(_ rule: FilterRule) -> Set<String> {
            Set(ViewEngine.apply(ViewConfig(id: "v", name: "V", type: .table, filter: [rule]), to: books, config: config).map(\.title))
        }
        #expect(titles(FilterRule(field: "author", op: .contains, value: "hugo")) == ["Les Misérables"])
        #expect(titles(FilterRule(field: "author", op: .isEmpty)) == ["Fondation", "Sans statut"])
        #expect(titles(FilterRule(field: "status", op: .isNotEmpty)) == ["Dune", "Fondation", "Les Misérables"])
        #expect(titles(FilterRule(field: "rating", op: .after, value: "4")) == ["Dune"])
        #expect(titles(FilterRule(field: "rating", op: .is, value: "4")) == ["Fondation"])
        #expect(titles(FilterRule(field: "title", op: .contains, value: "miserables")) == ["Les Misérables"])
    }

    @Test func checkboxAndDateFilters() {
        let items = [
            item("A", ["done": .bool(true), "due": .text("2026-10-01")]),
            item("B", ["done": .bool(false), "due": .text("2026-10-10")]),
            item("C"),
        ]
        func titles(_ rule: FilterRule) -> Set<String> {
            Set(ViewEngine.apply(ViewConfig(id: "v", name: "V", type: .table, filter: [rule]), to: items, config: config).map(\.title))
        }
        #expect(titles(FilterRule(field: "done", op: .isEmpty)) == ["B", "C"])
        #expect(titles(FilterRule(field: "done", op: .is, value: "true")) == ["A"])
        #expect(titles(FilterRule(field: "due", op: .before, value: "2026-10-05")) == ["A"])
        #expect(titles(FilterRule(field: "due", op: .is, value: "2026-10-10")) == ["B"])
    }

    @Test func groupsFollowOptionsAndKeepEmptyColumns() {
        let groups = ViewEngine.groups(books, by: "status", config: config)
        #expect(groups.map(\.value) == ["À lire", "En cours", "Lu", nil])
        #expect(groups.map { $0.items.map(\.title) } == [["Les Misérables"], ["Fondation"], ["Dune"], ["Sans statut"]])

        let compact = ViewEngine.groups(books, by: "status", config: config, includeEmptyOptions: false)
        #expect(compact.map(\.value) == ["À lire", "En cours", "Lu", nil])
    }

    @Test func multiValueItemsAppearInEachGroup() {
        let groups = ViewEngine.groups(books, by: "tags", config: config)
        #expect(groups.map(\.value) == ["SF", "Classique", nil])
        #expect(groups[1].items.map(\.title) == ["Fondation", "Les Misérables"])
    }

    @Test func newItemsGetTheValuesTheirFiltersAskFor() {
        let view = ViewConfig(id: "v", name: "V", type: .table, filter: [
            FilterRule(field: "status", op: .is, value: "En cours"),
            FilterRule(field: "rating", op: .is, value: "3"),
            FilterRule(field: "author", op: .contains, value: "x"),
            FilterRule(field: "title", op: .is, value: "ignored"),
        ])
        let properties = ViewEngine.newItemProperties(for: view, config: config)
        #expect(properties == [
            Property(key: "status", value: .text("En cours")),
            Property(key: "rating", value: .number(3)),
        ])
    }

    @Test func fieldIDsAreSlugsAndUnique() {
        #expect(ViewEngine.makeFieldID(for: "Date de sortie", existing: []) == "date_de_sortie")
        #expect(ViewEngine.makeFieldID(for: "Statut", existing: ["statut"]) == "statut_2")
        #expect(ViewEngine.makeFieldID(for: "Tags", existing: []) == "tags")
        #expect(ViewEngine.makeFieldID(for: "Created", existing: []) == "created_2")
        #expect(!ViewEngine.allFields(nil).contains { $0.id == "tags" })
        #expect(ViewEngine.makeFieldID(for: "???", existing: []) == "field")
    }

    @Test func createNoteWithPropertiesAndUpdateThem() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune", properties: [Property(key: "status", value: .text("Lu"))])
        #expect(try store.readNote(at: url).frontmatter.keys == ["created", "status"])

        try store.updateProperties(at: url) { $0["status"] = .text("En cours") }
        #expect(try store.readNote(at: url).frontmatter["status"] == .text("En cours"))
    }

    @Test func pdfTagsLiveInBaseConfig() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let pdf = store.inboxURL.appendingPathComponent("Paper.pdf")
        try Data("%PDF-1.4".utf8).write(to: pdf)
        let index = try SearchIndex(url: nil)
        #expect(try index.refresh(base: store.inboxURL, in: store).first?.tags == [])

        try store.updateProperties(at: pdf) { $0.tags = ["Bitcoin"] }
        #expect(try store.baseConfig(at: store.inboxURL).files["Paper.pdf"]?.tags == ["Bitcoin"])
        try index.invalidate(file: pdf, in: store)
        #expect(try index.refresh(base: store.inboxURL, in: store).first?.tags == ["Bitcoin"])
    }

    @Test func pdfsHoldAnyValueInBaseConfig() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let pdf = store.inboxURL.appendingPathComponent("Invoice.pdf")
        try Data("%PDF-1.4".utf8).write(to: pdf)
        let index = try SearchIndex(url: nil)
        _ = try index.refresh(base: store.inboxURL, in: store)

        try store.updateProperties(at: pdf) { frontmatter in
            frontmatter.tags = ["bills"]
            frontmatter["status"] = .text("Paid")
            frontmatter["amount"] = .number(42.5)
            frontmatter["checked"] = .bool(true)
        }
        let meta = try #require(try store.baseConfig(at: store.inboxURL).files["Invoice.pdf"])
        #expect(meta.tags == ["bills"])
        #expect(meta.properties.keys == ["amount", "checked", "status"])

        // Another device changing `base.json` leaves the PDF's date alone.
        var config = try store.baseConfig(at: store.inboxURL)
        config.files["Invoice.pdf"]?.properties["status"] = .text("Late")
        try store.saveBaseConfig(config, at: store.inboxURL)
        let item = try #require(try index.refresh(base: store.inboxURL, in: store).first)
        #expect(item.tags == ["bills"])
        #expect(ViewEngine.value(of: item, field: "status") == .text("Late"))
        #expect(ViewEngine.value(of: item, field: "amount") == .number(42.5))
        #expect(ViewEngine.value(of: item, field: "checked") == .bool(true))

        try store.updateProperties(at: pdf) { frontmatter in
            frontmatter.tags = []
            frontmatter["status"] = nil
            frontmatter["amount"] = nil
            frontmatter["checked"] = nil
        }
        #expect(try store.baseConfig(at: store.inboxURL).files["Invoice.pdf"] == nil)
    }

    @Test func pdfValuesFollowARenameOrAMove() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let other = try store.createBase(named: "Archive")
        let pdf = store.inboxURL.appendingPathComponent("Invoice.pdf")
        try Data("%PDF-1.4".utf8).write(to: pdf)
        try store.updateProperties(at: pdf) { $0.tags = ["bills"]; $0["status"] = .text("Paid") }

        let renamed = try store.renameNote(at: pdf, to: "Invoice March")
        var config = try store.baseConfig(at: store.inboxURL)
        #expect(config.files["Invoice.pdf"] == nil)
        #expect(config.files["Invoice March.pdf"]?.properties["status"] == .text("Paid"))

        let moved = try store.move(renamed, toBase: other)
        config = try store.baseConfig(at: store.inboxURL)
        #expect(config.files.isEmpty)
        let meta = try store.baseConfig(at: other).files[moved.lastPathComponent]
        #expect(meta?.tags == ["bills"])
        #expect(meta?.properties["status"] == .text("Paid"))
    }

    @Test func fileValuesReadAsPlainJSON() throws {
        let json = #"{"files": {"A.pdf": {"tags": ["x"], "properties": {"status": "Done", "rating": 4, "read": false, "authors": ["Ann", "Bob"], "due": null}}}}"#
        let config = try JSONDecoder().decode(BaseConfig.self, from: Data(json.utf8))
        let meta = try #require(config.files["A.pdf"])
        #expect(meta.properties.keys == ["authors", "due", "rating", "read", "status"])
        #expect(meta.properties["rating"] == .number(4))
        #expect(meta.properties["read"] == .bool(false))
        #expect(meta.properties["authors"] == .list(["Ann", "Bob"]))
        #expect(meta.properties["due"] == .null)
        #expect(meta.frontmatter.keys.first == "tags")
        let again = try JSONCoding.decode(BaseConfig.self, from: JSONCoding.encode(config))
        #expect(again == config)
        let text = String(decoding: try JSONCoding.encode(config), as: UTF8.self)
        #expect(text.contains(#""status" : "Done""#))
    }

    @Test func viewsRememberHowNotesOpen() throws {
        let json = #"{"views": [{"id": "t", "name": "Table", "type": "table", "open": "full"}, {"id": "c", "name": "Cards", "type": "cards", "open": "popup"}]}"#
        let config = try JSONDecoder().decode(BaseConfig.self, from: Data(json.utf8))
        #expect(config.views.map(\.open) == [.full, .side])
        let encoded = try JSONEncoder().encode(ViewConfig(id: "l", name: "List", type: .list))
        #expect(!String(decoding: encoded, as: UTF8.self).contains("open"))
    }

    @Test func coversKeepTheirOldSizeUntilASliderPicksOne() throws {
        let json = #"{"views": [{"id": "c", "name": "Cards", "type": "cards", "coverSize": "large"}, {"id": "k", "name": "Kanban", "type": "kanban", "coverRatio": 2}]}"#
        let config = try JSONDecoder().decode(BaseConfig.self, from: Data(json.utf8))
        #expect(config.views.map(\.coverAspect) == [0.75, 1])
        #expect(ViewConfig(id: "l", name: "List", type: .list).coverAspect == ViewConfig.defaultCoverRatio)
    }

    @Test func contentShowsOnCardsUntilHidden() throws {
        let json = #"{"views": [{"id": "l", "name": "List", "type": "list"}, {"id": "c", "name": "Cards", "type": "cards", "showsContent": false}, {"id": "k", "name": "Kanban", "type": "kanban"}, {"id": "t", "name": "Table", "type": "table", "showsContent": true}]}"#
        let config = try JSONDecoder().decode(BaseConfig.self, from: Data(json.utf8))
        #expect(config.views.map(\.isContentShown) == [false, false, false, false])
        #expect(config.views.map(\.canShowContent) == [false, true, true, false])
        let encoded = try JSONEncoder().encode(ViewConfig(id: "l", name: "List", type: .list))
        #expect(!String(decoding: encoded, as: UTF8.self).contains("showsContent"))
    }

    @Test func viewsKeepTheIconPickedForThem() throws {
        let json = #"{"views": [{"id": "l", "name": "Reading", "type": "list", "icon": "📚"}, {"id": "t", "name": "Table", "type": "table"}]}"#
        let config = try JSONDecoder().decode(BaseConfig.self, from: Data(json.utf8))
        #expect(config.views.map(\.icon) == ["📚", nil])
        let again = try JSONDecoder().decode(BaseConfig.self, from: JSONEncoder().encode(config))
        #expect(again.views.map(\.icon) == ["📚", nil])
    }

    @Test func cardsPerRowIsKeptAndOptional() throws {
        let old = try JSONDecoder().decode(ViewConfig.self, from: Data(#"{"id":"v","name":"Cards","type":"cards","cardWidth":240}"#.utf8))
        #expect(old.cardsPerRow == nil)
        #expect(old.cardWidth == 240)
        var view = old
        view.cardsPerRow = 3
        let again = try JSONDecoder().decode(ViewConfig.self, from: JSONEncoder().encode(view))
        #expect(again.cardsPerRow == 3)
    }

    @Test func columnCountComesFromThePickOrAnEarlierCardSize() throws {
        #expect(ViewConfig(id: "c", name: "Cards", type: .cards).columnCount == ViewConfig.defaultColumnCount)
        var view = ViewConfig(id: "c", name: "Cards", type: .cards)
        // A card size of earlier builds, as many as a usual window held.
        for (width, count) in [(160.0, 6), (216, 4), (260, 4), (320, 3), (400, 2), (500, 2), (600, 1)] {
            view.cardWidth = width
            #expect(view.columnCount == count)
        }
        // A pick wins over the size, kept within range.
        view.cardsPerRow = 2
        #expect(view.columnCount == 2)
        view.cardsPerRow = 40
        #expect(view.columnCount == ViewConfig.cardsPerRowRange.upperBound)
        view.cardsPerRow = 0
        #expect(view.columnCount == 1)
    }

    @Test func fieldStyleDefaultsToEachLayoutsAndRoundTrips() throws {
        #expect(ViewConfig(id: "l", name: "List", type: .list).shownFieldStyle == .compact)
        #expect(ViewConfig(id: "c", name: "Cards", type: .cards).shownFieldStyle == .detailed)
        #expect(ViewConfig(id: "k", name: "Board", type: .cards, groupBy: "status").shownFieldStyle == .detailed)
        var view = ViewConfig(id: "c", name: "Cards", type: .cards)
        view.fieldStyle = .inline
        let again = try JSONDecoder().decode(ViewConfig.self, from: JSONEncoder().encode(view))
        #expect(again.shownFieldStyle == .inline)
        // A style a later build adds reads as the default one.
        let later = try JSONDecoder().decode(
            ViewConfig.self, from: Data(#"{"id":"v","name":"Cards","type":"cards","fieldStyle":"grid"}"#.utf8))
        #expect(later.fieldStyle == .detailed)
    }

    @Test func aViewTakesItsCoverFromTheFirstImageField() throws {
        let config = BaseConfig(fields: [
            FieldDefinition(id: "poster", name: "Poster", type: .url),
            FieldDefinition(id: "photo", name: "Photo", type: .image),
        ])
        var view = ViewConfig(id: "l", name: "List", type: .list)
        #expect(view.coverField(in: config) == "photo")
        view.cover = "poster"
        #expect(view.coverField(in: config) == "poster")
        view.showsImage = false
        #expect(view.coverField(in: config) == nil)
        #expect(ViewConfig(id: "l", name: "List", type: .list).coverField(in: BaseConfig()) == nil)
        // A Table as a List, unless the field is one of its columns.
        var table = ViewConfig(id: "t", name: "Table", type: .table)
        #expect(table.coverField(in: config) == "photo")
        table.show = ["photo"]
        #expect(table.coverField(in: config) == nil)
        table.setCover("photo")
        #expect(table.coverField(in: config) == "photo")
        // None stays none in another layout.
        table.setCover(nil)
        #expect(table.coverField(in: config) == nil)
        table.type = .cards
        #expect(config.withLayoutDefaults(table).coverField(in: config) == nil)
        #expect(config.withLayoutDefaults(ViewConfig(id: "c", name: "Cards", type: .cards)).coverField(in: config) == "photo")
        // A size a later build adds reads as the default one.
        let later = try JSONDecoder().decode(
            ViewConfig.self, from: Data(#"{"id":"v","name":"List","type":"list","rowSize":"huge"}"#.utf8))
        #expect(later.rowSize == .large)
    }
}
