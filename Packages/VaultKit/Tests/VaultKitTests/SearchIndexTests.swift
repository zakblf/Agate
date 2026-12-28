import Foundation
import Testing
@testable import VaultKit

@Suite struct SearchIndexTests {
    @Test func refreshListsItemsWithMetadata() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "Malléabilité")
        var note = try store.readNote(at: url)
        note.tags = ["Bitcoin", "Ethereum"]
        note.body = "## Intro\n\nLa malléabilité est la capacité d'un tiers."
        try store.writeNote(note, at: url)

        let index = try SearchIndex(url: nil)
        let items = try index.refresh(base: store.inboxURL, in: store)
        let item = try #require(items.first)
        #expect(items.count == 1)
        #expect(item.title == "Malléabilité")
        #expect(item.tags == ["Bitcoin", "Ethereum"])
        #expect(item.excerpt == "Intro La malléabilité est la capacité d'un tiers.")
        #expect(item.id == "Inbox/Malléabilité.md")
        #expect(item.properties["created"] != nil)
    }

    @Test func notesInNoBaseAreIndexedAndNothingElseAtTheRoot() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        #expect(store.relativePath(of: store.root).isEmpty)
        let idea = try store.createNote(inBase: store.root, title: "Idea")
        try Data("%PDF".utf8).write(to: store.root.appendingPathComponent("Lease.pdf"))
        let index = try SearchIndex(url: nil)
        #expect(try index.refreshAll(in: store))
        #expect(try index.allItems(in: store).map(\.id) == ["Idea.md"])
        #expect(try index.refreshAll(in: store) == false)
        #expect(try index.search("idea", in: store).map(\.title) == ["Idea"])

        // Given a base, it is listed there alone.
        let moved = try store.moveItem(idea, toBase: store.inboxURL).url
        try index.refreshAll(in: store)
        #expect(try index.allItems(in: store).map(\.id) == ["Inbox/Idea.md"])
        #expect(moved.lastPathComponent == "Idea.md")
    }

    @Test func refreshPicksUpChangesAndDeletions() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let index = try SearchIndex(url: nil)
        let a = try store.createNote(inBase: store.inboxURL, title: "A")
        let b = try store.createNote(inBase: store.inboxURL, title: "B")
        #expect(try index.refresh(base: store.inboxURL, in: store).count == 2)

        // Same size and an explicit new date, so only the date tells them apart.
        try "---\ntags: [x]\n---\nNouveau texte".write(to: a, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(10)], ofItemAtPath: a.path)
        try FileManager.default.removeItem(at: b)

        let items = try index.refresh(base: store.inboxURL, in: store)
        #expect(items.map(\.title) == ["A"])
        #expect(items.first?.tags == ["x"])
        #expect(try index.count() == 1)
    }

    @Test func searchIgnoresAccentsAndMatchesPrefixes() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let books = try store.createBase(named: "Reads")
        let dune = try store.createNote(inBase: books, title: "Dune")
        var note = try store.readNote(at: dune)
        note.frontmatter["author"] = .text("Frank Herbert")
        note.body = "La planète des sables."
        try store.writeNote(note, at: dune)
        try store.createNote(inBase: store.inboxURL, title: "Courses")

        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)
        #expect(try index.search("planete", in: store).map(\.title) == ["Dune"])
        #expect(try index.search("herb", in: store).map(\.title) == ["Dune"])
        #expect(try index.search("cour", in: store).map(\.title) == ["Courses"])
        #expect(try index.search("introuvable", in: store).isEmpty)
    }

    @Test func aSavedNoteIsFoundByItsNewTextOnly() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "Voyage")
        try store.createNote(inBase: store.inboxURL, title: "Autre")
        var note = try store.readNote(at: url)
        note.body = "Lisbonne en mai."
        try store.writeNote(note, at: url)
        let index = try SearchIndex(url: folder.url.appendingPathComponent("index.sqlite"))
        try index.refreshAll(in: store)
        #expect(try index.search("lisbonne", in: store).map(\.title) == ["Voyage"])

        note.body = "Porto en juin."
        try store.writeNote(note, at: url)
        try index.refresh(file: url, in: store)
        #expect(try index.search("lisbonne", in: store).isEmpty)
        #expect(try index.search("porto", in: store).map(\.title) == ["Voyage"])

        try FileManager.default.removeItem(at: url)
        try index.refresh(file: url, in: store)
        #expect(try index.search("porto", in: store).isEmpty)
        #expect(try index.count() == 1)

        // Opened again, as at the next launch: nothing is lost.
        let reopened = try SearchIndex(url: folder.url.appendingPathComponent("index.sqlite"))
        #expect(try reopened.count() == 1)
        #expect(try reopened.search("autre", in: store).map(\.title) == ["Autre"])
    }

    @Test func recentListsNewestAcrossBases() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let books = try store.createBase(named: "Reads")
        let old = try store.createNote(inBase: books, title: "Ancienne")
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: old.path)
        try store.createNote(inBase: store.inboxURL, title: "Récente")
        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)
        #expect(try index.recent(limit: 10, in: store).map(\.title) == ["Récente", "Ancienne"])
    }

    @Test func refreshAllDropsDeletedBases() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let books = try store.createBase(named: "Reads")
        try store.createNote(inBase: books, title: "Dune")
        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)
        #expect(try index.count() == 1)

        try store.moveToTrash(books)
        try index.refreshAll(in: store)
        #expect(try index.count() == 0)
    }

    @Test func eachProgramKeepsItsOwnIndex() {
        let root = URL(fileURLWithPath: "/tmp/V")
        let app = SearchIndex.defaultLocation(forVault: root)
        let mcp = SearchIndex.defaultLocation(forVault: root, reader: "mcp")
        #expect(app != mcp)
        #expect(app.deletingLastPathComponent() == mcp.deletingLastPathComponent())
    }

    @Test func indexOnDiskSurvivesReopen() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        try store.createNote(inBase: store.inboxURL, title: "Persistante")
        let dbURL = folder.url.appendingPathComponent("index/test.sqlite")
        do {
            let index = try SearchIndex(url: dbURL)
            try index.refreshAll(in: store)
        }
        let reopened = try SearchIndex(url: dbURL)
        #expect(try reopened.items(inBase: store.inboxURL, store: store).map(\.title) == ["Persistante"])
    }

    @Test func refreshAllSaysWhetherAnyRowChanged() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let index = try SearchIndex(url: nil)
        let note = try store.createNote(inBase: store.inboxURL, title: "A")
        #expect(try index.refreshAll(in: store) == true)
        #expect(try index.refreshAll(in: store) == false)

        try "Un texte bien plus long que la note vide".write(to: note, atomically: true, encoding: .utf8)
        #expect(try index.refreshAll(in: store) == true)
        try FileManager.default.removeItem(at: note)
        #expect(try index.refreshAll(in: store) == true)
        #expect(try index.refreshAll(in: store) == false)
    }
}

@Suite struct IndexReadTests {
    @Test func aNoteIsReadWholeEvenWhenItChangedSinceItWasListed() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        var note = try store.readNote(at: url)
        note.body = "Arrakis"
        try store.writeNote(note, at: url)
        let listed = try #require(store.itemFile(at: url))
        #expect(try store.readNoteForIndex(listed).body == "Arrakis")
        // Written again after the listing, longer: read the careful way.
        note.body = "Arrakis, Caladan and Giedi Prime"
        try store.writeNote(note, at: url)
        #expect(try store.readNoteForIndex(listed).body == "Arrakis, Caladan and Giedi Prime")
    }

    /// The index's properties are read without `Codable`, and must read
    /// as `Codable` would, odd values included.
    @Test func propertiesReadFromTheIndexAsCodableWould() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let frontmatter = Frontmatter([
            Property(key: "title", value: .text("Dune \"1965\" é")),
            Property(key: "rating", value: .number(4.5)),
            Property(key: "pages", value: .number(412)),
            Property(key: "read", value: .bool(true)),
            Property(key: "unread", value: .bool(false)),
            Property(key: "tags", value: .list(["sf", "classic"])),
            Property(key: "empty", value: .list([])),
            Property(key: "none", value: .null),
            Property(key: "nested", value: .raw("a:\n  b: 1")),
            Property(key: "url", value: .text("https://example.com/a?b=1&c=\\d")),
            Property(key: "odd \"key\"", value: .text("tab\there, bell\u{07}, 🦊 and 日本")),
            Property(key: "small", value: .number(-0.000125)),
            Property(key: "big", value: .number(1e21)),
            Property(key: "zero", value: .number(0)),
        ])
        let json = String(decoding: try encoder.encode(frontmatter), as: UTF8.self)
        var bytes = json
        // Read without `Codable`, not through its fallback.
        let direct = bytes.withUTF8 { PropertiesJSON.read($0) }
        #expect(direct == frontmatter)
        #expect(SearchIndex.properties(fromJSON: json) == frontmatter)
        #expect(SearchIndex.properties(fromJSON: #"{"properties":[]}"#) == Frontmatter())
        // Shapes it never writes: as `Codable` reads them.
        for odd in [
            #"{"properties":[{"key":"a","value":{"t":"number","v":true}}]}"#,
            #"{"properties":[{"key":"a","value":{"t":"bool","v":1}}]}"#,
            #"{"properties":[{"key":"a","value":{"t":"text","v":3}}]}"#,
            #"{"properties":[{"key":"a","value":{"t":"what"}}]}"#,
            #"not json"#,
            #"{"properties":[{"key":"a","value":{"t":"text","v":"x"}}],"more":1}"#,
            #"{"properties":[{"key":"a","value":{"t":"list","v":["x",2]}}]}"#,
            #"{"properties":[{"key":"a","value":{"t":"number","v":01}}]}"#,
            #"{"properties":[{"key":"a","value":{"t":"text","v":"\ud83e\udd8a \u00e9"}}]}"#,
            #"{"properties":[{"key":"a","value":{"t":"text","v":"\ud83e"}}]}"#,
        ] {
            let codable = (try? JSONDecoder().decode(Frontmatter.self, from: Data(odd.utf8))) ?? Frontmatter()
            #expect(SearchIndex.properties(fromJSON: odd) == codable, "\(odd)")
        }
    }
}
