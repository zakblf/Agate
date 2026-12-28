import Foundation
import Testing
@testable import VaultKit

struct NoteMergeTests {
    @Test func editsToDifferentLinesAreBothKept() {
        let base = "one\ntwo\nthree\nfour"
        let mine = "one\nTWO\nthree\nfour"
        let theirs = "one\ntwo\nthree\nfour\nfive"
        #expect(NoteMerge.merge(base: base, mine: mine, theirs: theirs) == "one\nTWO\nthree\nfour\nfive")
    }

    @Test func insertionsNextToAChangeKeepTheirOrder() {
        let base = "a\nb\nc"
        #expect(NoteMerge.merge(base: base, mine: "a\nx\nb\nc", theirs: "a\nb\nC") == "a\nx\nb\nC")
        #expect(NoteMerge.merge(base: base, mine: "A\nb\nc", theirs: "a\nb\nc\nd") == "A\nb\nc\nd")
    }

    @Test func theSameLineChangedTwiceDoesNotMerge() {
        #expect(NoteMerge.merge(base: "a\nb", mine: "a\nB", theirs: "a\nbee") == nil)
        #expect(NoteMerge.merge(base: "a", mine: "a\nx", theirs: "a\ny") == nil)
    }

    @Test func theSameEditOnBothSidesIsKeptOnce() {
        #expect(NoteMerge.merge(base: "a\nb", mine: "a\nB", theirs: "a\nB") == "a\nB")
        // The same edit on both sides, plus one of mine further down.
        #expect(NoteMerge.merge(base: "a\nb\nc\nd", mine: "a\nB\nc\nD", theirs: "a\nB\nc\nd") == "a\nB\nc\nD")
    }

    @Test func propertiesMergeByKey() {
        let base = Frontmatter([Property(key: "status", value: .text("Idea")), Property(key: "score", value: .number(1))])
        var mine = base
        mine["status"] = .text("Done")
        var theirs = base
        theirs["score"] = .number(2)
        theirs["due"] = .text("2026-10-08")
        let merged = NoteMerge.merge(base: base, mine: mine, theirs: theirs)
        #expect(merged?["status"] == .text("Done"))
        #expect(merged?["score"] == .number(2))
        #expect(merged?["due"] == .text("2026-10-08"))

        var other = base
        other["status"] = .text("Doing")
        #expect(NoteMerge.merge(base: base, mine: mine, theirs: other) == nil)
    }
}

@MainActor
@Suite struct NoteDocumentTests {
    /// Kept for the whole test: the folder is deleted when it goes away.
    let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
    }

    func makeNote(_ body: String) throws -> (VaultSession, VaultStore, URL) {
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let session = VaultSession(store: store, index: try SearchIndex(url: nil))
        let url = try store.createNote(inBase: store.inboxURL, title: "A")
        var note = try store.readNote(at: url)
        note.body = body
        try store.writeNote(note, at: url)
        return (session, store, url)
    }

    func writeElsewhere(_ body: String, at url: URL, store: VaultStore) throws {
        var note = try store.readNote(at: url)
        note.body = body
        try store.writeNote(note, at: url)
    }

    @Test func aNoteHasOneDocumentWhereverItIsOpen() async throws {
        let (session, _, url) = try makeNote("text")
        let panel = try await session.openDocument(at: url)
        let window = try await session.openDocument(at: url)
        #expect(panel === window)
        #expect(session.document(at: url) === panel)
    }

    @Test func editsAreWrittenOnFlush() async throws {
        let (session, store, url) = try makeNote("text")
        let document = try await session.openDocument(at: url)
        document.text = "edited"
        #expect(document.isDirty)
        document.flush()
        #expect(!document.isDirty)
        #expect(try store.readNote(at: url).body == "edited")
    }

    @Test func aVersionFromElsewhereIsMergedWithEdits() async throws {
        let (session, store, url) = try makeNote("one\ntwo\nthree")
        let document = try await session.openDocument(at: url)
        try writeElsewhere("one\ntwo\nthree\nfrom iCloud", at: url, store: store)
        document.text = "ONE\ntwo\nthree"
        document.flush()
        #expect(try store.readNote(at: url).body == "ONE\ntwo\nthree\nfrom iCloud")
        #expect(document.text == "ONE\ntwo\nthree\nfrom iCloud")
    }

    @Test func aClashingVersionIsKeptAsACopy() async throws {
        let (session, store, url) = try makeNote("one")
        var copies: [URL] = []
        session.onEvent = { if case .keptCopy(let copy) = $0 { copies.append(copy) } }
        let document = try await session.openDocument(at: url)
        try writeElsewhere("theirs", at: url, store: store)
        document.text = "mine"
        document.flush()
        #expect(try store.readNote(at: url).body == "mine")
        let copy = try #require(copies.first)
        #expect(copy.lastPathComponent == "A (Other Version).md")
        #expect(try store.readNote(at: copy).body == "theirs")
    }

    @Test func aVersionFromElsewhereIsShownWhenNothingIsTyped() async throws {
        let (session, store, url) = try makeNote("one")
        let document = try await session.openDocument(at: url)
        try writeElsewhere("two", at: url, store: store)
        await session.reloadOpenDocuments()
        #expect(document.text == "two")
        #expect(!document.isDirty)
    }

    @Test func anEditorIsToldOfChangesMadeElsewhereNotOfItsOwn() async throws {
        let (session, store, url) = try makeNote("one")
        let document = try await session.openDocument(at: url)
        final class Editor { var seen: [String] = [] }
        let panel = Editor(), window = Editor()
        document.watchText(panel) { panel.seen.append($0) }
        document.watchText(window) { window.seen.append($0) }
        document.typed(by: panel) { "one!" }
        #expect(document.text == "one!")
        #expect(document.isDirty)
        #expect(panel.seen.isEmpty)
        #expect(window.seen == ["one!"])
        document.flush()
        try writeElsewhere("two", at: url, store: store)
        await session.reloadOpenDocuments()
        #expect(panel.seen == ["two"])
        #expect(window.seen == ["one!", "two"])
        document.stopWatchingText(window)
        document.text = "three"
        #expect(panel.seen == ["two", "three"])
        #expect(window.seen == ["one!", "two"])
    }

    @Test func textTypedIsReadOnlyWhenNeeded() async throws {
        let (session, store, url) = try makeNote("one")
        let document = try await session.openDocument(at: url)
        final class Editor { var text = "one"; var reads = 0 }
        let editor = Editor()
        document.watchText(editor) { _ in }
        for key in ["a", "b", "c"] {
            editor.text += key
            document.typed(by: editor) { editor.reads += 1; return editor.text }
        }
        #expect(editor.reads == 0)
        #expect(document.isDirty)
        document.flush()
        #expect(editor.reads == 1)
        #expect(try store.readNote(at: url).body == "oneabc")
        // An editor that lets the note go is read first: it may show
        // another note next.
        editor.text += "d"
        document.typed(by: editor) { editor.reads += 1; return editor.text }
        document.stopWatchingText(editor)
        editor.text = "another note"
        #expect(document.text == "oneabcd")
        #expect(editor.reads == 2)
    }

    @Test func aPreloadedNoteOpensAtOnce() async throws {
        let (session, _, url) = try makeNote("ready")
        #expect(session.readyDocument(at: url) == nil)
        session.preload([url])
        for _ in 0..<100 where session.preloaded.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(session.readyDocument(at: url)?.text == "ready")
    }
}
