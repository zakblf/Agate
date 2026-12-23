import Foundation
import Testing
@testable import VaultKit

@MainActor
// Serialized: some tests change the delays of NoteDocument, which all share.
@Suite(.serialized) struct VaultSessionTests {
    /// Kept for the whole test: the folder is deleted when it goes away.
    let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
    }

    func makeSession() throws -> (VaultSession, VaultStore) {
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        return (VaultSession(store: store, index: try SearchIndex(url: nil)), store)
    }

    func inbox(_ store: VaultStore) throws -> SidebarNode {
        try #require(try store.sidebar().first { $0.name == "Inbox" })
    }

    func keyring(_ unlocked: Unlocked...) -> Keyring {
        var keyring = Keyring()
        for item in unlocked { keyring.insert(item.key, for: item.id) }
        return keyring
    }

    @Test func linkTitlesComeFromMemoryThoseStartingWithTheTextFirst() async throws {
        let (session, store) = try makeSession()
        let base = try inbox(store)
        for title in ["Dune", "Children of Dune", "Neuromancer"] {
            try store.createNote(inBase: base.url, title: title)
        }
        await session.refresh(base)
        #expect(session.titles(matching: "dune") == ["Dune", "Children of Dune"])
        #expect(session.titles(matching: "zzz").isEmpty)
    }

    @Test func notesInNoBaseAreKeptAndFollowed() async throws {
        let (session, store) = try makeSession()
        let base = try inbox(store)
        try store.createNote(inBase: store.root, title: "Idea")
        await session.start(bases: [base])
        #expect(session.content(of: "").items.map(\.id) == ["Idea.md"])
        #expect(session.recent.map(\.id) == ["Idea.md"])

        let url = try store.createNote(inBase: store.root, title: "Other")
        await session.refresh(file: url)
        #expect(Set(session.content(of: "").items.map(\.title)) == ["Idea", "Other"])
        let moved = try store.moveItem(url, toBase: base.url).url
        await session.refresh(file: url)
        await session.refresh(file: moved)
        #expect(session.content(of: "").items.map(\.title) == ["Idea"])
        #expect(session.content(of: base.id).items.map(\.id) == ["Inbox/Other.md"])
    }

    @Test func aFileAsTheAppWroteItIsNotReadAgain() async throws {
        let (session, store) = try makeSession()
        let base = try inbox(store)
        let url = try store.createNote(inBase: base.url, title: "Dune")
        await session.refresh(base)
        let item = try #require(session.content(of: base.id).items.first)
        try await session.setValue(.text("read"), field: "status", of: item)
        #expect(await session.refreshIfChanged(file: url) == false)

        // A change from elsewhere is read, in the open note too.
        let document = try await session.openDocument(at: url)
        var note = try store.readNote(at: url)
        note.body = "From the Mac, longer than before"
        try store.writeNote(note, at: url)
        #expect(await session.refreshIfChanged(file: url))
        #expect(document.text == note.body)
        #expect(await session.refreshIfChanged(file: url) == false)

        try FileIO.remove(url)
        #expect(await session.refreshIfChanged(file: url))
        #expect(session.content(of: base.id).items.isEmpty)
    }

    @Test func aNewNoteShowsFromItsFileAlone() async throws {
        let (session, store) = try makeSession()
        let base = try inbox(store)
        try store.createNote(inBase: base.url, title: "Dune")
        await session.refresh(base)
        let url = try store.createNote(inBase: base.url, title: "Hyperion")
        await session.refresh(file: url)
        #expect(Set(session.content(of: base.id).items.map(\.title)) == ["Dune", "Hyperion"])
    }

    @Test func aLockedNoteClosedAsItsKeyLocksIsNotKeptReady() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: try inbox(store).url, title: "Diary")
        let unlocked = try Locker(store: store, key: VaultKey()).lockItem(at: url)
        session.setKeyring(keyring(unlocked))
        let document = try await session.openDocument(at: url)
        #expect(document.lockID == unlocked.id)
        #expect(!document.isSealed)

        // The note's screen closes after the key is gone.
        session.setKeyring(Keyring())
        session.keepReady(document)
        #expect(session.preloaded.isEmpty)
    }

    @Test func aLockedNoteShowsItsTextOnlyWithItsKey() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: try inbox(store).url, title: "Diary", properties: [Property(key: "mood", value: .text("calm"))])
        var note = try store.readNote(at: url)
        note.body = "Private thoughts"
        try store.writeNote(note, at: url)
        let unlocked = try Locker(store: store, key: VaultKey()).lockItem(at: url)

        let closed = try await session.openDocument(at: url)
        #expect(closed.isSealed)
        #expect(closed.title == "Diary")
        #expect(closed.note.frontmatter["mood"] == .text("calm"))
        #expect(!closed.text.contains("Private"))
        // Its properties still change, its text stays sealed.
        closed.setProperty("mood", .text("happy"))
        closed.text = "Overwritten"
        closed.flush()
        #expect(try store.readNote(at: url).lockedBody != nil)
        #expect(try store.readNote(at: url).frontmatter["mood"] == .text("happy"))

        session.setKeyring(keyring(unlocked))
        await session.reloadOpenDocuments()
        #expect(!closed.isSealed)
        #expect(closed.text == "Private thoughts")

        // Edits are sealed again on disk.
        closed.text = "Private thoughts, edited"
        closed.flush()
        let raw = try String(contentsOf: url, encoding: .utf8)
        #expect(!raw.contains("Private"))
        #expect(raw.contains("happy"))
        #expect(try store.readNote(at: url).opened(with: keyring(unlocked))?.body == "Private thoughts, edited")
    }

    @Test func clearTextIsNeverWrittenOverASealedOne() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: try inbox(store).url, title: "Diary")
        let document = try await session.openDocument(at: url)
        // Locked while open, before the editor knows.
        let unlocked = try Locker(store: store, key: VaultKey()).lockItem(at: url)
        document.text = "Typed after the lock"
        document.flush()
        #expect(document.isDirty)
        #expect(try store.readNote(at: url).lockedBody != nil)

        // With its key, the edit goes out sealed.
        session.setKeyring(keyring(unlocked))
        document.flush()
        #expect(!(try String(contentsOf: url, encoding: .utf8)).contains("Typed"))
        #expect(try store.readNote(at: url).opened(with: keyring(unlocked))?.body == "Typed after the lock")
    }

    @Test func unlockingOneNoteLeavesTheOthersLocked() throws {
        let (_, store) = try makeSession()
        let vault = VaultKey()
        let first = try store.createNote(inBase: store.inboxURL, title: "First")
        let second = try store.createNote(inBase: store.inboxURL, title: "Second")
        let one = try Locker(store: store, key: vault).lockItem(at: first)
        _ = try Locker(store: store, key: vault).lockItem(at: second)

        let keys = keyring(one)
        #expect(try store.readNote(at: first).opened(with: keys) != nil)
        #expect(try store.readNote(at: second).opened(with: keys) == nil)
    }

    @Test func startFillsEveryBaseFromTheDisk() async throws {
        let (session, store) = try makeSession()
        try store.createNote(inBase: store.inboxURL, title: "A")
        try store.createNote(inBase: store.inboxURL, title: "B")
        let base = try inbox(store)

        await session.start(bases: [base])

        let content = session.content(of: base.id)
        #expect(content.isLoaded)
        #expect(Set(content.items.map(\.title)) == ["A", "B"])
        #expect(!session.isIndexing)
        #expect(session.recent.count == 2)
    }

    /// Reads what changed on disk while the row of another note changes on
    /// screen: both show in the end, and not only once a file changes again.
    @Test(arguments: ["base", "file", "vault"])
    func aNoteReadWhileAnotherChangesOnScreenIsNotForgotten(reading: String) async throws {
        let (session, store) = try makeSession()
        let base = try inbox(store)
        let dune = try store.createNote(inBase: base.url, title: "Dune")
        try store.createNote(inBase: base.url, title: "Hyperion")
        await session.start(bases: [base])
        let content = session.content(of: base.id)
        let other = try #require(content.items.first { $0.title == "Hyperion" })

        var note = try store.readNote(at: dune)
        note.frontmatter["rating"] = .number(5)
        try store.writeNote(note, at: dune)
        let task = Task {
            switch reading {
            case "base": await session.refresh(base)
            case "file": await session.refresh(file: dune)
            default: await session.refreshAll(bases: [base])
            }
        }
        // The read starts, then a note is patched before it ends.
        for _ in 0..<5 { await Task.yield() }
        content.replace(other)
        await task.value
        #expect(content.items.first { $0.title == "Dune" }?.properties["rating"] == .number(5))
        #expect(content.items.count == 2)
    }

    @Test func aNoteReadWhileTheKeysChangeIsNotForgotten() async throws {
        let (session, store) = try makeSession()
        let base = try inbox(store)
        let dune = try store.createNote(inBase: base.url, title: "Dune")
        let diary = try store.createNote(inBase: base.url, title: "Diary")
        let unlocked = try Locker(store: store, key: VaultKey()).lockItem(at: diary)
        await session.start(bases: [base])

        var note = try store.readNote(at: dune)
        note.frontmatter["rating"] = .number(5)
        try store.writeNote(note, at: dune)
        let task = Task { await session.refreshAll(bases: [base]) }
        for _ in 0..<5 { await Task.yield() }
        session.setKeyring(keyring(unlocked))
        await task.value
        let items = session.content(of: base.id).items
        #expect(items.first { $0.title == "Dune" }?.properties["rating"] == .number(5))
        #expect(items.first { $0.title != "Dune" }?.isUnlocked == true)
    }

    @Test func aSavedNoteIsPatchedAlone() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: store.inboxURL, title: "A")
        try store.createNote(inBase: store.inboxURL, title: "B")
        let base = try inbox(store)
        await session.start(bases: [base])

        var note = try store.readNote(at: url)
        note.frontmatter["status"] = .text("Done")
        try store.writeNote(note, at: url)
        await session.refresh(file: url)

        let item = try #require(session.content(of: base.id).items.first { $0.title == "A" })
        #expect(item.properties["status"] == .text("Done"))
        #expect(session.content(of: base.id).items.count == 2)

        try FileManager.default.removeItem(at: url)
        await session.refresh(file: url)
        #expect(session.content(of: base.id).items.map(\.title) == ["B"])
    }

    @Test func typingWithoutAPauseIsWrittenAsItGoes() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let saved = NoteDocument.longestSaveDelay
        NoteDocument.longestSaveDelay = .milliseconds(200)
        defer { NoteDocument.longestSaveDelay = saved }
        let document = try await session.openDocument(at: url)
        var isWritten = false
        for _ in 0..<200 where !isWritten {
            document.text += "a"
            try await Task.sleep(for: .milliseconds(20))
            isWritten = try store.readNote(at: url).body.contains("a")
        }
        #expect(isWritten)
    }

    @Test func aWriteThatFailedIsTriedAgainWithoutAnotherKey() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        var failures = 0
        session.onEvent = { if case .failed = $0 { failures += 1 } }
        let saved = NoteDocument.retryDelay
        NoteDocument.retryDelay = .milliseconds(50)
        defer { NoteDocument.retryDelay = saved }
        let document = try await session.openDocument(at: url)
        // The folder refuses the write, as a full disk or iCloud would.
        let folder = url.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        document.text = "Typed while the disk refused it"
        document.save()
        for _ in 0..<100 where failures == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(failures == 1)
        // Counted, not read from isDirty: a try already on its way clears
        // it until it fails again.
        #expect(document.failedWrites >= 1)
        // A few more tries fail, and say so once only.
        try await Task.sleep(for: .milliseconds(300))
        #expect(failures == 1)

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        for _ in 0..<200 where try store.readNote(at: url).body != "Typed while the disk refused it" {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try store.readNote(at: url).body == "Typed while the disk refused it")
        #expect(!document.isDirty)
    }

    @Test func aNoteClosedWhileItsWriteFailsIsStillSaved() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let saved = NoteDocument.retryDelay
        NoteDocument.retryDelay = .milliseconds(50)
        defer { NoteDocument.retryDelay = saved }
        let folder = url.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        var document: NoteDocument? = try await session.openDocument(at: url)
        document?.text = "Typed, then the note closed"
        #expect(await session.saveDocuments() == false)
        // The view lets go of it, as closing the note does.
        document = nil
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        for _ in 0..<200 where try store.readNote(at: url).body != "Typed, then the note closed" {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try store.readNote(at: url).body == "Typed, then the note closed")
    }

    @Test func aNoteTypedInWhileItsFileMovesIsWrittenWhereItMoved() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let document = try await session.openDocument(at: url)
        document.text = "Typed before the rename"
        var renamed: URL?
        let moving = Task {
            try await session.moveFiles({
                Thread.sleep(forTimeInterval: 0.2)
                return try store.renameNote(at: url, to: "Dune Messiah", rewritingLinks: false)
            }) { new in
                renamed = new
                session.moveDocument(from: url, to: new, title: store.title(of: new))
            }
        }
        // Typed while the file moves, and saved at once: held until the
        // note knows where it is.
        while session.filesMoving == 0 { await Task.yield() }
        try await Task.sleep(for: .milliseconds(50))
        document.text = "Typed before the rename, and during it"
        document.save()
        let new = try await moving.value
        #expect(renamed == new)
        #expect(await session.saveDocuments())
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try store.readNote(at: new).body == "Typed before the rename, and during it")
        #expect(document.url == new)
    }

    @Test func notesAreWrittenAgainWhenAMoveFails() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let document = try await session.openDocument(at: url)
        struct Refused: Error {}
        await #expect(throws: Refused.self) {
            try await session.moveFiles({ () throws -> Int in throw Refused() })
        }
        document.text = "Written after a failed move"
        #expect(await session.saveDocuments())
        #expect(try store.readNote(at: url).body == "Written after a failed move")
    }

    @Test func aSaveLandsBeforeTheWritesQueuedAfterIt() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let document = try await session.openDocument(at: url)
        document.text = "Saved first"
        document.save()
        let read = try await VaultSession.queuedWrite { try store.readNote(at: url).body }
        #expect(read == "Saved first")
    }

    @Test func savingEveryNoteWaitsUntilTheyAreOnDisk() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let document = try await session.openDocument(at: url)
        document.text = "On disk once saved"
        #expect(session.hasUnsavedChanges)
        #expect(await session.saveDocuments())
        #expect(try store.readNote(at: url).body == "On disk once saved")
        #expect(!session.hasUnsavedChanges)

        // A folder that refuses the write: told, and still unsaved.
        let saved = NoteDocument.retryDelay
        NoteDocument.retryDelay = .seconds(60)
        defer { NoteDocument.retryDelay = saved }
        let folder = url.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        document.text = "Refused"
        #expect(await session.saveDocuments() == false)
        #expect(session.hasUnsavedChanges)
    }

    @Test func aValueSetFromAViewKeepsWhatIsTypedInTheOpenNote() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let base = try inbox(store)
        await session.start(bases: [base])
        let document = try await session.openDocument(at: url)
        document.text = "Typed just now"

        let item = try #require(session.content(of: base.id).items.first)
        try await session.setValue(.text("Done"), field: "status", of: item)

        #expect(session.content(of: base.id).items.first?.properties["status"] == .text("Done"))
        let note = try store.readNote(at: url)
        #expect(note.frontmatter["status"] == .text("Done"))
        #expect(note.body == "Typed just now")
    }

    @Test func tagsAndBuiltInFieldsFromAView() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let base = try inbox(store)
        await session.start(bases: [base])
        let item = try #require(session.content(of: base.id).items.first)

        try await session.setValue(.list(["sf"]), field: "tags", of: item)
        #expect(try store.readNote(at: url).tags == ["sf"])
        #expect(session.content(of: base.id).items.first?.tags == ["sf"])

        // Title, creation and modification are the file's own.
        try await session.setValue(.text("Other"), field: "title", of: item)
        #expect(try store.readNote(at: url).frontmatter["title"] == nil)
    }

    @Test func aValueOfANoteInALockedBaseStaysSealed() async throws {
        let (session, store) = try makeSession()
        let health = try store.createBase(named: "Health")
        try store.createNote(inBase: health, title: "Blood test")
        let unlocked = try Locker(store: store, key: VaultKey()).lockBase(at: health)
        var node = try #require(try store.sidebar().first { $0.kind == .lockedBase })
        node.config = try Locker(store: store, key: unlocked.key).header(ofLockedBase: node.url).config
        session.setKeyring(keyring(unlocked))
        await session.refresh(node)
        let item = try #require(session.content(of: node.id).items.first)

        try await session.setValue(.text("Normal"), field: "result", of: item)

        let (_, note) = try Locker(store: store, key: unlocked.key).readNote(at: item.url)
        #expect(note.frontmatter["result"] == .text("Normal"))
        let raw = try String(contentsOf: item.url, encoding: .isoLatin1)
        #expect(!raw.contains("Normal"))
    }

    @Test func aLockedBaseIsDecryptedOnceAndForgottenWhenItLocks() async throws {
        let (session, store) = try makeSession()
        let health = try store.createBase(named: "Health")
        try store.createNote(inBase: health, title: "Blood test")
        let unlocked = try Locker(store: store, key: VaultKey()).lockBase(at: health)
        // Its settings are known once its header is decrypted, as the apps do.
        var base = try #require(try store.sidebar().first { $0.kind == .lockedBase })
        #expect(base.name == "Health")
        base.config = try Locker(store: store, key: unlocked.key).header(ofLockedBase: base.url).config
        session.setKeyring(keyring(unlocked))

        await session.refresh(base)
        #expect(session.content(of: base.id).items.map(\.title) == ["Blood test"])
        #expect(session.content(of: base.id).items.allSatisfy { $0.lockID == unlocked.id && $0.isUnlocked })
        #expect(session.lockedItems.count == 1)

        // Checked again with nothing changed: the same item, from memory.
        await session.refresh(base)
        #expect(session.content(of: base.id).items.map(\.title) == ["Blood test"])

        session.setKeyring(Keyring())
        #expect(session.lockedItems.count == 0)
        #expect(session.content(of: base.id).items.isEmpty)
    }

    @Test func aPassStillRunningWhenABaseLocksKeepsNothing() throws {
        let (session, store) = try makeSession()
        let health = try store.createBase(named: "Health")
        try store.createNote(inBase: health, title: "Blood test")
        let unlocked = try Locker(store: store, key: VaultKey()).lockBase(at: health)
        let lockedBase = try #require(try store.sidebar().first { $0.kind == .lockedBase })
        let file = try #require(try store.itemFiles(inBase: lockedBase.url).first)
        session.setKeyring(keyring(unlocked))
        session.setKeyring(Keyring())

        // A pass that captured the key before the base locked.
        _ = try session.lockedItems.item(for: file, locker: Locker(store: store, key: unlocked.key))
        #expect(session.lockedItems.count == 0)
    }

    @Test func viewsAreComputedOncePerChange() async throws {
        let (session, store) = try makeSession()
        try store.createNote(inBase: store.inboxURL, title: "A", properties: [Property(key: "status", value: .text("Doing"))])
        try store.createNote(inBase: store.inboxURL, title: "B", properties: [Property(key: "status", value: .text("Done"))])
        let base = try inbox(store)
        await session.start(bases: [base])
        let content = session.content(of: base.id)
        let view = ViewConfig(id: "v", name: "V", type: .table, filter: [FilterRule(field: "status", op: .is, value: "Done")])

        #expect(content.visibleItems(view, config: nil).map(\.title) == ["B"])
        #expect(content.groups(view, by: "status", config: nil).map(\.value) == ["Done"])

        // A new setting of the base starts over.
        let config = BaseConfig(fields: [FieldDefinition(id: "status", name: "Status", type: .select, options: ["Doing", "Done"])])
        #expect(content.groups(view, by: "status", config: config).map(\.value) == ["Doing", "Done", nil])
    }

    @Test func trimmingMemoryLetsGoOfNotesKeptReady() async throws {
        let (session, store) = try makeSession()
        let url = try store.createNote(inBase: try inbox(store).url, title: "Dune")
        let document = try await session.openDocument(at: url)
        session.keepReady(document)
        #expect(session.preloaded[url.path] != nil)

        session.trimMemory()
        #expect(session.preloaded.isEmpty)
        #expect(session.preloadOrder.isEmpty)
    }

    @Test func aRenamedNoteKeepsItsRowAtOnce() async throws {
        let (session, store) = try makeSession()
        let base = try inbox(store)
        let first = try store.createNote(inBase: base.url, title: "First")
        try store.createNote(inBase: base.url, title: "Second")
        await session.refresh(base)
        let content = session.content(of: base.id)
        let item = try #require(content.items.first { $0.id == store.relativePath(of: first) })
        let position = try #require(content.items.firstIndex(of: item))

        let url = try store.renameNote(at: first, to: "Renamed", rewritingLinks: false)
        session.moveItem(item, to: url, title: "Renamed")
        #expect(content.items[position].id == store.relativePath(of: url))
        #expect(content.items[position].title == "Renamed")
        #expect(content.items.count == 2)
    }

    @Test func aRenamedBaseKeepsItsNotesAndItsOpenNote() async throws {
        let (session, store) = try makeSession()
        let base = try inbox(store)
        let note = try store.createNote(inBase: base.url, title: "Kept")
        await session.refresh(base)
        let document = try await session.openDocument(at: note)

        let url = try store.renameFolder(base.url, to: "Renamed")
        let id = store.relativePath(of: url)
        session.moveBase(from: base.id, to: id)
        let content = session.content(of: id)
        #expect(content.isLoaded)
        #expect(content.items.map(\.title) == ["Kept"])
        #expect(content.items.first?.id == store.relativePath(of: url.appendingPathComponent(note.lastPathComponent)))
        #expect(store.relativePath(of: document.url) == store.relativePath(of: url.appendingPathComponent(note.lastPathComponent)))
        #expect(session.document(at: document.url) === document)

        // Edits go to the note where it now is.
        document.text = "edited"
        document.flush()
        #expect(try store.readNote(at: document.url).body.contains("edited"))
    }
}
