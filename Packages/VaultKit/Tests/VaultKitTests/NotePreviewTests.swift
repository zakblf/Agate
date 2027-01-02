import Foundation
import SQLite3
import Testing
@testable import VaultKit

@Suite struct NotePreviewTests {
    private typealias Line = NotePreview.Line

    private func lines(_ body: String) -> [Line] { NotePreview.lines(of: NotePreview.make(from: body)) }

    @Test func eachLineSaysWhatItIs() {
        #expect(lines("""
            # Kali **linux**

            Runs in a [container](https://docker.com).
            - [ ] Tomatoes
            - [x] Coffee
            * [X] Soap
            - Plain
            2. Second
            > ## Quoted
            """) == [
                Line(.heading, "Kali linux"), Line(.text, "Runs in a container."), Line(.todo, "Tomatoes"), Line(.done, "Coffee"),
                Line(.done, "Soap"), Line(.bullet, "Plain"), Line(.bullet, "Second"), Line(.text, "Quoted"),
            ])
        #expect(lines("#tag is no title\n-5 degrees") == [Line(.text, "#tag is no title"), Line(.text, "-5 degrees")])
    }

    @Test func codeKeepsItsSpacesAndDiagramsAreLeftOut() {
        #expect(lines("```sh\ndocker run \\\n  -d\n\n```\nAfter") == [Line(.code, "docker run \\"), Line(.code, "  -d"), Line(.text, "After")])
        #expect(lines("```mermaid\ngraph TD\n```\n$$\nx^2\n$$\n```agate-locked\nAAAA\n```").isEmpty)
        #expect(NotePreview.make(from: "![[photo.png]]\n\n---\n").isEmpty)
        #expect(lines("https://www.example.com/a") == [Line(.text, "example.com/a")])
    }

    @Test func aLongNoteIsCut() {
        let preview = NotePreview.make(from: String(repeating: "A line of a long note.\r\n", count: 5000))
        #expect(preview.count < 500)
        #expect(NotePreview.lines(of: preview).count <= 12)
        #expect(NotePreview.make(from: String(repeating: "word ", count: 50_000)).count < 200)
    }

    @Test func aLockedNoteHasNoPreview() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "Diary")
        var note = try store.readNote(at: url)
        note.body = "# Private"
        try store.writeNote(note, at: url)
        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)
        #expect(try index.allItems(in: store).first?.preview == "#Private")

        _ = try Locker(store: store, key: VaultKey()).lockItem(at: url)
        try index.refreshAll(in: store)
        #expect(try index.allItems(in: store).first?.preview == "")
        #expect(try index.refreshAll(in: store) == false)
    }

    /// An index made before previews: its notes keep their rows, and each is
    /// read again once. One that can't be read keeps its words until it can.
    @Test func anOlderIndexReadsItsNotesAgainOnce() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        var urls: [URL] = []
        for title in ["Open", "Shut"] {
            let url = try store.createNote(inBase: store.inboxURL, title: title)
            var note = try store.readNote(at: url)
            note.body = "## \(title) words"
            try store.writeNote(note, at: url)
            urls.append(url)
        }
        let indexURL = folder.url.appendingPathComponent("index.sqlite")
        try SearchIndex(url: indexURL).refreshAll(in: store)
        var db: OpaquePointer?
        #expect(sqlite3_open(indexURL.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, "UPDATE item SET preview = NULL", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: urls[1].path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: urls[1].path) }

        let index = try SearchIndex(url: indexURL)
        #expect(try index.allItems(in: store).allSatisfy { $0.preview == nil && !$0.excerpt.isEmpty })
        #expect(try index.refreshAll(in: store))
        var items = Dictionary(uniqueKeysWithValues: try index.allItems(in: store).map { ($0.title, $0) })
        #expect(items["Open"]?.preview == "#Open words")
        #expect(items["Shut"]?.preview == nil)
        #expect(items["Shut"]?.excerpt == "Shut words")
        #expect(try index.search("shut words", in: store).map(\.title) == ["Shut"])

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: urls[1].path)
        #expect(try index.refreshAll(in: store))
        items = Dictionary(uniqueKeysWithValues: try index.allItems(in: store).map { ($0.title, $0) })
        #expect(items["Shut"]?.preview == "#Shut words")
        #expect(try index.refreshAll(in: store) == false)
    }
}
