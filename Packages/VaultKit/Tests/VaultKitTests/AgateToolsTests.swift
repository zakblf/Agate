import Foundation
import Testing
@testable import VaultKit

/// The tools an AI reads a vault with: what they give, and what they
/// refuse, on a small vault of books.
@Suite struct AgateToolsTests {
    /// Books with a few fields and four views, a note in Inbox linking to
    /// Dune, and a locked base.
    final class Library {
        let folder: TemporaryFolder
        let store: VaultStore
        let tools: AgateTools
        let books: URL

        init() throws {
            folder = try TemporaryFolder()
            store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
            tools = AgateTools(store: store, index: try SearchIndex(url: nil))
            books = try store.createBase(named: "Books")
            try Data(Self.settings.utf8).write(to: books.appendingPathComponent("base.json"))
            var config = try store.vaultConfig()
            config.categories = [VaultCategory(name: "Reading", bases: ["Books"])]
            try store.saveVaultConfig(config)

            let start = Date(timeIntervalSince1970: 1_800_000_000)
            try write("Dune", in: books, text: """
                ---
                created: 2026-01-01
                author: Frank Herbert
                rating: 5
                status: Read
                tags: [scifi]
                ---
                A desert planet. See [[Hyperion]].
                """, modified: start.addingTimeInterval(30))
            try write("Hyperion", in: books, text: """
                ---
                created: 2026-01-02
                author: Dan Simmons
                rating: 4
                status: Reading
                ---
                Pilgrims, and a #space opera.
                """, modified: start.addingTimeInterval(20))
            try write("Emma", in: books, text: """
                ---
                created: 2026-01-03
                author: Jane Austen
                status: To read
                done: true
                ---
                Matchmaking.
                """, modified: start.addingTimeInterval(10))
            try write("Reading list", in: store.inboxURL, text: "Start with [[Dune]].\n", modified: start)

            let health = try store.createBase(named: "Health")
            try store.createNote(inBase: health, title: "Blood test")
            try Locker(store: store, key: VaultKey()).lockBase(at: health)
        }

        static let settings = """
            {
              "version": 1,
              "icon": "book",
              "fields": [
                { "id": "author", "name": "Author", "type": "text" },
                { "id": "rating", "name": "Rating", "type": "rating", "max": 5 },
                { "id": "status", "name": "Status", "type": "select", "options": ["To read", "Reading", "Read"] },
                { "id": "done", "name": "Done", "type": "checkbox" }
              ],
              "views": [
                { "id": "all", "name": "All", "type": "table", "show": ["author", "rating"] },
                { "id": "best", "name": "Best", "type": "table", "sort": [{ "field": "rating", "dir": "desc" }],
                  "filter": [{ "field": "rating", "op": "isNotEmpty" }] },
                { "id": "board", "name": "By status", "type": "cards", "groupBy": "status" },
                { "id": "todo", "name": "To do", "type": "list", "checkbox": "done", "hideChecked": true }
              ]
            }
            """

        func write(_ title: String, in base: URL, text: String, modified: Date) throws {
            let url = base.appendingPathComponent(title + ".md")
            try Data(text.utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        }

        /// Every file of the vault, with its bytes.
        func snapshot() throws -> [String: Data] {
            var files: [String: Data] = [:]
            let enumerator = FileManager.default.enumerator(at: store.root, includingPropertiesForKeys: [.isRegularFileKey])
            while let url = enumerator?.nextObject() as? URL {
                guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
                files[store.relativePath(of: url)] = try Data(contentsOf: url)
            }
            return files
        }

        func call(_ name: String, _ arguments: ToolValue = [:]) throws -> ToolValue {
            try tools.call(name, arguments: arguments)
        }
    }

    // MARK: The tools

    @Test func everyToolIsDescribedAndAnswers() throws {
        let library = try Library()
        let names = AgateTools.definitions.map(\.name)
        #expect(Set(names).count == names.count)
        let version = try #require(try library.call("read_note", ["path": "Books/Dune.md"])["version"])
        let books = try library.call("get_base", ["base": "Books"])
        let settings = try #require(books["settings"])
        let settingsVersion = try #require(books["version"])
        let before = try library.snapshot()
        let minimal: [String: ToolValue] = [
            "get_base": ["base": "Books"], "search_notes": ["query": "dune"], "read_note": ["path": "Books/Dune.md"],
            "query_view": ["base": "Books"], "backlinks": ["path": "Books/Dune.md"],
            "create_note": ["base": "Books", "title": "New", "dry_run": true],
            "update_note": ["path": "Books/Dune.md", "version": version, "append": "More.", "dry_run": true],
            "rename_note": ["path": "Books/Dune.md", "title": "Arrakis", "dry_run": true],
            "move_note": ["path": "Books/Dune.md", "base": "Inbox", "dry_run": true],
            "trash_note": ["path": "Books/Dune.md", "dry_run": true],
            "update_base": ["base": "Books", "version": settingsVersion, "settings": settings, "dry_run": true],
            "create_base": ["name": "Films", "dry_run": true],
        ]
        for definition in AgateTools.definitions {
            #expect(!definition.description.isEmpty)
            // The tools that write all have a dry run.
            #expect(definition.isReadOnly == !definition.argumentNames.contains("dry_run"))
            #expect(definition.isDestructive == (definition.name == "trash_note"))
            #expect(definition.inputSchema["type"] == "object")
            #expect(definition.inputSchema["additionalProperties"] == false)
            #expect(Set(definition.requiredArguments).isSubset(of: definition.argumentNames))
            // Each one runs with only what it requires.
            let result = try library.call(definition.name, minimal[definition.name] ?? [:])
            #expect(result.object != nil)
            #expect(try ToolValue.parse(Data(result.json().utf8)) == result)
        }
        // A dry run writes nothing.
        #expect(try library.snapshot() == before)
    }

    @Test func aCallAskedWrongSaysWhatToCorrect() throws {
        let library = try Library()
        #expect(throws: ToolError.unknownTool("read_notes", known: AgateTools.definitions.map(\.name))) {
            try library.call("read_notes")
        }
        #expect(throws: ToolError.missingArgument("path")) { try library.call("read_note") }
        #expect(throws: ToolError.unknownArgument("title", known: ["path", "raw"])) {
            try library.call("read_note", ["path": "Books/Dune.md", "title": "Dune"])
        }
        #expect(throws: ToolError.invalidArgument("limit", "It must be a whole number from 1 to 100.")) {
            try library.call("search_notes", ["query": "dune", "limit": 1000])
        }
        #expect(throws: ToolError.invalidArgument("arguments", "They must be a JSON object.")) {
            try library.call("list_tags", ["a"])
        }
        // A null argument is one left out.
        #expect(try library.call("read_note", ["path": "Books/Dune.md", "raw": .null])["title"] == "Dune")
    }

    // MARK: vault_overview and get_base

    @Test func theOverviewListsTheBasesTheirFieldsAndViews() throws {
        let library = try Library()
        let overview = try library.call("vault_overview")
        #expect(overview["vault"] == "V")
        let bases = try #require(overview["bases"]?.array)
        #expect(Set(bases.compactMap { $0["name"]?.string }) == ["Inbox", "Books"])
        let books = try #require(bases.first { $0["name"] == "Books" })
        #expect(books["category"] == "Reading")
        #expect(books["items"] == 3)
        #expect(books["icon"] == "book")
        #expect(books["fields"]?.array?.compactMap { $0["id"]?.string } == ["author", "rating", "status", "done"])
        #expect(books["fields"]?.array?[2]["options"] == ["To read", "Reading", "Read"])
        #expect(books["views"]?.array?.compactMap { $0["layout"]?.string } == ["table", "table", "board", "checklist"])
        // A locked base shows its name and nothing else.
        #expect(overview["lockedBases"] == [["name": "Health"]])
        #expect(overview["categories"] == [["name": "Reading", "bases": ["Books"]]])
    }

    @Test func aBaseGivesItsFileAsItIsAndWhatItsViewsDo() throws {
        let library = try Library()
        let base = try library.call("get_base", ["base": "books"])
        #expect(base["name"] == "Books")
        #expect(base["settingsPath"] == "Books/base.json")
        #expect(base["settings"] == (try ToolValue.parse(Data(Library.settings.utf8))))
        #expect(base["fields"]?.array?.compactMap { $0["id"]?.string } == ["author", "rating", "status", "done", "title", "created", "modified"])
        let best = try #require(base["views"]?.array?.first { $0["id"] == "best" })
        #expect(best["sort"] == [["field": "rating", "dir": "desc"]])
        #expect(best["filter"] == [["field": "rating", "op": "isNotEmpty"]])
        #expect(best["shows"] == ["author", "rating", "status", "done"])
        #expect(base["error"] == nil)
    }

    @Test func aBaseThatCantBeReadSaysSoAndShowsItsFile() throws {
        let library = try Library()
        try Data(#"{ "fields": ["#.utf8).write(to: library.books.appendingPathComponent("base.json"))
        let base = try library.call("get_base", ["base": "Books"])
        #expect(base["settings"] == #"{ "fields": ["#)
        #expect(base["error"]?.string?.contains("can't read") == true)
        #expect(throws: ToolError.self) { try library.call("query_view", ["base": "Books"]) }
    }

    @Test func aLockedBaseOrAFolderOutsideTheBasesIsRefused() throws {
        let library = try Library()
        #expect(throws: ToolError.locked("The base “Health” is locked. Only Agate can open it, once the user unlocks it there.")) {
            try library.call("get_base", ["base": "Health"])
        }
        #expect(throws: ToolError.self) { try library.call("get_base", ["base": "Nope"]) }
        for name in [".agate", "../V", "Books/Dune.md", ""] {
            #expect(throws: ToolError.self) { try library.call("get_base", ["base": .string(name)]) }
        }
    }

    // MARK: search_notes

    @Test func searchFindsNotesByTheirWordsTagsAndBase() throws {
        let library = try Library()
        func titles(_ arguments: ToolValue) throws -> [String] {
            try library.call("search_notes", arguments)["results"]?.array?.compactMap { $0["title"]?.string } ?? []
        }
        #expect(try titles(["query": "desert"]) == ["Dune"])
        #expect(try titles(["query": "herb"]) == ["Dune"])
        #expect(try titles(["query": "#scifi"]) == ["Dune"])
        #expect(try Set(titles(["query": "dune"])) == ["Dune", "Reading list"])
        #expect(try titles(["query": "dune", "base": "Inbox"]) == ["Reading list"])
        #expect(try titles(["query": "dune", "limit": 1]).count == 1)
        let dune = try #require(try library.call("search_notes", ["query": "desert"])["results"]?.array?.first)
        #expect(dune["path"] == "Books/Dune.md")
        #expect(dune["base"] == "Books")
        #expect(dune["tags"] == ["scifi"])
        #expect(dune["excerpt"]?.string?.contains("desert planet") == true)
    }

    @Test func searchSeesANoteWrittenSinceTheLastCall() throws {
        let library = try Library()
        #expect(try library.call("search_notes", ["query": "zeppelin"])["results"] == [])
        try library.write("Airships", in: library.books, text: "A zeppelin.\n", modified: Date())
        #expect(try library.call("search_notes", ["query": "zeppelin"])["results"]?.array?.first?["path"] == "Books/Airships.md")
    }

    // MARK: read_note

    @Test func aNoteGivesItsValuesTextLinksAndVersion() throws {
        let library = try Library()
        let dune = try library.call("read_note", ["path": "Books/Dune.md"])
        #expect(dune["title"] == "Dune")
        #expect(dune["base"] == "Books")
        #expect(dune["kind"] == "note")
        #expect(dune["properties"] == [
            "created": "2026-01-01", "author": "Frank Herbert", "rating": 5, "status": "Read", "tags": ["scifi"],
        ])
        #expect(dune["body"] == "A desert planet. See [[Hyperion]].")
        #expect(dune["links"] == ["Hyperion"])
        #expect(dune["text"] == nil)
        let version = try #require(dune["version"]?.string)
        #expect(version.count == 16)

        // The same without `.md`, with the file's text when asked.
        let again = try library.call("read_note", ["path": "Books/Dune", "raw": true])
        #expect(again["version"]?.string == version)
        #expect(again["text"]?.string?.hasPrefix("---\ncreated: 2026-01-01\n") == true)

        // Another version once it changes.
        try library.write("Dune", in: library.books, text: "Changed.\n", modified: Date())
        #expect(try library.call("read_note", ["path": "Books/Dune.md"])["version"]?.string != version)
    }

    @Test func aPathOutsideTheBasesIsRefused() throws {
        let library = try Library()
        for path in ["../V/Books/Dune.md", ".agate/vault.json", "Books/base.json", "Dune.md", "Books/Nope.md", "Books/.assets/x.png", "/etc/hosts", "Books/../Inbox/Reading list.md"] {
            #expect(throws: ToolError.self, "\(path)") { try library.call("read_note", ["path": .string(path)]) }
        }
        #expect(throws: ToolError.self) { try library.call("read_note", ["path": "Health/Blood test.md"]) }
    }

    @Test func aLockedNoteGivesItsValuesButNotItsText() throws {
        let library = try Library()
        let url = library.books.appendingPathComponent("Dune.md")
        try Locker(store: library.store, key: VaultKey()).lockItem(at: url)
        let dune = try library.call("read_note", ["path": "Books/Dune.md", "raw": true])
        #expect(dune["locked"] == true)
        #expect(dune["properties"]?["author"] == "Frank Herbert")
        #expect(dune["body"]?.string?.contains("desert") == false)
        #expect(dune["text"] == nil)
        #expect(dune["links"] == nil)
        // Nor does search find it by its text.
        #expect(try library.call("search_notes", ["query": "desert"])["results"] == [])
        let listed = try library.call("query_view", ["base": "Books", "view": "all"])["items"]?.array?.first { $0["title"] == "Dune" }
        #expect(listed?["locked"] == true)
    }

    @Test func aFileGivesTheValuesItsBaseKeeps() throws {
        let library = try Library()
        try Data([0x25, 0x50, 0x44, 0x46]).write(to: library.books.appendingPathComponent("Map.pdf"))
        var config = try library.store.baseConfig(at: library.books)
        config.files["Map.pdf"] = FileMeta(tags: ["maps"], properties: Frontmatter([Property(key: "author", value: .text("Herbert"))]))
        try library.store.saveBaseConfig(config, at: library.books)
        let map = try library.call("read_note", ["path": "Books/Map.pdf"])
        #expect(map["kind"] == "pdf")
        #expect(map["properties"]?["author"] == "Herbert")
        #expect(map["body"] == nil)
    }

    // MARK: query_view

    @Test func aViewListsItsNotesAsTheAppShowsThem() throws {
        let library = try Library()
        // Every note, newest first, with the base's fields.
        let all = try library.call("query_view", ["base": "Books"])
        #expect(all["total"] == 3)
        #expect(all["items"]?.array?.compactMap { $0["title"]?.string } == ["Dune", "Hyperion", "Emma"])
        #expect(all["items"]?.array?.first?["values"] == ["author": "Frank Herbert", "rating": 5, "status": "Read"])
        #expect(all["view"] == nil)

        // A view: its filter, sort and fields.
        let best = try library.call("query_view", ["base": "Books", "view": "Best"])
        #expect(best["view"] == ["id": "best", "name": "Best", "layout": "table"])
        #expect(best["items"]?.array?.compactMap { $0["title"]?.string } == ["Dune", "Hyperion"])
        let shown = try library.call("query_view", ["base": "Books", "view": "all"])
        #expect(shown["items"]?.array?.first?["values"] == ["author": "Frank Herbert", "rating": 5])

        // A checklist hides what is checked when it says so.
        let todo = try library.call("query_view", ["base": "Books", "view": "todo"])
        #expect(todo["items"]?.array?.compactMap { $0["title"]?.string } == ["Dune", "Hyperion"])
    }

    @Test func aBoardGivesItsGroupsInTheOrderOfTheOptions() throws {
        let library = try Library()
        let board = try library.call("query_view", ["base": "Books", "view": "board"])
        #expect(board["groupedBy"] == "status")
        let groups = try #require(board["groups"]?.array)
        #expect(groups.map { $0["value"] } == ["To read", "Reading", "Read", .null])
        #expect(groups.map { $0["total"] } == [1, 1, 1, 0])
        #expect(groups[2]["items"]?.array?.first?["title"] == "Dune")
        #expect(board["items"] == nil)
    }

    @Test func aFilterAndSortGivenReplaceTheViews() throws {
        let library = try Library()
        let read = try library.call("query_view", [
            "base": "Books", "view": "all", "filter": [["field": "status", "op": "isNot", "value": "Read"]],
            "sort": [["field": "title", "dir": "asc"]], "fields": ["status", "created"],
        ])
        #expect(read["items"]?.array?.compactMap { $0["title"]?.string } == ["Emma", "Hyperion"])
        #expect(read["items"]?.array?.first?["values"]?["status"] == "To read")
        #expect(read["items"]?.array?.first?["values"]?["created"]?.string?.hasPrefix("2026-01-0") == true)
        // A number given as a number.
        let five = try library.call("query_view", ["base": "Books", "filter": [["field": "rating", "op": "is", "value": 5]]])
        #expect(five["items"]?.array?.compactMap { $0["title"]?.string } == ["Dune"])
        // Pages.
        let page = try library.call("query_view", ["base": "Books", "limit": 2, "offset": 1, "fields": "all"])
        #expect(page["items"]?.array?.compactMap { $0["title"]?.string } == ["Hyperion", "Emma"])
        #expect(page["hasMore"] == false)
        #expect(page["items"]?.array?.last?["values"]?["done"] == true)
    }

    @Test func aWrongViewFieldOrRuleSaysWhatThereIs() throws {
        let library = try Library()
        #expect(throws: ToolError.invalidArgument("view", "This base has no view “Recent”. Its views are: all (All), best (Best), board (By status), todo (To do).")) {
            try library.call("query_view", ["base": "Books", "view": "Recent"])
        }
        let wrong: [ToolValue] = [
            ["filter": [["field": "genre", "op": "is", "value": "x"]]],
            ["filter": [["field": "status", "op": "matches", "value": "x"]]],
            ["filter": ["status"]],
            ["filter": "status is Read"],
            ["sort": [["field": "rating", "dir": "down"]]],
            ["fields": ["genre"]],
            ["fields": "some"],
        ]
        for extra in wrong {
            var arguments = extra.object ?? [:]
            arguments["base"] = "Books"
            #expect(throws: ToolError.self, "\(extra.json())") { try library.call("query_view", .object(arguments)) }
        }
    }

    // MARK: backlinks and list_tags

    @Test func backlinksAreTheNotesLinkingToATitle() throws {
        let library = try Library()
        let dune = try library.call("backlinks", ["path": "Books/Dune.md"])
        #expect(dune["backlinks"]?.array?.compactMap { $0["path"]?.string } == ["Inbox/Reading list.md"])
        let hyperion = try library.call("backlinks", ["path": "Books/Hyperion.md"])
        #expect(hyperion["backlinks"]?.array?.compactMap { $0["path"]?.string } == ["Books/Dune.md"])
        #expect(try library.call("backlinks", ["path": "Books/Emma.md"])["backlinks"] == [])
    }

    @Test func tagsComeFromValuesAndText() throws {
        let library = try Library()
        let tags = try #require(try library.call("list_tags")["tags"]?.array)
        #expect(Set(tags.compactMap { $0["name"]?.string }) == ["scifi", "space"])
        #expect(tags.allSatisfy { $0["count"] == 1 })
        #expect(try library.call("list_tags", ["limit": 1])["tags"]?.array?.count == 1)
    }

    // MARK: JSON

    @Test func valuesReadAndWriteAsJSON() throws {
        let text = #"{"a":[1,2.5,true,null,"x"],"b":{"c":false}}"#
        let value = try ToolValue.parse(Data(text.utf8))
        #expect(value == ["a": [1, 2.5, true, .null, "x"], "b": ["c": false]])
        #expect(value.json() == text)
        #expect(ToolValue(PropertyValue.list(["a", "b"])) == ["a", "b"])
        #expect(ToolValue(PropertyValue.number(3)).json() == "3")
    }
}
