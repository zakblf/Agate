import Foundation
import Testing
@testable import VaultKit

/// The tools an AI changes a base's settings with, on the vault of books
/// of `AgateToolsTests`: what they write, and the settings they refuse.
@Suite struct AgateToolsBaseTests {
    typealias Library = AgateToolsTests.Library

    /// The base's `base.json` as get_base gives it, and its version.
    func baseSettings(_ library: Library, _ base: String = "Books") throws -> (settings: [String: ToolValue], version: ToolValue) {
        let result = try library.call("get_base", ["base": .string(base)])
        return (try #require(result["settings"]?.object), try #require(result["version"]))
    }

    func update(_ library: Library, dryRun: Bool = false, _ change: (inout [String: ToolValue]) -> Void) throws -> ToolValue {
        var (current, version) = try baseSettings(library)
        change(&current)
        return try library.call("update_base", ["base": "Books", "version": version, "settings": .object(current), "dry_run": .bool(dryRun)])
    }

    /// The array under `key`, changed by `change`.
    static func edit(_ settings: inout [String: ToolValue], _ key: String, _ change: (inout [ToolValue]) -> Void) {
        var array = settings[key]?.array ?? []
        change(&array)
        settings[key] = .array(array)
    }

    /// `value` with `key` set.
    static func setting(_ value: ToolValue, _ key: String, _ new: ToolValue) -> ToolValue {
        var object = value.object ?? [:]
        object[key] = new
        return .object(object)
    }

    // MARK: update_base

    @Test func newSettingsAreWrittenAndShowAtOnce() throws {
        let library = try Library()
        let result = try update(library) { settings in
            Self.edit(&settings, "fields") { fields in
                fields[0] = Self.setting(fields[0], "name", "Writer")
                fields[2] = Self.setting(fields[2], "options", ["To read", "Reading", "Read", "Abandoned"])
                fields.append(["id": "pages", "name": "Pages", "type": "number"])
            }
            Self.edit(&settings, "views") { views in
                views.append(["id": "long", "name": "Long", "type": "table", "sort": [["field": "pages", "dir": "desc"]]])
            }
        }
        #expect(result["warnings"] == nil)
        let config = try library.store.baseConfig(at: library.books)
        #expect(config.fields.map(\.name) == ["Writer", "Rating", "Status", "Done", "Pages"])
        #expect(config.fields[2].options?.last == "Abandoned")
        #expect(config.views.last?.sort == [SortRule(field: "pages", dir: .desc)])
        #expect(result["version"] == (try baseSettings(library).version))
        #expect(try library.call("query_view", ["base": "Books", "view": "long"])["total"] == 3)
    }

    @Test func settingsChangedSinceTheyWereReadAreNotReplaced() throws {
        let library = try Library()
        let (settings, version) = try baseSettings(library)
        var config = try library.store.baseConfig(at: library.books)
        config.icon = "star"
        try library.store.saveBaseConfig(config, at: library.books)
        let before = try library.snapshot()
        #expect(throws: ToolError.self) {
            try library.call("update_base", ["base": "Books", "version": version, "settings": .object(settings)])
        }
        #expect(try library.snapshot() == before)
    }

    @Test func settingsAgateWouldReadOtherwiseAreRefused() throws {
        let library = try Library()
        let wrong: [(String, (inout [String: ToolValue]) -> Void)] = [
            ("groupby", { Self.edit(&$0, "views") { $0[2] = Self.setting($0[2], "groupby", "status") } }),
            ("txt", { Self.edit(&$0, "fields") { $0.append(["id": "isbn", "name": "ISBN", "type": "txt"]) } }),
            ("kanban", { Self.edit(&$0, "views") { $0[2] = Self.setting($0[2], "type", "kanban") } }),
            ("genre", { Self.edit(&$0, "views") { $0[0] = Self.setting($0[0], "show", ["genre"]) } }),
            ("Two fields", { Self.edit(&$0, "fields") { $0.append(["id": "author", "name": "Author 2", "type": "text"]) } }),
            ("every item's own", { Self.edit(&$0, "fields") { $0.append(["id": "title", "name": "Title", "type": "text"]) } }),
            ("must be a checkbox", { Self.edit(&$0, "views") { $0[3] = Self.setting($0[3], "checkbox", "author") } }),
            ("filter rule", { Self.edit(&$0, "views") { $0[1] = Self.setting($0[1], "filter", [["field": "rating", "op": "between", "value": "1"]]) } }),
            ("Two views", { Self.edit(&$0, "views") { $0.append(["id": "all", "name": "Again", "type": "list"]) } }),
            ("encrypted", { $0["encrypted"] = true }),
            ("1 to 10", { Self.edit(&$0, "fields") { $0[1] = Self.setting($0[1], "max", 20) } }),
            ("can't read", { $0["fields"] = "author" }),
        ]
        let before = try library.snapshot()
        for (expected, change) in wrong {
            do {
                _ = try update(library, change)
                Issue.record("Written: \(expected)")
            } catch let error as ToolError {
                #expect(error.localizedDescription.contains(expected), "\(error.localizedDescription)")
            }
        }
        #expect(try library.snapshot() == before)
    }

    @Test func theSchemaKeyAndTheFilesValuesAreKept() throws {
        let library = try Library()
        var config = try library.store.baseConfig(at: library.books)
        config.files["Map.pdf"] = FileMeta(tags: ["maps"])
        try library.store.saveBaseConfig(config, at: library.books)
        _ = try update(library) { settings in
            settings["files"] = nil
            settings["$schema"] = "https://raw.githubusercontent.com/zakblf/Agate/main/docs/format/schema/base.schema.json"
        }
        let (written, _) = try baseSettings(library)
        #expect(written["$schema"] != nil)
        #expect(try library.store.baseConfig(at: library.books).files["Map.pdf"]?.tags == ["maps"])
    }

    @Test func whatTheNotesWillShowDifferentlyIsWarnedOf() throws {
        let library = try Library()
        let result = try update(library, dryRun: true) { settings in
            Self.edit(&settings, "fields") { fields in
                fields[0] = Self.setting(fields[0], "id", "writer")
                fields[1] = Self.setting(fields[1], "type", "number")
                fields.remove(at: 3)
            }
            Self.edit(&settings, "views") { views in
                views.removeAll { $0["id"] == "todo" }
                views[0] = Self.setting(views[0], "show", ["rating"])
                views[2] = Self.setting(views[2], "groupBy", "rating")
            }
        }
        let warnings = (result["warnings"]?.array ?? []).compactMap { $0.string }
        #expect(warnings.contains { $0.contains("changed its id from “author” to “writer”") })
        #expect(warnings.contains { $0.contains("goes from rating to number") })
        #expect(warnings.contains { $0.contains("“done” is removed") })
        #expect(warnings.contains { $0.contains("“To do” is removed") })
        #expect(warnings.contains { $0.contains("a board needs a select") })
        #expect(result["dryRun"] == true)
        #expect(result["text"]?.string?.contains("\"writer\"") == true)
        #expect(try library.store.baseConfig(at: library.books).fields.first?.id == "author")
    }

    @Test func settingsThatCantBeReadCanBeReplaced() throws {
        let library = try Library()
        try Data(#"{ "fields": ["#.utf8).write(to: library.books.appendingPathComponent("base.json"))
        let version = try #require(try library.call("get_base", ["base": "Books"])["version"])
        _ = try library.call("update_base", ["base": "Books", "version": version, "settings": [
            "version": 1, "fields": [["id": "author", "name": "Author", "type": "text"]],
            "views": [["id": "all", "name": "All", "type": "table"]],
        ]])
        #expect(try library.store.baseConfig(at: library.books).fields.map(\.id) == ["author"])
    }

    // MARK: create_base

    @Test func aNewBaseHasItsSettingsAndCategory() throws {
        let library = try Library()
        let created = try library.call("create_base", ["name": "Films", "category": "Watching", "settings": [
            "version": 1, "icon": "film",
            "fields": [["id": "director", "name": "Director", "type": "text"]],
            "views": [["id": "all", "name": "All", "type": "table"]],
        ]])
        #expect(created["base"] == "Films")
        let overview = try library.call("vault_overview")
        let films = try #require(overview["bases"]?.array?.first { $0["name"] == "Films" })
        #expect(films["category"] == "Watching")
        #expect(films["fields"]?.array?.first?["id"] == "director")
        #expect(created["version"] == (try baseSettings(library, "Films").version))
        // The note tools can use it at once.
        #expect(try library.call("create_note", ["base": "Films", "title": "Stalker", "properties": ["director": "Tarkovsky"]])["path"] == "Films/Stalker.md")
        // And a category of that name already there takes it.
        _ = try library.call("create_base", ["name": "Plays", "category": "watching"])
        #expect(try library.store.vaultConfig().categories.first { $0.name == "Watching" }?.bases == ["Films", "Plays"])
    }

    @Test func aBaseNameTakenOrSettingsWrongAreRefused() throws {
        let library = try Library()
        for name in ["books", "Health", ".agate", ""] {
            #expect(throws: ToolError.self, "\(name)") { try library.call("create_base", ["name": .string(name)]) }
        }
        #expect(throws: ToolError.self) {
            try library.call("create_base", ["name": "Films", "settings": ["views": [["id": "a", "type": "grid"]]]])
        }
        #expect(!FileManager.default.fileExists(atPath: library.store.root.appendingPathComponent("Films").path))
        // Without settings, Agate's default.
        _ = try library.call("create_base", ["name": "Films"])
        let films = try library.store.baseConfig(at: library.store.root.appendingPathComponent("Films"))
        #expect(films.fields.isEmpty)
        #expect(films.views == BaseConfig().views)
    }
}
