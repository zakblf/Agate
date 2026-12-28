import Foundation
import Testing
@testable import VaultKit

/// What a later build, another device or another tool writes in the
/// settings files stays there when this build saves them, and a sort or
/// filter rule this build can't apply doesn't make a base unreadable.
@Suite struct UnknownKeysTests {
    static let baseJSON = """
    {
      "version": 1,
      "future": { "a": 1, "b": [true, null, "x"] },
      "fields": [
        { "id": "price", "name": "Price", "type": "number", "format": "currency" },
        { "id": "status", "name": "Status", "type": "select", "options": ["To do", "Done"] }
      ],
      "views": [
        {
          "id": "list", "name": "All", "type": "list", "zoom": 2,
          "sort": [{ "field": "price", "dir": "random" }, { "field": "title", "dir": "asc" }],
          "filter": [
            { "field": "price", "op": "between", "value": "1..5" },
            { "field": "status", "op": "is", "value": "Done" }
          ]
        },
        { "id": "table", "name": "Table", "type": "table" }
      ],
      "templates": [
        { "id": "a", "name": "A", "text": "Hello", "emoji": "👋" },
        { "id": "b", "name": "B", "text": "Bye" }
      ]
    }
    """

    /// The settings encoded as the app writes them, read back as plain JSON.
    static func written(_ config: BaseConfig) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONCoding.encode(config)) as? [String: Any] ?? [:]
    }

    @Test func aBaseWithARuleOfAnUnknownKindStillOpens() throws {
        let config = try JSONCoding.decode(BaseConfig.self, from: Data(Self.baseJSON.utf8))
        #expect(config.views.map(\.id) == ["list", "table"])
        #expect(config.views[0].sort == [SortRule(field: "title", dir: .asc)])
        #expect(config.views[0].filter == [FilterRule(field: "status", op: .is, value: "Done")])
        #expect(config.fields.map(\.id) == ["price", "status"])
    }

    @Test func unknownKeysAndRulesAreWrittenBack() throws {
        var config = try JSONCoding.decode(BaseConfig.self, from: Data(Self.baseJSON.utf8))
        // Changes made in the app keep them.
        config.views[0].name = "Everything"
        config.fields.append(FieldDefinition(id: "due", name: "Due", type: .date))
        let json = try Self.written(config)

        let future = json["future"] as? [String: Any]
        #expect(future?["a"] as? Int == 1)
        #expect((future?["b"] as? [Any])?.count == 3)

        let fields = json["fields"] as? [[String: Any]] ?? []
        #expect(fields.map { $0["id"] as? String } == ["price", "status", "due"])
        #expect(fields[0]["format"] as? String == "currency")
        #expect(fields[1]["format"] == nil)

        let views = json["views"] as? [[String: Any]] ?? []
        #expect(views[0]["name"] as? String == "Everything")
        #expect(views[0]["zoom"] as? Int == 2)
        let sorts = views[0]["sort"] as? [[String: Any]] ?? []
        #expect(sorts.map { $0["dir"] as? String } == ["asc", "random"])
        let filters = views[0]["filter"] as? [[String: Any]] ?? []
        #expect(filters.map { $0["op"] as? String } == ["is", "between"])
        #expect(views[1]["zoom"] == nil)

        let templates = json["templates"] as? [[String: Any]] ?? []
        #expect(templates[0]["emoji"] as? String == "👋")
        #expect(templates[1]["emoji"] == nil)
    }

    @Test func aKnownKeyTakenAwayInTheAppStaysAway() throws {
        var config = try JSONCoding.decode(BaseConfig.self, from: Data("""
        { "views": [{ "id": "list", "name": "List", "type": "list", "groupBy": "status", "zoom": 2 }] }
        """.utf8))
        config.views[0].groupBy = nil
        let views = try Self.written(config)["views"] as? [[String: Any]] ?? []
        #expect(views[0]["groupBy"] == nil)
        #expect(views[0]["zoom"] as? Int == 2)
    }

    @Test func settingsWithNothingUnknownAreWrittenAsBefore() throws {
        let config = BaseConfig(fields: [FieldDefinition(id: "status", name: "Status", type: .select, options: ["A"])])
        let read = try JSONCoding.decode(BaseConfig.self, from: JSONCoding.encode(config))
        #expect(read == config)
        #expect(read.unknownKeys.isEmpty)
    }

    @Test func aMergeKeepsWhatEitherVersionDidntKnow() throws {
        let current = try JSONCoding.decode(BaseConfig.self, from: Data(#"{ "mine": 1 }"#.utf8))
        let other = try JSONCoding.decode(BaseConfig.self, from: Data("""
        { "theirs": 2, "views": [{ "id": "board", "name": "Board", "type": "cards", "zoom": 3 }] }
        """.utf8))
        let json = try Self.written(SettingsMerge.merge(current, with: other))
        #expect(json["mine"] as? Int == 1)
        #expect(json["theirs"] as? Int == 2)
        let views = json["views"] as? [[String: Any]] ?? []
        #expect(views.first { $0["id"] as? String == "board" }?["zoom"] as? Int == 3)
    }

    @Test func aBaseWithAFilterOfANewerAgateCanBeChangedAndKeepsIt() async throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let file = store.inboxURL.appendingPathComponent(VaultLayout.baseConfigFile)
        try FileIO.write(#"{ "version": 1, "views": [{ "id": "a", "name": "A", "type": "list", "filter": [{ "field": "x", "op": "matches" }] }] }"#, to: file)
        let written = try await VaultSession.updateBaseSettings(at: store.inboxURL, store: store) { $0.icon = "book" }
        #expect(written.icon == "book")
        #expect(written.views.map(\.id) == ["a"])
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any] ?? [:]
        let views = json["views"] as? [[String: Any]] ?? []
        let filters = views.first?["filter"] as? [[String: Any]] ?? []
        #expect(filters.map { $0["op"] as? String } == ["matches"])
        #expect(json["icon"] as? String == "book")
    }

    /// A base's color, set in an earlier build too, is read; a view's, which
    /// no longer has one, stays in the file.
    @Test func theColorsOfEarlierBuildsStayInTheFile() throws {
        let old = #"{ "version": 1, "icon": "book", "color": "green", "views": [{ "id": "a", "name": "A", "type": "list", "color": "blue" }] }"#
        var config = try JSONCoding.decode(BaseConfig.self, from: Data(old.utf8))
        #expect(config.color == "green")
        config.icon = "star"
        let json = try Self.written(config)
        #expect(json["icon"] as? String == "star")
        #expect(json["color"] as? String == "green")
        let views = json["views"] as? [[String: Any]] ?? []
        #expect(views.first?["color"] as? String == "blue")
    }

    @Test func theVaultsUnknownKeysStayThroughTheAppsWrites() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        // Another tool adds a key after the app read the settings.
        let read = try store.vaultConfig()
        try Data(#"{ "version": 2, "future": "kept" }"#.utf8).write(to: store.vaultConfigURL)
        var changed = read
        changed.favorites = ["Inbox"]
        try store.saveVaultConfig(changed)

        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: store.vaultConfigURL)) as? [String: Any] ?? [:]
        #expect(json["future"] as? String == "kept")
        #expect(json["favorites"] as? [String] == ["Inbox"])
    }

    /// Each list of known keys names what the part writes, all of it: a key
    /// missing from a list would be written twice, or kept after the app
    /// took it away.
    @Test func theKnownKeysAreWhatEachPartWrites() throws {
        func keys<T: Encodable>(_ value: T) throws -> Set<String> {
            Set((try JSONValue(encoding: value).object ?? [:]).keys)
        }
        let view = ViewConfig(
            id: "v", name: "V", type: .cards, sort: [SortRule(field: "title", dir: .asc)],
            filter: [FilterRule(field: "title", op: .contains, value: "a")], show: ["title"], groupBy: "s",
            cover: "c", checkbox: "d", hideChecked: true, open: .full, widths: ["title": 100], showsTotals: true,
            coverSize: .small, coverRatio: 0.5, coverFormat: .square, cardWidth: 200, showsContent: true,
            icon: "star", cardsPerRow: 3, fieldStyle: .inline, rowSize: .compact, showsImage: false)
        #expect(try keys(view) == ViewConfig.knownKeys)
        let field = FieldDefinition(id: "f", name: "F", type: .rating, options: ["a"], max: 5, visibility: .never)
        #expect(try keys(field) == FieldDefinition.knownKeys)
        #expect(try keys(NamedTemplate(id: "t", name: "T", text: "x", title: "{{date}}")) == NamedTemplate.knownKeys)
    }
}
