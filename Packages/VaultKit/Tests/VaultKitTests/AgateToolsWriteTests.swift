import Foundation
import Testing
@testable import VaultKit

/// The tools an AI changes notes with, on the vault of books of
/// `AgateToolsTests`: what they write, and what they refuse to.
@Suite struct AgateToolsWriteTests {
    typealias Library = AgateToolsTests.Library

    func text(_ library: Library, _ path: String) throws -> String {
        try String(contentsOf: library.store.root.appendingPathComponent(path), encoding: .utf8)
    }

    func version(_ library: Library, _ path: String) throws -> ToolValue {
        try #require(try library.call("read_note", ["path": .string(path)])["version"])
    }

    // MARK: create_note

    @Test func aNewNoteHasItsValuesTextAndACreatedDate() throws {
        let library = try Library()
        let created = try library.call("create_note", [
            "base": "Books", "title": "Foundation", "body": "Psychohistory.\n",
            "properties": ["author": "Isaac Asimov", "rating": 4, "status": "Read", "done": true],
        ])
        #expect(created["path"] == "Books/Foundation.md")
        #expect(created["warnings"] == nil)
        let note = try library.call("read_note", ["path": "Books/Foundation.md"])
        #expect(note["properties"]?["author"] == "Isaac Asimov")
        #expect(note["properties"]?["rating"] == 4)
        #expect(note["properties"]?["done"] == true)
        #expect((note["properties"]?["created"]?.string).flatMap(DateParsing.parse) != nil)
        #expect(note["body"] == "Psychohistory.\n")
        #expect(note["version"] == created["version"])
        // It shows in the views at once.
        #expect(try library.call("query_view", ["base": "Books"])["total"] == 4)
    }

    @Test func aTitleTakenGetsANumber() throws {
        let library = try Library()
        #expect(try library.call("create_note", ["base": "Books", "title": "Dune"])["path"] == "Books/Dune 2.md")
        #expect(try text(library, "Books/Dune.md").contains("Frank Herbert"))
    }

    @Test func aNewNoteComesFromTheBasesTemplate() throws {
        let library = try Library()
        var config = try library.store.baseConfig(at: library.books)
        config.templates = [NamedTemplate(id: "review", name: "Review", text: "---\nstatus: Reading\n---\n## Notes\n")]
        try library.store.saveBaseConfig(config, at: library.books)
        let dry = try library.call("create_note", ["base": "Books", "title": "Solaris", "template": "review", "dry_run": true])
        #expect(dry["text"]?.string?.contains("status: Reading") == true)
        #expect(dry["text"]?.string?.hasSuffix("## Notes\n") == true)
        #expect(!FileManager.default.fileExists(atPath: library.books.appendingPathComponent("Solaris.md").path))
        #expect(throws: ToolError.self) { try library.call("create_note", ["base": "Books", "title": "Solaris", "template": "nope"]) }
    }

    @Test func aNoteInNoBaseIsReadChangedAndMoved() throws {
        let library = try Library()
        try "An idea.\n".write(to: library.store.root.appendingPathComponent("Idea.md"), atomically: true, encoding: .utf8)
        let note = try library.call("read_note", ["path": "Idea"])
        #expect(note["path"] == "Idea.md")
        #expect(note["base"] == nil)
        let version = try #require(note["version"])
        #expect(try library.call("update_note", ["path": "Idea.md", "version": version, "append": "More."])["path"] == "Idea.md")
        #expect(try library.call("move_note", ["path": "Idea.md", "base": "Books"])["path"] == "Books/Idea.md")
        #expect(throws: ToolError.self) { try library.call("read_note", ["path": "Idea.md"]) }
    }

    @Test func aBlankNoteTakesNoTemplate() {
        var config = BaseConfig()
        config.templates = [NamedTemplate(id: "review", name: "Review", text: "## Notes\n", title: "Review")]
        #expect(config.template(id: nil)?.id == "review")
        #expect(config.template(id: BaseConfig.blankTemplateID) == nil)
        #expect(config.newNoteTitle(templateID: BaseConfig.blankTemplateID) == L10n.untitled)
    }

    // MARK: Values

    @Test func valuesMustHaveTheShapeOfTheirField() throws {
        let library = try Library()
        let wrong: [ToolValue] = [
            ["rating": 7], ["rating": "high"], ["rating": true], ["done": "maybe"], ["created": "soon"],
            ["author": ["a": "b"]], ["author": true], ["status": ["Read"]], ["genres": [1, ["x"]]],
            ["title": "Other"], ["modified": "2026-01-01"], [" ": "x"],
        ]
        for properties in wrong {
            #expect(throws: ToolError.self, "\(properties.json())") {
                try library.call("create_note", ["base": "Books", "title": "X", "properties": properties, "dry_run": true])
            }
        }
        // What is read the same is written as Agate writes it.
        let dry = try library.call("create_note", ["base": "Books", "title": "X", "dry_run": true, "properties": [
            "rating": "3", "done": "true", "author": 12, "created": "2026-02-03",
        ]])
        let note = NoteCodec.decode(try #require(dry["text"]?.string))
        #expect(note.frontmatter["rating"] == .number(3))
        #expect(note.frontmatter["done"] == .bool(true))
        #expect(note.frontmatter["author"] == .text("12"))
        #expect(note.frontmatter["created"]?.textValue == "2026-02-03")
    }

    @Test func aValueAgateKeepsButShowsOddlyIsWarnedOf() throws {
        let library = try Library()
        let dry = try library.call("create_note", ["base": "Books", "title": "X", "dry_run": true, "properties": [
            "status": "Abandoned", "genre": "sf",
        ]])
        let warnings = (dry["warnings"]?.array ?? []).compactMap { $0.string }
        #expect(warnings.count == 2)
        #expect(warnings.contains { $0.contains("Abandoned") })
        #expect(warnings.contains { $0.contains("no field “genre”") })
    }

    // MARK: update_note

    @Test func anUpdateChangesOnlyWhatItGives() throws {
        let library = try Library()
        let before = try version(library, "Books/Dune.md")
        let updated = try library.call("update_note", [
            "path": "Books/Dune.md", "version": before, "properties": ["rating": 3, "status": .null],
        ])
        #expect(updated["changed"] == ["rating", "status"])
        let text = try text(library, "Books/Dune.md")
        #expect(!text.contains("status"))
        let lines = text.components(separatedBy: "\n")
        let created = try #require(lines.firstIndex(of: "created: 2026-01-01"))
        let author = try #require(lines.firstIndex(of: "author: Frank Herbert"))
        let rating = try #require(lines.firstIndex(of: "rating: 3"))
        #expect(created < author && author < rating)
        #expect(text.hasSuffix("---\nA desert planet. See [[Hyperion]]."))
        #expect(updated["version"] == (try version(library, "Books/Dune.md")))
        #expect(updated["version"] != before)
    }

    @Test func anUpdateOfAVersionNoLongerThereWritesNothing() throws {
        let library = try Library()
        let old = try version(library, "Books/Dune.md")
        try library.write("Dune", in: library.books, text: "---\nauthor: F. Herbert\n---\nChanged in Agate.\n", modified: Date())
        let changed = try text(library, "Books/Dune.md")
        #expect(throws: ToolError.conflict("The note changed since you read it, so nothing was written. Read it again with read_note, then retry with its new version.")) {
            try library.call("update_note", ["path": "Books/Dune.md", "version": old, "body": "Mine."])
        }
        #expect(throws: ToolError.self) { try library.call("trash_note", ["path": "Books/Dune.md", "version": old]) }
        #expect(try text(library, "Books/Dune.md") == changed)
    }

    @Test func textIsReplacedOrAddedTo() throws {
        let library = try Library()
        var current = try version(library, "Books/Dune.md")
        current = try #require(try library.call("update_note", ["path": "Books/Dune.md", "version": current, "append": "More."])["version"])
        #expect(try text(library, "Books/Dune.md").hasSuffix("See [[Hyperion]].\nMore.\n"))
        _ = try library.call("update_note", ["path": "Books/Dune.md", "version": current, "body": "New text.\n"])
        let note = try library.call("read_note", ["path": "Books/Dune.md"])
        #expect(note["body"] == "New text.\n")
        #expect(note["properties"]?["author"] == "Frank Herbert")
        #expect(throws: ToolError.self) {
            try library.call("update_note", ["path": "Books/Dune.md", "version": note["version"]!, "body": "a", "append": "b"])
        }
        #expect(throws: ToolError.missingArgument("properties, body or append")) {
            try library.call("update_note", ["path": "Books/Dune.md", "version": note["version"]!])
        }
    }

    @Test func anUpdateThatChangesNothingWritesNothing() throws {
        let library = try Library()
        let before = try library.snapshot()
        let current = try version(library, "Books/Dune.md")
        let result = try library.call("update_note", ["path": "Books/Dune.md", "version": current, "properties": ["author": "Frank Herbert"]])
        #expect(result["changed"] == [])
        #expect(result["version"] == current)
        #expect(try library.snapshot() == before)
    }

    @Test func aLockedNoteOrABrokenHeaderIsLeftAlone() throws {
        let library = try Library()
        try Locker(store: library.store, key: VaultKey()).lockItem(at: library.books.appendingPathComponent("Dune.md"))
        let locked = try version(library, "Books/Dune.md")
        #expect(throws: ToolError.locked("This note is locked: only Agate can change it, once the user unlocks it.")) {
            try library.call("update_note", ["path": "Books/Dune.md", "version": locked, "append": "x"])
        }

        try library.write("Broken", in: library.books, text: "---\nauthor: [\n---\nText.\n", modified: Date())
        let broken = try version(library, "Books/Broken.md")
        #expect(throws: ToolError.self) {
            try library.call("update_note", ["path": "Books/Broken.md", "version": broken, "properties": ["rating": 2]])
        }
        // Its text can still be corrected.
        _ = try library.call("update_note", ["path": "Books/Broken.md", "version": broken, "body": "---\nauthor: Me\n---\nText.\n"])
        #expect(try library.call("read_note", ["path": "Books/Broken.md"])["properties"]?["author"] == "Me")
    }

    @Test func aChangedNoteKeepsItsVersionBeforeInTheHistory() throws {
        let library = try Library()
        let history = NoteHistory(store: library.store, folder: library.folder.url.appendingPathComponent("History"))
        let tools = AgateTools(store: library.store, index: try SearchIndex(url: nil), history: history)
        let url = library.books.appendingPathComponent("Dune.md")
        let before = try Data(contentsOf: url)
        let current = try #require(try tools.call("read_note", arguments: ["path": "Books/Dune.md"])["version"])
        _ = try tools.call("update_note", arguments: ["path": "Books/Dune.md", "version": current, "append": "More."])
        let kept = try #require(history.versions(of: url).first)
        #expect(try NoteCodec.encode(try history.note(of: kept)) == String(decoding: before, as: UTF8.self))
    }

    // MARK: rename_note, move_note, trash_note

    @Test func aRenameRewritesTheLinksToTheNote() throws {
        let library = try Library()
        let dry = try library.call("rename_note", ["path": "Books/Hyperion.md", "title": "Hyperion Cantos", "dry_run": true])
        #expect(dry["linksRewrittenIn"] == ["Books/Dune.md"])
        #expect(try text(library, "Books/Dune.md").contains("[[Hyperion]]"))

        let renamed = try library.call("rename_note", ["path": "Books/Hyperion.md", "title": "Hyperion Cantos"])
        #expect(renamed["path"] == "Books/Hyperion Cantos.md")
        #expect(try text(library, "Books/Dune.md").contains("[[Hyperion Cantos]]"))
        #expect(!FileManager.default.fileExists(atPath: library.books.appendingPathComponent("Hyperion.md").path))
        #expect(throws: ToolError.invalidArgument("title", "“Emma” is taken in this base.")) {
            try library.call("rename_note", ["path": "Books/Dune.md", "title": "Emma"])
        }
    }

    @Test func aMoveTakesTheNoteToAnotherBase() throws {
        let library = try Library()
        #expect(try library.call("move_note", ["path": "Books/Emma.md", "base": "Inbox", "dry_run": true])["path"] == "Inbox/Emma.md")
        #expect(FileManager.default.fileExists(atPath: library.books.appendingPathComponent("Emma.md").path))
        #expect(try library.call("move_note", ["path": "Books/Emma.md", "base": "Inbox"])["path"] == "Inbox/Emma.md")
        #expect(try text(library, "Inbox/Emma.md").contains("Jane Austen"))
        #expect(throws: ToolError.self) { try library.call("move_note", ["path": "Inbox/Emma.md", "base": "Inbox"]) }
        #expect(throws: ToolError.self) { try library.call("move_note", ["path": "Inbox/Emma.md", "base": "Health"]) }
    }

    @Test func aNoteGoesToTheTrashNotAway() throws {
        let library = try Library()
        let url = library.books.appendingPathComponent("Emma.md")
        _ = try library.call("trash_note", ["path": "Books/Emma.md", "dry_run": true])
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(try library.call("trash_note", ["path": "Books/Emma.md", "version": version(library, "Books/Emma.md")])["trashed"] == "Books/Emma.md")
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try library.call("query_view", ["base": "Books"])["total"] == 2)
    }
}
