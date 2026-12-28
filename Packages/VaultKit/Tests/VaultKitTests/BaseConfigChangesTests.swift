import Foundation
import Testing
@testable import VaultKit

@Suite struct BaseConfigChangesTests {
    @Test func theNotePanelWidthIsKeptPerBase() throws {
        // An older base.json has none.
        let older = try JSONDecoder().decode(BaseConfig.self, from: Data("{}".utf8))
        #expect(older.notePanelWidth == nil)
        var config = BaseConfig()
        config.notePanelWidth = 560
        let again = try JSONDecoder().decode(BaseConfig.self, from: JSONEncoder().encode(config))
        #expect(again.notePanelWidth == 560)
        // A conflict keeps this device's width, or the other's if this one has none.
        #expect(SettingsMerge.merge(again, with: older).notePanelWidth == 560)
        #expect(SettingsMerge.merge(older, with: again).notePanelWidth == 560)
    }

    @Test func eachBaseShowsItsViewsItsOwnWay() throws {
        let older = try JSONDecoder().decode(BaseConfig.self, from: Data("{}".utf8))
        #expect(older.viewTabs == nil)
        var config = BaseConfig()
        config.viewTabs = .icons
        let again = try JSONDecoder().decode(BaseConfig.self, from: JSONEncoder().encode(config))
        #expect(again.viewTabs == .icons)
        #expect(SettingsMerge.merge(older, with: again).viewTabs == .icons)
        config.color = "blue"
        #expect(SettingsMerge.merge(older, with: config).color == "blue")
        // One a later build wrote shows as auto, the base still readable.
        #expect(try JSONDecoder().decode(BaseConfig.self, from: Data(#"{"viewTabs": "dots"}"#.utf8)).viewTabs == .auto)
        // Older bases wrote "names", which stays auto's raw value; "scroll" round-trips.
        #expect(try JSONDecoder().decode(BaseConfig.self, from: Data(#"{"viewTabs": "names"}"#.utf8)).viewTabs == .auto)
        let scroll = try JSONDecoder().decode(BaseConfig.self, from: Data(#"{"viewTabs": "scroll"}"#.utf8))
        #expect(scroll.viewTabs == .scroll)
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(scroll)) as? [String: Any]
        #expect(written?["viewTabs"] as? String == "scroll")
        #expect(try JSONDecoder().decode(BaseConfig.self, from: JSONEncoder().encode(scroll)).viewTabs == .scroll)
    }

    @Test func aBannerIsWholeUnlessItFillsTheWidth() throws {
        let older = try JSONDecoder().decode(BaseConfig.self, from: Data(#"{"version": 1}"#.utf8))
        #expect(!older.bannerFills)
        #expect(try !String(decoding: JSONEncoder().encode(older), as: UTF8.self).contains("bannerFills"))
        var config = older
        config.bannerFills = true
        let again = try JSONDecoder().decode(BaseConfig.self, from: JSONEncoder().encode(config))
        #expect(again.bannerFills)
        #expect(SettingsMerge.merge(older, with: again).bannerFills)
    }

    @Test func aNoteKeepsThePartOfItsBannerItShows() {
        #expect(NoteCodec.decode("---\nbannerPosition: bottom\n---\nText").frontmatter.bannerPosition == .bottom)
        #expect(NoteCodec.decode("---\nbannerPosition: 12\n---\nText").frontmatter.bannerPosition == nil)
        let note = NoteCodec.decode("---\nbannerPosition: top\nauthor: Frank\n---\nText")
        #expect(VaultImporter.inferFields(from: [note]).map(\.id) == ["author"])
    }

    @Test func theBannerIsTheFirstImageFieldUnlessPicked() throws {
        var config = BaseConfig(fields: [
            FieldDefinition(id: "status", name: "Status", type: .select),
            FieldDefinition(id: "cover", name: "Cover", type: .image),
            FieldDefinition(id: "logo", name: "Logo", type: .image),
        ])
        #expect(config.bannerField == "cover")
        config.banner = "logo"
        #expect(config.bannerField == "logo")
        let again = try JSONDecoder().decode(BaseConfig.self, from: JSONEncoder().encode(config))
        #expect(again.banner == "logo")
        #expect(SettingsMerge.merge(BaseConfig(), with: again).banner == "logo")
        // Hidden from the notes, or gone: the next one.
        config.setHidden(true, "logo")
        #expect(config.bannerField == "cover")
        config.removeField("cover")
        #expect(config.bannerField == nil)
        config.setHidden(false, "logo")
        config.banner = BaseConfig.noBanner
        #expect(config.bannerField == nil)
        #expect(BaseConfig().bannerField == nil)
    }

    @Test func aLinkAViewTakesItsCoversFromIsAPicture() {
        var config = BaseConfig(fields: [
            FieldDefinition(id: "source", name: "Source", type: .url),
            FieldDefinition(id: "cover", name: "Cover", type: .url),
        ])
        #expect(config.bannerField == nil)
        #expect(config.noteField("cover").type == .url)
        config.views.append(ViewConfig(id: "cards", name: "Cards", type: .cards, cover: "cover"))
        #expect(config.bannerField == "cover")
        #expect(config.noteField("cover").type == .image)
        #expect(config.noteField("source").type == .url)
        // Asked for, it shows even if the notes hid it.
        config.banner = BaseConfig.noBanner
        config.setHidden(true, "cover")
        config.showAsBanner("cover")
        #expect(config.bannerField == "cover")
    }

    @Test func picturesAreImportedAsImages() {
        func type(_ key: String, _ value: String) -> FieldType? {
            VaultImporter.inferFields(from: [NoteCodec.decode("---\n\(key): \"\(value)\"\n---\nText")]).first?.type
        }
        #expect(type("photo", "[[dune.jpg]]") == .image)
        #expect(type("photo", "https://example.com/dune.png?size=2") == .image)
        #expect(type("cover", "https://example.com/dune") == .image)
        #expect(type("source", "https://example.com/dune") == .url)
        #expect(type("author", "[[Frank Herbert]]") == .link)
    }

    @Test func aNewFieldGetsAFreeIdAndOnlyWhatItsTypeUses() throws {
        let config = BaseConfig(fields: [FieldDefinition(id: "status", name: "Status", type: .text)])
        let field = try #require(config.newField(named: "  Status ", type: .rating, options: ["a"]))
        #expect(field.id == "status_2")
        #expect(field.name == "Status")
        #expect(field.options == nil)
        #expect(field.max == 5)
        #expect(config.newField(named: "   ", type: .text) == nil)
        #expect(BaseConfig().newField(named: "Tags", type: .multiSelect)?.options == [])
    }

    @Test func removingAFieldTakesItOutOfEveryView() {
        var view = ViewConfig(id: "board", name: "Board", type: .cards)
        view.show = ["status", "due"]
        view.sort = [SortRule(field: "status", dir: .asc)]
        view.filter = [FilterRule(field: "status", op: .isNotEmpty)]
        view.groupBy = "status"
        view.cover = "status"
        view.checkbox = "status"
        var config = BaseConfig(
            fields: [FieldDefinition(id: "status", name: "Status", type: .select), FieldDefinition(id: "due", name: "Due", type: .date)],
            views: [view]
        )
        config.removeField("status")
        #expect(config.fields.map(\.id) == ["due"])
        let after = config.views[0]
        #expect(after.show == ["due"])
        #expect(after.sort == [])
        #expect(after.filter == [])
        #expect(after.groupBy == nil && after.cover == nil && after.checkbox == nil)
    }

    @Test func aNewViewTakesAFreeIdAndWhatItsLayoutNeeds() {
        let config = BaseConfig(
            fields: [
                FieldDefinition(id: "done", name: "Done", type: .checkbox),
                FieldDefinition(id: "status", name: "Status", type: .select),
                FieldDefinition(id: "photo", name: "Photo", type: .image),
            ],
            views: [ViewConfig(id: "cards", name: "Cards", type: .cards), ViewConfig(id: "cards2", name: "Cards", type: .cards)]
        )
        #expect(config.freeViewID(for: .cards) == "cards3")
        #expect(config.freeViewID(for: .table) == "table")
        #expect(config.withLayoutDefaults(ViewConfig(id: "d", name: "D", type: .cards)).cover == "photo")
    }

    @Test func aCopyOfAViewGoesRightAfterIt() {
        var config = BaseConfig(views: [
            ViewConfig(id: "list", name: "List", type: .list),
            ViewConfig(id: "list-2", name: "Other", type: .list),
            ViewConfig(id: "table", name: "Table", type: .table),
        ])
        let copy = config.insertCopy(of: config.views[0])
        #expect(copy.id == "list-3")
        #expect(copy.name == "List Copy")
        #expect(config.views.map(\.id) == ["list", "list-3", "list-2", "table"])
    }

    @Test func templatesAreNamedOrderedAndGiveTheirValuesFields() {
        var config = BaseConfig()
        #expect(config.freeTemplateName == "Template")
        config.setTemplateText("")
        #expect(config.templates.isEmpty)
        config.setTemplateText("---\ndue_date: 2026-10-24\npriority: 3\n---\nBody")
        #expect(config.templates.count == 1)
        #expect(config.field("due_date")?.type == .date)
        #expect(config.field("due_date")?.name == "Due date")
        #expect(config.field("priority")?.type == .number)

        let second = NamedTemplate(name: config.freeTemplateName)
        config.appendTemplate(second)
        config.appendTemplate(NamedTemplate(name: config.freeTemplateName))
        #expect(config.templates.map(\.name) == [NamedTemplate.defaultName, "Template", "Template 2"])

        config.renameTemplate(second.id, to: "  ")
        config.renameTemplate(second.id, to: " Meeting ")
        config.setTemplateTitle(second.id, to: "{{date}} meeting")
        config.makeDefaultTemplate(second.id)
        #expect(config.templates[0].name == "Meeting")
        #expect(config.templates[0].title == "{{date}} meeting")
        config.setTemplateTitle(second.id, to: " ")
        #expect(config.templates[0].title == nil)
    }

    @Test func anEmptyDefaultTemplateGivesWayToANewOne() {
        var config = BaseConfig()
        config.templates = [NamedTemplate(id: NamedTemplate.defaultID, name: NamedTemplate.defaultName, text: " \n")]
        config.appendTemplate(NamedTemplate(name: "Template"))
        #expect(config.templates.map(\.name) == ["Template"])
    }

    @Test func aNewLayoutStartsFromItsOwnDefaults() {
        var config = BaseConfig(
            fields: [FieldDefinition(id: "status", name: "Status", type: .select, options: ["Doing", "Done"])],
            views: [ViewConfig(
                id: "t", name: "T", type: .table, sort: [SortRule(field: "status", dir: .asc)], show: ["status"], groupBy: "status")])
        config.setLayout(.cards, ofView: "t")
        #expect(config.views[0].type == .cards)
        #expect(config.views[0].isBoard)
        #expect(config.views[0].show == nil)
        #expect(config.views[0].groupBy == "status")
        #expect(config.views[0].sort == [SortRule(field: "status", dir: .asc)])
    }

    @Test func boardsBecomeCardsInColumnsAndSectionsGo() throws {
        let json = #"""
            {"fields": [{"id": "author", "name": "Author", "type": "text"}, {"id": "status", "name": "Status", "type": "select"}],
             "views": [{"id": "k", "name": "Board", "type": "kanban"},
                       {"id": "k2", "name": "Board", "type": "kanban", "showsContent": true, "groupBy": "author"},
                       {"id": "c", "name": "Cards", "type": "cards", "groupBy": "author"},
                       {"id": "c2", "name": "Cards", "type": "cards", "groupBy": "status"}]}
            """#
        let config = try JSONDecoder().decode(BaseConfig.self, from: Data(json.utf8))
        #expect(config.views.map(\.type) == [.cards, .cards, .cards, .cards])
        #expect(config.views.map(\.groupBy) == ["status", "status", nil, "status"])
        #expect(config.views.map(\.isBoard) == [true, true, false, true])
        #expect(config.views.map { ShownFields.ids(for: $0, config: config).contains(ShownFields.content.id) } == [false, true, true, true])
        let none = try JSONDecoder().decode(
            BaseConfig.self, from: Data(#"{"views": [{"id": "k", "name": "Board", "type": "kanban"}]}"#.utf8))
        #expect(none.views[0].type == .cards && !none.views[0].isBoard)
    }

    @Test func viewsNamedAfterAnOldLayoutTakeTheNewOnesName() throws {
        let json = #"""
            {"fields": [{"id": "status", "name": "Status", "type": "select"}],
             "views": [{"id": "kanban", "name": "Kanban", "type": "kanban"},
                       {"id": "checklist", "name": "Checklist", "type": "checklist"},
                       {"id": "board", "name": "Reads", "type": "kanban"},
                       {"id": "list", "name": "List", "type": "list"},
                       {"id": "todo", "name": "checklist", "type": "checklist"}]}
            """#
        let config = try JSONDecoder().decode(BaseConfig.self, from: Data(json.utf8))
        // A view is named List already: the checklists are numbered.
        #expect(config.views.map(\.name) == ["Cards", "List 2", "Reads", "List", "List 3"])
        let alone = try JSONDecoder().decode(
            BaseConfig.self, from: Data(#"{"views": [{"id": "c", "name": "Checklist", "type": "checklist"}]}"#.utf8))
        #expect(alone.views[0].name == "List" && alone.views[0].layout == .checklist)
    }

    @Test func checklistsBecomeListsWithABox() throws {
        let json = #"""
            {"fields": [{"id": "done", "name": "Done", "type": "checkbox"}],
             "views": [{"id": "c", "name": "To Do", "type": "checklist", "hideChecked": true, "groupBy": "done"},
                       {"id": "l", "name": "List", "type": "list"}]}
            """#
        var config = try JSONDecoder().decode(BaseConfig.self, from: Data(json.utf8))
        let todo = config.views[0]
        #expect(todo.type == .list && todo.checkbox == "done" && todo.layout == .checklist)
        #expect(todo.hideChecked == true && todo.groupBy == "done")
        #expect(todo.show == [] && todo.showsContent == false)
        #expect(config.views[1].layout == .list)
        // As Cards, its grouping by a checkbox goes: columns are a Select
        // field's.
        config.setLayout(.cards, ofView: "c")
        #expect(config.views[0].type == .cards && config.views[0].groupBy == nil)
        let none = try JSONDecoder().decode(
            BaseConfig.self, from: Data(#"{"views": [{"id": "c", "name": "C", "type": "checklist"}]}"#.utf8))
        #expect(none.views[0].checkbox == "done")
    }

    @Test func aViewIsNotRenamedToSpaces() {
        var config = BaseConfig()
        let id = config.views[0].id
        config.renameView(id, to: "  ")
        #expect(config.views[0].name == BaseConfig().views[0].name)
        config.renameView(id, to: " Books ")
        #expect(config.views[0].name == "Books")
    }
}
