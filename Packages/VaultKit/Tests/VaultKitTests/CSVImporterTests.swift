import Foundation
import Testing
@testable import VaultKit

@Suite struct CSVImporterTests {
    private func csv(_ text: String) throws -> CSVFile {
        try CSVFile(Data(text.utf8))
    }

    /// Progress updates collected from the import's thread.
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: [(done: Int, total: Int)] = []
        var steps: [(done: Int, total: Int)] { lock.withLock { kept } }
        func append(_ done: Int, _ total: Int) { lock.withLock { kept.append((done, total)) } }
    }

    // MARK: New base

    @Test func importsIntoANewBase() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let file = try csv("""
            Title;Author;Status;Rating;Genres;Owned;Body;Created
            Dune;Frank Herbert;Lu;4/5;"SF; Classique";oui;"A desert planet.";14/03/2026
            Emma;Jane Austen;À lire;5/5;Classique;non;"Highbury.";02/01/2026
            1984;George Orwell;Lu;3/5;SF;oui;;11/11/2025
            """)
        let columns = CSVColumn.columns(of: file)
        let preview = CSVImporter.note(for: file.rows[0], columns: columns)

        let report = try CSVImporter.importFile(
            file, columns: columns, into: store, destination: .newBase(name: "Books"), skipsExisting: false)

        #expect(report == CSVImporter.Report(base: "Books", notes: 3, skipped: 0, keptAsText: 0))
        let base = store.root.appendingPathComponent("Books")
        let expectedDune = """
            ---
            created: 2026-03-14
            author: Frank Herbert
            status: Lu
            rating: 4
            genres: [SF, Classique]
            owned: true
            ---
            A desert planet.
            """
        #expect(try String(contentsOf: base.appendingPathComponent("Dune.md"), encoding: .utf8) == expectedDune)
        #expect(preview.title == "Dune")
        #expect(preview.keptAsText == 0)
        #expect(try NoteCodec.encode(preview.note) == expectedDune)

        let config = try store.baseConfig(at: base)
        #expect(config.fields.map(\.id) == ["author", "status", "rating", "genres", "owned"])
        #expect(config.fields.map(\.type) == [.text, .select, .rating, .multiSelect, .checkbox])
        #expect(config.field("status")?.options == ["Lu", "À lire"])
        #expect(config.field("genres")?.options == ["SF", "Classique"])
        #expect(config.field("rating")?.max == 5)
        #expect(config.views.map(\.id) == ["list", "table"])
        #expect(config.views[1].show == ["author", "status", "rating", "genres", "owned"])
        #expect(try store.vaultConfig().baseOrder == ["Books"])

        // Same name in another case takes a free name and is sanitized.
        let second = try CSVImporter.importFile(
            file, columns: columns, into: store, destination: .newBase(name: "books"), skipsExisting: false)
        #expect(second.base == "books 2")
        let sanitized = try CSVImporter.importFile(
            file, columns: columns, into: store, destination: .newBase(name: "  Reads/2026  "), skipsExisting: false)
        #expect(sanitized.base == "Reads-2026")
        #expect(try store.vaultConfig().baseOrder == ["Books", "books 2", "Reads-2026"])
    }

    @Test func keepsTheOrderOfTheLines() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let titles = (0..<300).map { "Note \($0 * 7919 % 300)" }
        let file = try csv("Title,Status\n" + titles.map { "\($0),Read" }.joined(separator: "\n"))
        _ = try CSVImporter.importFile(
            file, columns: CSVColumn.columns(of: file), into: store,
            destination: .newBase(name: "Books"), skipsExisting: false)

        let base = store.root.appendingPathComponent("Books")
        let dates = try titles.map { title in
            let path = base.appendingPathComponent("\(title).md").path
            return try #require(FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)
        }
        #expect(zip(dates, dates.dropFirst()).allSatisfy { $0 > $1 })
    }

    // MARK: Existing base

    @Test func importsIntoAnExistingBaseWithoutTouchingExistingData() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let initialConfig = BaseConfig(
            icon: "book",
            fields: [
                FieldDefinition(id: "status", name: "Statut", type: .select, options: ["Lu"]),
                FieldDefinition(id: "tags", name: "Tags", type: .multiSelect, options: ["sf"]),
                FieldDefinition(id: "pages", name: "Pages", type: .number),
            ],
            template: "## Notes\n",
            views: [
                .defaultList,
                ViewConfig(id: "board", name: "Board", type: .cards, groupBy: "status"),
            ]
        )
        let books = try store.createBase(named: "Books", config: initialConfig)
        let existingNote = books.appendingPathComponent("Existing.md")
        try "---\nstatus: Lu\n---\nUntouched\n".write(to: existingNote, atomically: true, encoding: .utf8)
        let existingNoteBytes = try Data(contentsOf: existingNote)

        let file = try csv("""
            Title;Statut;Tags;Pages;Author
            Dune;À lire;"sf; classic";412;Frank Herbert
            Emma;Lu;classic;320;Jane Austen
            """)
        var columns = CSVColumn.columns(of: file, for: initialConfig)
        // Existing field's type and name must win over the column's.
        columns[3].target = .field(FieldDefinition(id: "pages", name: "Length", type: .text))

        let report = try CSVImporter.importFile(
            file, columns: columns, into: store, destination: .base(books), skipsExisting: false)

        #expect(report == CSVImporter.Report(base: "Books", notes: 2, skipped: 0, keptAsText: 0))
        #expect(try Data(contentsOf: existingNote) == existingNoteBytes)
        let dune = try store.readNote(at: books.appendingPathComponent("Dune.md"))
        #expect(dune.frontmatter["status"] == .text("À lire"))
        #expect(dune.frontmatter["tags"] == .list(["sf", "classic"]))
        #expect(dune.frontmatter["pages"] == .number(412))
        #expect(dune.frontmatter["author"] == .text("Frank Herbert"))
        #expect(dune.body.isEmpty)

        let updated = try store.baseConfig(at: books)
        #expect(updated.fields.map(\.id) == ["status", "tags", "pages", "author"])
        #expect(updated.field("status")?.name == "Statut")
        #expect(updated.field("status")?.options == ["Lu", "À lire"])
        #expect(updated.field("tags")?.options == ["sf", "classic"])
        #expect(updated.field("pages")?.name == "Pages")
        #expect(updated.field("pages")?.type == .number)
        #expect(updated.icon == "book")
        #expect(updated.views == initialConfig.views)
        #expect(updated.templates == initialConfig.templates)

        // When nothing changes in base.json, the file is not rewritten.
        let baseJSONURL = books.appendingPathComponent(VaultLayout.baseConfigFile)
        let compact = Data(#"{"version":1,"fields":[{"id":"status","name":"Statut","type":"select","options":["Lu","À lire"]}]}"#.utf8)
        try compact.write(to: baseJSONURL, options: .atomic)
        let unchangedCSV = try csv("Title,Statut\nUbik,Lu\n")
        let unchangedCols = CSVColumn.columns(of: unchangedCSV, for: try store.baseConfig(at: books))
        _ = try CSVImporter.importFile(
            unchangedCSV, columns: unchangedCols, into: store, destination: .base(books), skipsExisting: false)
        #expect(try Data(contentsOf: baseJSONURL) == compact)

        // A folder without base.json is refused.
        let loose = store.root.appendingPathComponent("Loose", isDirectory: true)
        try FileManager.default.createDirectory(at: loose, withIntermediateDirectories: true)
        #expect(throws: VaultError.notABase("Loose")) {
            try CSVImporter.importFile(
                unchangedCSV, columns: unchangedCols, into: store, destination: .base(loose), skipsExisting: false)
        }
    }

    @Test func neverOverwritesAFileAppearingMeanwhileInAnExistingBase() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let books = try store.createBase(named: "Books")
        let existing = books.appendingPathComponent("Existing.md")
        try "Existing".write(to: existing, atomically: true, encoding: .utf8)
        let baseJSONURL = books.appendingPathComponent(VaultLayout.baseConfigFile)
        let baseJSONBefore = try Data(contentsOf: baseJSONURL)

        let file = try csv("Title,Author\nAlpha,A\nBeta,B\nGamma,C\n")
        let columns = CSVColumn.columns(of: file)
        let intruding = books.appendingPathComponent("Beta.md")

        #expect(throws: (any Error).self) {
            try CSVImporter.importFile(
                file, columns: columns, into: store, destination: .base(books), skipsExisting: false
            ) { done, _ in
                if done == 0 {
                    try? Data("Appeared meanwhile".utf8).write(to: intruding)
                }
            }
        }

        #expect(try String(contentsOf: intruding, encoding: .utf8) == "Appeared meanwhile")
        #expect(!FileManager.default.fileExists(atPath: books.appendingPathComponent("Alpha.md").path))
        #expect(!FileManager.default.fileExists(atPath: books.appendingPathComponent("Gamma.md").path))
        #expect(try String(contentsOf: existing, encoding: .utf8) == "Existing")
        #expect(try Data(contentsOf: baseJSONURL) == baseJSONBefore)
    }

    // MARK: Duplicates and skipsExisting

    @Test func handlesDuplicatesAndCaseWithAndWithoutSkipsExisting() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let config = BaseConfig(fields: [
            FieldDefinition(id: "status", name: "Status", type: .select, options: ["Lu"]),
            FieldDefinition(id: "rating", name: "Rating", type: .number),
        ])
        let file = try csv("""
            Title,Status,Rating
            DUNE,SkippedOnly,bad
            Café,SkippedOnly,bad
            Emma,ImportedOnly,5
            emma,Lu,4
            ,Lu,3
            """)
        let columns = CSVColumn.columns(of: file, for: config)

        func makePopulatedBase(named name: String) throws -> URL {
            let base = try store.createBase(named: name, config: config)
            try "Original Dune".write(to: base.appendingPathComponent("Dune.md"), atomically: true, encoding: .utf8)
            // NFD on disk while the CSV holds NFC "Café".
            try "Original Cafe".write(to: base.appendingPathComponent("Cafe\u{0301}.md"), atomically: true, encoding: .utf8)
            try "Original Untitled".write(to: base.appendingPathComponent("Untitled.md"), atomically: true, encoding: .utf8)
            return base
        }

        // With skipsExisting: pre-existing titles (ignoring case and Unicode form)
        // are skipped; untitled rows and in-file duplicates are never skipped.
        let skipping = try makePopulatedBase(named: "Skipping")
        let skippedReport = try CSVImporter.importFile(
            file, columns: columns, into: store, destination: .base(skipping), skipsExisting: true)
        #expect(skippedReport == CSVImporter.Report(base: "Skipping", notes: 3, skipped: 2, keptAsText: 0))
        let skippingNotes = Set(
            try FileManager.default.contentsOfDirectory(atPath: skipping.path)
                .filter { $0.hasSuffix(".md") }
                .map { $0.precomposedStringWithCanonicalMapping.lowercased() })
        #expect(skippingNotes == ["dune.md", "café.md", "untitled.md", "untitled 2.md", "emma.md", "emma 2.md"])
        #expect(try String(contentsOf: skipping.appendingPathComponent("Dune.md"), encoding: .utf8) == "Original Dune")
        // Options from skipped rows are not added.
        #expect(try store.baseConfig(at: skipping).field("status")?.options == ["Lu", "ImportedOnly"])

        // Without skipsExisting: colliding titles receive numbered names.
        let keeping = try makePopulatedBase(named: "Keeping")
        let keptReport = try CSVImporter.importFile(
            file, columns: columns, into: store, destination: .base(keeping), skipsExisting: false)
        #expect(keptReport == CSVImporter.Report(base: "Keeping", notes: 5, skipped: 0, keptAsText: 2))
        let keepingNotes = Set(
            try FileManager.default.contentsOfDirectory(atPath: keeping.path)
                .filter { $0.hasSuffix(".md") }
                .map { $0.precomposedStringWithCanonicalMapping.lowercased() })
        #expect(keepingNotes == [
            "dune.md", "dune 2.md", "café.md", "café 2.md",
            "untitled.md", "untitled 2.md", "emma.md", "emma 2.md",
        ])
        #expect(try String(contentsOf: keeping.appendingPathComponent("Dune.md"), encoding: .utf8) == "Original Dune")
        #expect(try store.baseConfig(at: keeping).field("status")?.options == ["Lu", "SkippedOnly", "ImportedOnly"])
    }

    // MARK: Titles, values and body

    @Test func handlesUntitledInvalidAndMissingTitleColumns() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let file = try csv("Title,Note\n,a\n   ,b\n...,c\nA/B:C,d\n")
        let columns = CSVColumn.columns(of: file)

        let report = try CSVImporter.importFile(
            file, columns: columns, into: store, destination: .newBase(name: "Titles"), skipsExisting: false)
        #expect(report.notes == 4)
        let base = store.root.appendingPathComponent("Titles")
        let names = try FileManager.default.contentsOfDirectory(atPath: base.path)
            .filter { $0.hasSuffix(".md") }
            .sorted()
        #expect(names == ["A-B-C.md", "Untitled 2.md", "Untitled 3.md", "Untitled.md"])

        // No title column at all: every row becomes Untitled, Untitled 2…
        let noTitleCSV = try csv("Author,Year\nHerbert,1965\nAusten,1815\n")
        var noTitleCols = CSVColumn.columns(of: noTitleCSV)
        noTitleCols[0].target = .field(FieldDefinition(id: "author", name: "Author", type: .text))
        #expect(CSVImporter.note(for: noTitleCSV.rows[0], columns: noTitleCols).title == L10n.untitled)
        _ = try CSVImporter.importFile(
            noTitleCSV, columns: noTitleCols, into: store, destination: .newBase(name: "NoTitle"), skipsExisting: false)
        let noTitleNames = try FileManager.default.contentsOfDirectory(
            atPath: store.root.appendingPathComponent("NoTitle").path)
            .filter { $0.hasSuffix(".md") }
            .sorted()
        #expect(noTitleNames == ["Untitled 2.md", "Untitled.md"])
    }

    @Test func keepsUnreadableValuesAsTextAndCountsThem() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let file = try csv("""
            Title;Price;Due;Done;Rating;Created;Author;Author2;Ignored
            Valid;12,50;14/03/2026;oui;4/5;2026-01-01;Frank;Second;skip
            Broken;  circa 1965  ;  soon  ;  maybe  ;  99/5  ;  unknown  ;;Fallback;skip
            Empty;   ;;;;;;;skip
            """)
        var columns = CSVColumn.columns(of: file)
        columns[0].target = .title
        columns[1].target = .field(FieldDefinition(id: "price", name: "Price", type: .number))
        columns[2].target = .field(FieldDefinition(id: "due", name: "Due", type: .date))
        columns[3].target = .field(FieldDefinition(id: "done", name: "Done", type: .checkbox))
        columns[4].target = .field(FieldDefinition(id: "rating", name: "Rating", type: .rating, max: 5))
        columns[5].target = .created
        columns[6].target = .field(FieldDefinition(id: "author", name: "Author", type: .text))
        columns[7].target = .field(FieldDefinition(id: "author", name: "Author 2", type: .text))
        columns[8].target = .skipped

        let brokenPreview = CSVImporter.note(for: file.rows[1], columns: columns)
        #expect(brokenPreview.keptAsText == 5)

        let report = try CSVImporter.importFile(
            file, columns: columns, into: store, destination: .newBase(name: "Mixed"), skipsExisting: false)
        #expect(report == CSVImporter.Report(base: "Mixed", notes: 3, skipped: 0, keptAsText: 5))

        let base = store.root.appendingPathComponent("Mixed")
        let valid = try store.readNote(at: base.appendingPathComponent("Valid.md"))
        #expect(valid.frontmatter.keys == ["created", "price", "due", "done", "rating", "author"])
        #expect(valid.frontmatter["price"] == .number(12.5))
        #expect(valid.frontmatter["due"] == .text("2026-03-14"))
        #expect(valid.frontmatter["done"] == .bool(true))
        #expect(valid.frontmatter["rating"] == .number(4))
        #expect(valid.frontmatter["author"] == .text("Frank"))

        let broken = try store.readNote(at: base.appendingPathComponent("Broken.md"))
        #expect(broken.frontmatter["created"] == .text("unknown"))
        #expect(broken.frontmatter["price"] == .text("circa 1965"))
        #expect(broken.frontmatter["due"] == .text("soon"))
        #expect(broken.frontmatter["done"] == .text("maybe"))
        #expect(broken.frontmatter["rating"] == .text("99/5"))
        #expect(broken.frontmatter["author"] == .text("Fallback"))
        #expect(broken.frontmatter["ignored"] == nil)

        let empty = try store.readNote(at: base.appendingPathComponent("Empty.md"))
        #expect(empty.frontmatter.isEmpty)

        // Duplicate field ids appear only once in base.json.
        let config = try store.baseConfig(at: base)
        #expect(config.fields.filter { $0.id == "author" }.count == 1)
    }

    @Test func protectsBodyStartingWithFrontmatterBlock() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let fencedBody = "---\nauthor: Fake\n---\nReal body"
        let rulesBody = "---\nFirst section\n---\nSecond section"
        let file = try csv("Title,Content\nFenced,\"\(fencedBody)\"\nRules,\"\(rulesBody)\"\n")
        let columns = CSVColumn.columns(of: file)

        _ = try CSVImporter.importFile(
            file, columns: columns, into: store, destination: .newBase(name: "Body"), skipsExisting: false)

        let base = store.root.appendingPathComponent("Body")
        let fencedURL = base.appendingPathComponent("Fenced.md")
        let fenced = try store.readNote(at: fencedURL)
        #expect(fenced.frontmatter.isEmpty)
        #expect(fenced.body == "\n" + fencedBody)
        #expect(fenced.body.trimmingCharacters(in: .newlines) == fencedBody)

        let rulesURL = base.appendingPathComponent("Rules.md")
        let rules = try store.readNote(at: rulesURL)
        #expect(rules.frontmatter.isEmpty)
        #expect(rules.body == "\n" + rulesBody)
        // Adding a property later does not trip over the leading `---` block.
        try store.updateProperties(at: rulesURL) { $0["tag"] = .text("ok") }
        #expect(try store.readNote(at: rulesURL).frontmatter["tag"] == .text("ok"))

        // A note that already has properties keeps its body verbatim.
        let withProps = try csv("Title,Author,Content\nDune,Real,\"\(fencedBody)\"\n")
        let built = CSVImporter.note(for: withProps.rows[0], columns: CSVColumn.columns(of: withProps))
        let reread = NoteCodec.decode(try NoteCodec.encode(built.note))
        #expect(reread.frontmatter["author"] == .text("Real"))
        #expect(reread.body == fencedBody)
    }

    // MARK: Cancellation and locking

    @Test func cancellingMidImportLeavesNothingInANewBase() async throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let vaultBefore = try Data(contentsOf: store.vaultConfigURL)
        let lines = ["Title,Author"] + (1...200).map { "Book \($0),Author \($0)" }
        let file = try csv(lines.joined(separator: "\n"))
        let columns = CSVColumn.columns(of: file)
        let heard = Heard()

        let task = Task.detached {
            try CSVImporter.importFile(
                file, columns: columns, into: store, destination: .newBase(name: "Books"), skipsExisting: false
            ) { done, total in
                heard.append(done, total)
                if done > 0 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }

        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(heard.steps.contains { $0.done > 0 && $0.done < 200 })
        #expect(!FileManager.default.fileExists(atPath: store.root.appendingPathComponent("Books").path))
        #expect(try Data(contentsOf: store.vaultConfigURL) == vaultBefore)
    }

    @Test func cancellingMidImportLeavesExistingBaseIntact() async throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let base = try store.createBase(named: "Books", config: BaseConfig(fields: [
            FieldDefinition(id: "status", name: "Status", type: .select, options: ["Lu"]),
        ]))
        let keep = base.appendingPathComponent("Keep.md")
        try "Keep me".write(to: keep, atomically: true, encoding: .utf8)
        let baseJSONURL = base.appendingPathComponent(VaultLayout.baseConfigFile)
        let baseJSONBefore = try Data(contentsOf: baseJSONURL)
        let vaultBefore = try Data(contentsOf: store.vaultConfigURL)

        let lines = ["Title,Status,Author"] + (1...200).map { "Book \($0),À lire,Author \($0)" }
        let file = try csv(lines.joined(separator: "\n"))
        let columns = CSVColumn.columns(of: file, for: try store.baseConfig(at: base))
        let heard = Heard()

        let task = Task.detached {
            try CSVImporter.importFile(
                file, columns: columns, into: store, destination: .base(base), skipsExisting: false
            ) { done, total in
                heard.append(done, total)
                if done > 0 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }

        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(heard.steps.contains { $0.done > 0 && $0.done < 200 })
        #expect(try FileManager.default.contentsOfDirectory(atPath: base.path).sorted() == ["Keep.md", "base.json"])
        #expect(try String(contentsOf: keep, encoding: .utf8) == "Keep me")
        #expect(try Data(contentsOf: baseJSONURL) == baseJSONBefore)
        #expect(try Data(contentsOf: store.vaultConfigURL) == vaultBefore)
    }

    @Test func refusesLockedBases() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        let file = try csv("Title\nDune\n")
        let columns = CSVColumn.columns(of: file)

        let plain = try store.createBase(named: "Health")
        let locked = try Locker(store: store, key: VaultKey()).lockBase(at: plain)
        #expect(throws: LockError.locked) {
            try CSVImporter.importFile(
                file, columns: columns, into: store, destination: .base(locked.url), skipsExisting: false)
        }

        let encrypted = try store.createBase(named: "Secret", config: BaseConfig(encrypted: true))
        #expect(throws: LockError.locked) {
            try CSVImporter.importFile(
                file, columns: columns, into: store, destination: .base(encrypted), skipsExisting: false)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: encrypted.path) == [VaultLayout.baseConfigFile])
    }

    // MARK: Scale

    @Test func importsTenThousandRowsIncludingFiveThousandUntitled() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Vault"))
        var lines: [String] = ["Title,Status"]
        lines.reserveCapacity(10_001)
        for index in 1...5_000 {
            lines.append(",Open")
            lines.append("Item \(index),Done")
        }
        let file = try csv(lines.joined(separator: "\n"))
        let columns = CSVColumn.columns(of: file)
        let heard = Heard()

        let report = try CSVImporter.importFile(
            file, columns: columns, into: store, destination: .newBase(name: "Large"), skipsExisting: false
        ) { done, total in
            heard.append(done, total)
        }

        #expect(report == CSVImporter.Report(base: "Large", notes: 10_000, skipped: 0, keptAsText: 0))
        let base = store.root.appendingPathComponent("Large")
        let files = try FileManager.default.contentsOfDirectory(atPath: base.path).filter { $0.hasSuffix(".md") }
        #expect(files.count == 10_000)
        for name in ["Untitled.md", "Untitled 2.md", "Untitled 5000.md", "Item 1.md", "Item 5000.md"] {
            #expect(FileManager.default.fileExists(atPath: base.appendingPathComponent(name).path), "\(name)")
        }
        let steps = heard.steps
        #expect(steps.first?.done == 0)
        #expect(steps.first?.total == 10_000)
        #expect(steps.last?.done == 10_000)
        #expect(steps.last?.total == 10_000)
        #expect(steps.map(\.done) == steps.map(\.done).sorted())
        #expect(steps.count > 2)
    }
}
