import Foundation
import Testing
@testable import VaultKit

@Suite struct VaultConverterTests {
    /// A small Obsidian vault: books in a folder with a subfolder, daily
    /// notes, an attachments folder, templates and one of Obsidian's bases.
    private func makeObsidianVault(in folder: TemporaryFolder) throws -> URL {
        let root = folder.url.appendingPathComponent("Second Brain", isDirectory: true)
        func write(_ path: String, _ text: String) throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        try write(".obsidian/app.json", #"{"attachmentFolderPath": "Attachments"}"#)
        try write(".obsidian/templates.json", #"{"folder": "Templates"}"#)
        try write(".obsidian/daily-notes.json", #"{"folder": "Daily"}"#)
        try write("Welcome.md", "Start here, then read [[Books/Dune]].\n")
        try write("Books/Dune.md", "---\nauthor: Frank Herbert\nstatus: Read\nrating: 5\n---\nA #classic of #sf/space.\n\n![[dune.jpg]]\n\nSee [[Books/SciFi/Foundation|Asimov]] and `#notatag`.\n")
        try write("Books/Hyperion.md", "---\nauthor: Dan Simmons\nstatus: Reading\nrating: 4\n---\nCover: ![](../Attachments/hyperion%20cover.png)\n")
        try write("Books/Notes.md", "---\nauthor: Me\nstatus: Read\n---\n```\n#include <stdio.h>\n```\n")
        try write("Books/SciFi/Foundation.md", "---\nauthor: Isaac Asimov\n---\nPsychohistory.\n")
        try write("Daily/2026-10-12.md", "Read [Dune](../Books/Dune.md) today. #journal\n")
        try write("Attachments/dune.jpg", "jpg")
        try write("Attachments/hyperion cover.png", "png")
        try write("Attachments/unused.png", "png")
        try write("Templates/Book.md", "---\nauthor:\nstatus: To Read\n---\n# {{title}}\n\nAdded {{date:YYYY-MM-DD}}\n")
        try write("Templates/Meeting.md", "## <% tp.file.title %>\n")
        try write("Board.canvas", "{}")
        try write("Books/Books.base", """
            filters:
              and:
                - file.inFolder("Books")
            views:
              - type: table
                name: Ratings
                order:
                  - file.name
                  - note.author
                  - rating
                sort:
                  - property: rating
                    direction: DESC
                filters:
                  and:
                    - status == "Read"
              - type: map
                name: Map
            """)
        return root
    }

    @Test func plansABasePerFolderOfNotes() throws {
        let folder = try TemporaryFolder()
        let plan = try VaultConverter.plan(for: makeObsidianVault(in: folder))
        #expect(plan.isObsidian)
        #expect(plan.bases.map(\.name) == ["Notes", "Books", "SciFi", "Daily"])
        #expect(plan.bases.map(\.category) == [nil, "Books", "Books", nil])
        #expect(plan.bases.first { $0.name == "Daily" }?.isJournal == true)
        #expect(plan.noteCount == 6)
        #expect(plan.attachmentCount == 2)
        #expect(plan.templates.sorted() == ["Book", "Meeting"])
        #expect(plan.skipped == ["Attachments/unused.png", "Board.canvas"])
        let books = try #require(plan.bases.first { $0.name == "Books" })
        #expect(books.fields.map(\.id).contains("author"))
        #expect(books.fields.map(\.id).contains("tags"))
    }

    @Test func copiesTheVaultAndLeavesTheSourceAlone() throws {
        let folder = try TemporaryFolder()
        let source = try makeObsidianVault(in: folder)
        let before = try String(contentsOf: source.appendingPathComponent("Books/Dune.md"), encoding: .utf8)
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Agate Vault"))

        let report = try VaultConverter.convert(source, into: store)

        #expect(report.bases == ["Notes", "Books", "SciFi", "Daily"])
        #expect(report.notes == 6)
        #expect(report.attachments == 2)
        #expect(report.templates == 1)
        #expect(report.unusedTemplates == ["Meeting"])
        #expect(report.views == 1)
        #expect(try String(contentsOf: source.appendingPathComponent("Books/Dune.md"), encoding: .utf8) == before)
        #expect(FileManager.default.fileExists(atPath: source.appendingPathComponent("Attachments/dune.jpg").path))

        // Links by path are now by title; tags in the text are properties.
        let dune = try store.readNote(at: store.root.appendingPathComponent("Books/Dune.md"))
        #expect(dune.body.contains("[[Foundation|Asimov]]"))
        #expect(dune.body.contains("![[dune.jpg]]"))
        #expect(dune.tags == ["classic", "sf/space"])
        #expect(dune.frontmatter["author"] == .text("Frank Herbert"))
        let welcome = try store.readNote(at: store.root.appendingPathComponent("Notes/Welcome.md"))
        #expect(welcome.body == "Start here, then read [[Dune]].\n")
        let notes = try store.readNote(at: store.root.appendingPathComponent("Books/Notes.md"))
        #expect(notes.tags.isEmpty)

        // Embedded files sit in the base's assets, found from the note.
        #expect(FileManager.default.fileExists(atPath: store.root.appendingPathComponent("Books/.assets/dune.jpg").path))
        let hyperion = try store.readNote(at: store.root.appendingPathComponent("Books/Hyperion.md"))
        #expect(hyperion.body.contains("![](.assets/hyperion%20cover.png)"))
        #expect(!FileManager.default.fileExists(atPath: store.root.appendingPathComponent("Attachments").path))

        // Daily notes get their date, and a link to a file is a link.
        let day = try store.readNote(at: store.root.appendingPathComponent("Daily/2026-10-12.md"))
        #expect(day.frontmatter["date"] == .text("2026-10-12"))
        #expect(day.body.hasPrefix("Read [[Dune]] today."))

        // Templates, Obsidian's views and categories.
        let books = try store.baseConfig(at: store.root.appendingPathComponent("Books"))
        #expect(books.templates.map(\.name) == ["Book"])
        #expect(books.template?.contains("{{date}}") == true)
        let ratings = try #require(books.views.first { $0.name == "Ratings" })
        #expect(ratings.type == .table)
        #expect(ratings.show == ["author", "rating"])
        #expect(ratings.sort == [SortRule(field: "rating", dir: .desc)])
        #expect(ratings.filter == [FilterRule(field: "status", op: .is, value: "Read")])
        #expect(!books.views.contains { $0.name == "Map" })

        let config = try store.vaultConfig()
        #expect(config.category(ofBase: "Books") == "Books")
        #expect(config.category(ofBase: "SciFi") == "Books")
    }

    @Test func whatIsImportedKeepsItsDates() throws {
        let folder = try TemporaryFolder()
        let source = try makeObsidianVault(in: folder)
        let created = Date(timeIntervalSince1970: 1_600_000_000), modified = Date(timeIntervalSince1970: 1_650_000_000)
        // A note rewritten on the way, one copied as it is, a picture.
        let files = ["Books/Dune.md": "Books/Dune.md", "Books/Notes.md": "Books/Notes.md", "Attachments/dune.jpg": "Books/.assets/dune.jpg"]
        for path in files.keys {
            try FileManager.default.setAttributes(
                [.creationDate: created, .modificationDate: modified], ofItemAtPath: source.appendingPathComponent(path).path)
        }
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Agate Vault"))
        _ = try VaultConverter.convert(source, into: store)

        for path in files.values {
            let kept = try FileManager.default.attributesOfItem(atPath: store.root.appendingPathComponent(path).path)
            #expect(kept[.creationDate] as? Date == created)
            #expect(kept[.modificationDate] as? Date == modified)
        }
    }

    @Test func aListOfOneValueKeepsAllItSays() {
        func single(_ text: String) -> PropertyValue? { VaultImporter.single(.list([text])) }
        #expect(single("4") == .number(4) && single("-2.5") == .number(-2.5) && single("0") == .number(0) && single("0.5") == .number(0.5))
        for text in ["0612345678", "+33612345678", "12345678901234567890", "nan", "1e5", "2026-10-04"] {
            #expect(single(text) == .text(text))
        }
    }

    @Test func aFailedImportLeavesNothingBehind() throws {
        let folder = try TemporaryFolder()
        let source = try makeObsidianVault(in: folder)
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("New", isDirectory: true))
        let before = try FileManager.default.contentsOfDirectory(atPath: store.root.path).sorted()
        #expect(throws: (any Error).self) {
            try VaultConverter.convert(source, into: store) { done, _ in
                // Planned, and gone when its turn to be copied comes.
                if done == 0 { try? FileManager.default.removeItem(at: source.appendingPathComponent("Books/Notes.md")) }
            }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.root.path).sorted() == before)
        #expect(FileManager.default.fileExists(atPath: source.appendingPathComponent("Books/Dune.md").path))
    }

    @Test func theCopySaysHowFarItHasGone() throws {
        let folder = try TemporaryFolder()
        let source = try makeObsidianVault(in: folder)
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Agate Vault"))
        let heard = Heard()

        let report = try VaultConverter.convert(source, into: store) { done, total in heard.append(done, total) }

        let steps = heard.steps
        #expect(steps.first?.done == 0)
        #expect(steps.last?.done == steps.last?.total)
        #expect(steps.last?.total == report.notes + report.attachments + report.files)
        #expect(steps.map(\.done) == steps.map(\.done).sorted())
    }

    @Test func theReadingSaysHowFarItHasGone() throws {
        let folder = try TemporaryFolder()
        let heard = Heard()
        let plan = try VaultConverter.plan(for: makeObsidianVault(in: folder)) { done, total in heard.append(done, total) }
        #expect(heard.steps.first?.done == 0)
        #expect(heard.steps.last?.done == plan.noteCount && heard.steps.last?.total == plan.noteCount)
    }

    @Test func aCancelledImportLeavesNoVault() async throws {
        let folder = try TemporaryFolder()
        let source = try makeObsidianVault(in: folder)
        let root = folder.url.appendingPathComponent("New", isDirectory: true)
        let task = Task.detached {
            // Told from the task's own thread, as the copy starts.
            try VaultConverter.createVault(at: root, from: source) { _, _ in withUnsafeCurrentTask { $0?.cancel() } }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: root.path))
        #expect(FileManager.default.fileExists(atPath: source.appendingPathComponent("Books/Dune.md").path))
    }

    @Test func notesOfOneNameAllCome() throws {
        let folder = try TemporaryFolder()
        let source = folder.url.appendingPathComponent("Notes", isDirectory: true)
        // Two folders in one base, each with a note and a picture of one
        // name, in another case.
        for (path, text) in [("Books/A/Index.md", "One ![[p.png]] [x](p.png)"), ("Books/B/index.md", "Two ![](p.png)")] {
            let url = source.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            try text.write(to: url.deletingLastPathComponent().appendingPathComponent("p.png"), atomically: true, encoding: .utf8)
        }
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("New", isDirectory: true))
        let report = try VaultConverter.convert(source, into: store, structure: .init(baseLevel: 1))
        #expect(report.notes == 2 && report.attachments == 2)
        let base = store.root.appendingPathComponent("Books", isDirectory: true)
        let notes = try FileManager.default.contentsOfDirectory(atPath: base.path).filter { $0.hasSuffix(".md") }
        #expect(Set(notes.map { $0.lowercased() }) == ["index.md", "index 2.md"])
        let texts = try notes.map { try String(contentsOf: base.appendingPathComponent($0), encoding: .utf8) }
        #expect(texts.contains { $0.contains("One") } && texts.contains { $0.contains("Two") && $0.contains("p%202.png") })
    }

    @Test func workSideBySideKeepsItsOrder() throws {
        var told: [Int] = []
        let all = try SideBySide.map(1_000, advanced: { told.append($0) }) { $0 * 2 }
        #expect(all == (0..<1_000).map { $0 * 2 })
        #expect(told == told.sorted() && told.last == 1_000)
    }

    /// What a copy said of its progress, from its thread.
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: [(done: Int, total: Int)] = []
        var steps: [(done: Int, total: Int)] { lock.withLock { kept } }
        func append(_ done: Int, _ total: Int) { lock.withLock { kept.append((done, total)) } }
    }

    @Test func convertsOnlyTheChosenFoldersIntoAVaultWithBases() throws {
        let folder = try TemporaryFolder()
        let source = try makeObsidianVault(in: folder)
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("Vault"))
        try store.createBase(named: "Books")

        let report = try VaultConverter.convert(source, into: store, bases: ["Books"])

        #expect(report.bases == ["Books 2"])
        #expect(report.notes == 3)
        #expect(FileManager.default.fileExists(atPath: store.root.appendingPathComponent("Books 2/Dune.md").path))
        #expect(!FileManager.default.fileExists(atPath: store.root.appendingPathComponent("SciFi").path))
    }

    @Test func onlyTheTopFoldersCanBeBases() throws {
        let folder = try TemporaryFolder()
        let source = try makeObsidianVault(in: folder)
        let structure = VaultConverter.Structure(baseLevel: 1)
        let plan = try VaultConverter.plan(for: source, structure: structure)
        #expect(plan.depth == 2)
        #expect(plan.bases.map(\.name) == ["Notes", "Books", "Daily"])
        #expect(plan.bases.map(\.category) == [nil, nil, nil])
        #expect(plan.bases.first { $0.name == "Books" }?.noteCount == 4)
        #expect(plan.bases.first { $0.name == "Books" }?.fields.contains { $0.id == "folder" } == true)

        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let report = try VaultConverter.convert(source, into: store, structure: structure)
        #expect(report.bases == ["Notes", "Books", "Daily"])
        let foundation = try store.readNote(at: store.root.appendingPathComponent("Books/Foundation.md"))
        #expect(foundation.frontmatter["folder"] == .text("SciFi"))
        let dune = try store.readNote(at: store.root.appendingPathComponent("Books/Dune.md"))
        #expect(dune.frontmatter["folder"] == nil)
    }

    @Test func basesOfTheSameNameMergeWithTheirFolderAsAProperty() throws {
        let folder = try TemporaryFolder()
        let source = folder.url.appendingPathComponent("Areas", isDirectory: true)
        for path in ["Work/Projects/Launch.md", "Personal/Projects/Garden.md", "Work/Projects/Old/Site.md", "Work/Inbox.md"] {
            let url = source.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "A note.".write(to: url, atomically: true, encoding: .utf8)
        }

        let kept = try VaultConverter.plan(for: source, structure: .init(baseLevel: 2))
        #expect(kept.bases.map(\.name) == ["Projects", "Work", "Projects (Work)"])
        #expect(kept.bases.map(\.category) == ["Personal", "Work", "Work"])

        let structure = VaultConverter.Structure(baseLevel: 2, mergesAbove: true)
        let merged = try VaultConverter.plan(for: source, structure: structure)
        #expect(merged.bases.map(\.name) == ["Projects", "Work"])
        #expect(merged.bases.first?.noteCount == 3)
        #expect(merged.bases.map(\.category) == [nil, nil])

        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        try VaultConverter.convert(source, into: store, structure: structure)
        let site = try store.readNote(at: store.root.appendingPathComponent("Projects/Site.md"))
        #expect(site.frontmatter["area"] == .text("Work"))
        #expect(site.frontmatter["folder"] == .text("Old"))
        let garden = try store.readNote(at: store.root.appendingPathComponent("Projects/Garden.md"))
        #expect(garden.frontmatter["area"] == .text("Personal"))
    }

    @Test func thePlanShowsWhatEachFolderBecomes() throws {
        let folder = try TemporaryFolder()
        let source = folder.url.appendingPathComponent("Garden", isDirectory: true)
        for path in ["Areas/Work/Projects/Launch.md", "Areas/Work/Inbox.md", "Areas/Personal/Projects/Kitchen.md", "Journal/Today.md"] {
            let url = source.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "A note.".write(to: url, atomically: true, encoding: .utf8)
        }
        typealias Role = VaultConverter.PlannedFolder.Role
        func roles(_ structure: VaultConverter.Structure) throws -> [String: Role] {
            let plan = try VaultConverter.plan(for: source, structure: structure)
            return Dictionary(uniqueKeysWithValues: plan.folders.map { ($0.id, $0.role) })
        }

        let every = try VaultConverter.plan(for: source)
        #expect(every.folders.map(\.id) == ["Areas", "Areas/Personal", "Areas/Personal/Projects", "Areas/Work",
                                             "Areas/Work/Projects", "Journal"])
        #expect(every.folders.map(\.level) == [0, 1, 2, 1, 2, 0])
        #expect(every.folders.first { $0.id == "Areas/Work" }?.noteCount == 1)
        let everyRoles = try roles(.everyFolder)
        #expect(everyRoles["Areas"] == .collection)
        #expect(everyRoles["Areas/Personal"] == Role.none)
        #expect(everyRoles["Areas/Work/Projects"] == .base("Areas/Work/Projects"))

        let top = try roles(.init(baseLevel: 1))
        #expect(top["Areas"] == .base("Areas"))
        #expect(top["Areas/Work/Projects"] == .folder("Areas"))

        let merged = try roles(.init(baseLevel: 2, mergesAbove: true))
        #expect(merged["Areas"] == .area)
        #expect(merged["Areas/Work"] == .base("*/work"))
        #expect(merged["Areas/Work/Projects"] == .folder("*/work"))
        #expect(merged["Journal"] == .base("Journal"))
    }

    @Test func aCodeProjectsDependenciesAreNotNotes() throws {
        let folder = try TemporaryFolder()
        let source = folder.url.appendingPathComponent("Courses", isDirectory: true)
        for path in ["Web/Lab.md", "Web/app/node_modules/left-pad/README.md", "Python/Notes.md",
                     "Python/env/pyvenv.cfg", "Python/env/lib/README.md", "Python/env.md"] {
            let url = source.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "A note.".write(to: url, atomically: true, encoding: .utf8)
        }

        let plan = try VaultConverter.plan(for: source)
        #expect(plan.bases.map(\.name) == ["Python", "Web"])
        #expect(plan.bases.map(\.noteCount) == [2, 1])
    }

    @Test func aPlainFolderOfNotesNeedsNoObsidianSettings() throws {
        let folder = try TemporaryFolder()
        let source = folder.url.appendingPathComponent("Notes", isDirectory: true)
        try FileManager.default.createDirectory(at: source.appendingPathComponent("Recipes"), withIntermediateDirectories: true)
        try "Pancakes #breakfast".write(to: source.appendingPathComponent("Recipes/Pancakes.md"), atomically: true, encoding: .utf8)
        let plan = try VaultConverter.plan(for: source)
        #expect(!plan.isObsidian)
        #expect(plan.bases.map(\.name) == ["Recipes"])
        #expect(plan.bases.first?.category == nil)
    }

    @Test func templatesMovesToMultipleNamedOnesAndBack() throws {
        var config = BaseConfig(template: "## Résumé\n")
        #expect(config.templates.map(\.name) == [NamedTemplate.defaultName])
        let encoded = String(decoding: try JSONEncoder().encode(config), as: UTF8.self)
        #expect(encoded.contains("\"template\""))
        #expect(!encoded.contains("\"templates\""))

        config.templates.append(NamedTemplate(name: "Article", text: "Source: "))
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(BaseConfig.self, from: data)
        #expect(decoded.templates.map(\.name) == [NamedTemplate.defaultName, "Article"])
        #expect(decoded.template == "## Résumé\n")
        #expect(decoded.template(id: decoded.templates[1].id)?.text == "Source: ")

        config.template = nil
        #expect(config.templates.count == 2)
        #expect(config.template == "")
    }

    @Test func aTemplateNamesNewNotes() throws {
        let now = try #require(DateParsing.parse("2026-10-13T14:05:00"))
        var config = BaseConfig()
        #expect(config.newNoteTitle(now: now) == "Untitled")
        config.templates = [NamedTemplate(name: "Journal", title: "Journal {{date}} {{time}}")]
        #expect(config.newNoteTitle(now: now).hasPrefix("Journal 2026-10-13 "))
        #expect(!config.newNoteTitle(now: now).contains(":"))
        config.templates[0].title = "  "
        #expect(config.newNoteTitle(now: now) == "Untitled")
        let decoded = try JSONDecoder().decode(BaseConfig.self, from: JSONEncoder().encode(
            BaseConfig(template: "x")))
        #expect(decoded.templates.first?.title == nil)
    }

    /// Obsidian writes a list property even for one value, keeps its views
    /// in a `Bases` folder, says the folder in each view, and filters with
    /// list literals: the bases keep their choices, views and filters.
    @Test func obsidianViewsAndChoicesCarryOver() throws {
        let folder = try TemporaryFolder()
        let root = folder.url.appendingPathComponent("Vault", isDirectory: true)
        func write(_ path: String, _ text: String) throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        try write(".obsidian/app.json", "{}")
        try write(".obsidian/types.json", #"{"types": {"status": "multitext", "genre": "multitext", "score": "number"}}"#)
        try write("Shows/Frieren.md", "---\nstatus:\n  - Watched\ngenre:\n  - Anime\n  - Fantasy\nscore: \"9\"\ncover: f.jpg\n---\n")
        try write("Shows/Dune.md", "---\nstatus: Planned\ngenre:\n  - Movie\nscore: 8\n---\n")
        try write("Shows/Arcane.md", "---\nstatus:\n  - Watched\ngenre:\n  - Serie\nscore: 10\n---\n")
        try write("Shows/Blank.md", "---\nstatus: []\n---\n")
        try write("Bases/Shows.base", """
            filters:
              and:
                - file.inFolder("Shows")
                - '!file.inFolder("Shows/images")'
                - score > 5
            views:
              - type: cards
                name: Anime
                filters:
                  and:
                    - genre == ["Anime"]
                    - status != "Planned"
                    - '!cover.isEmpty()'
                image: note.cover
                imageAspectRatio: 1.5
                cardSize: 200
                order:
                  - file.name
                  - status
                  - formula.Total
              - type: table
                name: Ideas
                filters:
                  or:
                    - status == "Planned"
                    - genre.contains("Movie")
                columnSize:
                  file.name: 300
                  note.status: 120
            """)
        try write("Bases/Elsewhere.base", """
            views:
              - type: table
                name: Recent
                filters:
                  and:
                    - file.inFolder("Shows")
                    - genre.contains("Serie")
                sort:
                  - property: file.ctime
                    direction: DESC
            """)
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Agate Vault"))

        try VaultConverter.convert(root, into: store)

        let config = try store.baseConfig(at: store.root.appendingPathComponent("Shows"))
        let types = Dictionary(uniqueKeysWithValues: config.fields.map { ($0.id, $0.type) })
        #expect(types["status"] == .select)
        #expect(types["genre"] == .multiSelect)
        #expect(types["score"] == .number)
        #expect(config.fields.first { $0.id == "status" }?.options == ["Watched", "Planned"])

        // Only Obsidian's views, with the file's filters and their own.
        #expect(config.views.map(\.name).sorted() == ["Anime", "Ideas", "Recent"])
        func view(_ name: String) throws -> ViewConfig { try #require(config.views.first { $0.name == name }) }
        let anime = try view("Anime")
        #expect(anime.type == .cards)
        #expect(anime.filter == [
            FilterRule(field: "score", op: .after, value: "5"),
            FilterRule(field: "genre", op: .is, value: "Anime"),
            FilterRule(field: "status", op: .isNot, value: "Planned"),
            FilterRule(field: "cover", op: .isNotEmpty),
        ])
        #expect(anime.show == ["status"])
        #expect(anime.cover == "cover")
        #expect(anime.coverRatio == 1.5)
        #expect(anime.cardWidth == 200)
        // An `or` cannot be said here: only the file's filter is left.
        let ideas = try view("Ideas")
        #expect(ideas.filter == [FilterRule(field: "score", op: .after, value: "5")])
        #expect(ideas.widths == ["title": 300, "status": 120])
        let recent = try view("Recent")
        #expect(recent.filter == [FilterRule(field: "genre", op: .contains, value: "Serie")])
        #expect(recent.sort == [SortRule(field: "created", dir: .desc)])

        // One value in a list is now that value; a real list stays one.
        let frieren = try store.readNote(at: store.root.appendingPathComponent("Shows/Frieren.md"))
        #expect(frieren.frontmatter["status"] == .text("Watched"))
        #expect(frieren.frontmatter["genre"] == .list(["Anime", "Fantasy"]))
        let dune = try store.readNote(at: store.root.appendingPathComponent("Shows/Dune.md"))
        #expect(dune.frontmatter["genre"] == .list(["Movie"]))
    }

    @Test func obsidianFiltersAgateCanSay() {
        let known: Set<String> = ["status", "tags", "due", "title"]
        func rules(_ text: String) -> [FilterRule] { VaultConverter.ObsidianBase.filters(text, known: known) }
        #expect(rules(#"status == "Done""#) == [FilterRule(field: "status", op: .is, value: "Done")])
        #expect(rules("note.status == Done") == [FilterRule(field: "status", op: .is, value: "Done")])
        #expect(rules(#"status == ["A", "B"]"#) == [
            FilterRule(field: "status", op: .is, value: "A"), FilterRule(field: "status", op: .is, value: "B"),
        ])
        #expect(rules(#"status.contains("oin")"#) == [FilterRule(field: "status", op: .contains, value: "oin")])
        #expect(rules("status.isEmpty()") == [FilterRule(field: "status", op: .isEmpty)])
        #expect(rules("!status.isEmpty()") == [FilterRule(field: "status", op: .isNotEmpty)])
        #expect(rules("!status") == [FilterRule(field: "status", op: .isEmpty)])
        #expect(rules(#"due < "2026-01-01""#) == [FilterRule(field: "due", op: .before, value: "2026-01-01")])
        #expect(rules(#"file.hasTag("book")"#) == [FilterRule(field: "tags", op: .contains, value: "book")])
        // What a rule cannot say is left out rather than said wrong.
        #expect(rules(#"due >= "2026-01-01""#).isEmpty)
        #expect(rules(#"!status.contains("x")"#).isEmpty)
        #expect(rules("score > other + 1").isEmpty)
        #expect(rules(#"unknown == "x""#).isEmpty)
        #expect(rules(#"file.inFolder("Books")"#).isEmpty)
    }

    @Test func obsidianPlaceholdersBecomeAgateOnes() {
        #expect(VaultConverter.agatePlaceholders("{{date:YYYY}} {{ time:HH:mm }} <% tp.file.title %> <%tp.date.now(\"YYYY\")%>")
            == "{{date}} {{time}} {{title}} {{date}}")
    }
}
