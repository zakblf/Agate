import Foundation
import Testing
import Yams
@testable import VaultKit

// Defects that reviews of the code found in what one operation leaves for
// the next: renames and links, moves and images, locks and properties.
// Each is fixed; its test keeps it from coming back.
@Suite(.serialized) struct RegressionTests {
    @Test func renameRewritesLinksWrittenInAnotherCase() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let dune = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let ref = try store.createNote(inBase: store.inboxURL, title: "Ref")
        try store.writeNote(Note(body: "See [[dune]]"), at: ref)
        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)
        #expect(try index.item(titled: "dune", in: store)?.url == dune) // the link resolves to Dune
        try store.renameNote(at: dune, to: "Arrakis")
        #expect(try store.readNote(at: ref).body == "See [[Arrakis]]")
    }

    @Test func lockThenUnlockAPDFKeepsItsProperties() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let pdf = store.inboxURL.appendingPathComponent("Lease.pdf")
        try Data("%PDF-test".utf8).write(to: pdf)
        try store.updateProperties(at: pdf) { $0.tags = ["housing"] }
        let locked = try Locker(store: store, key: VaultKey()).lockItem(at: pdf)
        let restored = try Locker(store: store, key: locked.key).unlockItem(at: locked.url)
        #expect(try store.baseConfig(at: store.inboxURL).files[restored.lastPathComponent]?.tags == ["housing"])
    }

    @Test func movingALockedPDFKeepsItsProperties() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let other = try store.createBase(named: "Other")
        let pdf = store.inboxURL.appendingPathComponent("Lease.pdf")
        try Data("%PDF-test".utf8).write(to: pdf)
        try store.updateProperties(at: pdf) { $0.tags = ["housing"] }
        let locked = try Locker(store: store, key: VaultKey()).lockItem(at: pdf)
        let moved = try store.move(locked.url, toBase: other)
        #expect(try store.baseConfig(at: other).files[moved.lastPathComponent]?.tags == ["housing"])
    }

    @Test func lockingThenUnlockingABaseKeepsALockedPDFsProperties() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Docs")
        let pdf = base.appendingPathComponent("Lease.pdf")
        try Data("%PDF-test".utf8).write(to: pdf)
        try store.updateProperties(at: pdf) { $0.tags = ["housing"] }
        let vaultKey = VaultKey()
        _ = try Locker(store: store, key: vaultKey).lockItem(at: pdf)
        let lockedBase = try Locker(store: store, key: vaultKey).lockBase(at: base)
        let back = try Locker(store: store, key: lockedBase.key).unlockBase(at: lockedBase.url)
        let files = try store.baseConfig(at: back).files
        #expect(files["Lease.pdf"]?.tags == ["housing"])
    }

    @Test func editingAPropertyOfANoteWithBrokenYAMLDoesNotDuplicateTheHeader() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = store.inboxURL.appendingPathComponent("A.md")
        try FileIO.write("---\ntitle: [broken\n---\nbody", to: url)
        // The change is refused, and says why, rather than add a second header.
        #expect(throws: VaultError.brokenProperties("A")) {
            try store.updateProperties(at: url) { $0["status"] = .text("Done") }
        }
        let text = try FileIO.readString(url)
        #expect(text == "---\ntitle: [broken\n---\nbody")
    }

    @Test func renameDoesNotRewriteLinksInsideCode() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let dune = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let ref = try store.createNote(inBase: store.inboxURL, title: "Ref")
        try store.writeNote(Note(body: "`[[Dune]]` is the syntax"), at: ref)
        try store.renameNote(at: dune, to: "Arrakis")
        #expect(try store.readNote(at: ref).body == "`[[Dune]]` is the syntax")
    }

    @Test func backlinksIgnoreCase() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        _ = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let ref = try store.createNote(inBase: store.inboxURL, title: "Ref")
        try store.writeNote(Note(body: "See [[dune]]"), at: ref)
        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)
        #expect(try index.backlinks(to: "Dune", in: store).map(\.url) == [ref])
    }

    @Test func mergeKeepsBothEditsToAdjacentLines() {
        let base = Note(body: "a\nb\nc")
        let mine = Note(body: "A\nb\nc")
        let theirs = Note(body: "a\nB\nc")
        #expect(NoteMerge.merge(base: base, mine: mine, theirs: theirs)?.body == "A\nB\nc")
    }

    @Test func writingANoteDeletedElsewhereRecreatesIt() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "A")
        let base = try store.readNote(at: url)
        try FileManager.default.removeItem(at: url)
        var mine = base; mine.body = "typed"
        _ = try VaultSession.write(mine, over: base, title: "A", at: url, store: store, keyring: Keyring())
        // Documents the behaviour: a note deleted on another device comes back if it was open with edits.
        #expect(FileIO.exists(url))
    }

    @Test func missingFirstAttachmentDoesNotRetargetItToTheSecond() throws {
        let folder = try TemporaryFolder()
        let source = folder.url.appendingPathComponent("Source")
        try FileIO.createDirectory(source)
        try FileIO.write(Data("![](missing.png)\n![](real.png)\n".utf8), to: source.appendingPathComponent("A.md"))
        try FileIO.write(Data("real image".utf8), to: source.appendingPathComponent("real.png"))
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("V"))
        _ = try VaultConverter.convert(source, into: store)
        let note = try store.readNote(at: store.root.appendingPathComponent("Notes/A.md"))
        #expect(note.body == "![](missing.png)\n![](.assets/real.png)\n")
    }

    @Test func importingUnicodeWikiTargetsKeepsTheirAlias() {
        let result = VaultConverter.Inline.rewrite("[[Folder/📚|alias]]") { _ in nil }
        #expect(result.text == "[[📚|alias]]")
    }

    @Test func unrelatedPropertyEditPreservesNumericYAMLLists() throws {
        var note = NoteCodec.decode("---\nvalues: [1, 2]\ntags: [2024, work]\n---\nbody")
        note.frontmatter["status"] = .text("Done")
        let encoded = try NoteCodec.encode(note)
        let yaml = try #require(NoteCodec.splitFrontmatter(encoded)?.yaml)
        let parsed = try #require(try Yams.load(yaml: yaml) as? [String: Any])
        let values = try #require(parsed["values"] as? [Any])
        #expect(values[0] is Int)
        // Tags stay a list the app reads.
        #expect(note.tags == ["2024", "work"])
    }

    @Test func invalidDatesAreRejected() {
        #expect(DateParsing.parse("2026-02-31") == nil)
        #expect(DateParsing.parse("2026-11-07T12:00:00+99:99") == nil)
    }

    @Test func lockingTwoNotesKeepsTheirSharedImageAvailable() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let assets = store.inboxURL.appendingPathComponent(".assets")
        try FileIO.createDirectory(assets)
        let image = assets.appendingPathComponent("shared.png")
        try FileIO.write(Data("shared image".utf8), to: image)
        let a = try store.createNote(inBase: store.inboxURL, title: "A")
        let b = try store.createNote(inBase: store.inboxURL, title: "B")
        for url in [a, b] { try store.writeNote(Note(body: "![](.assets/shared.png)"), at: url) }
        let locker = Locker(store: store, key: VaultKey())
        let lockedA = try locker.lockItem(at: a)
        _ = try locker.lockItem(at: b)
        try Locker(store: store, key: lockedA.key).unlockNote(at: a)
        #expect(FileIO.exists(image))
    }

    @MainActor @Test func deletingANoteWithAnAlreadyQueuedSaveDoesNotResurrectIt() async throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "A")
        let session = VaultSession(store: store, index: try SearchIndex(url: nil))
        let document = try await session.openDocument(at: url)
        // The write queue is busy a moment: the save waits behind it, and
        // flush must wait for it rather than return at once.
        let gate = DispatchSemaphore(value: 0)
        VaultSession.writer.async { _ = gate.wait(timeout: .now() + 3) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { gate.signal() }
        document.text = "latest edit"
        document.save()
        document.flush()
        let trashed = try store.setAside(url)
        _ = await session.saveDocuments()
        #expect(FileIO.exists(url) == false)
        let trashedBody = try store.readNote(at: trashed).body
        #expect(trashedBody == "latest edit")
    }

    @Test func newNotesSatisfyAllMultiSelectEqualityFilters() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let config = BaseConfig(fields: [FieldDefinition(id: "tags", name: "Tags", type: .multiSelect)])
        let view = ViewConfig(id: "v", name: "V", type: .list, filter: [
            FilterRule(field: "tags", op: .is, value: "a"),
            FilterRule(field: "tags", op: .is, value: "b")
        ])
        let url = try store.createNote(inBase: store.inboxURL, title: "A", properties: ViewEngine.newItemProperties(for: view, config: config))
        let tags = try store.readNote(at: url).tags
        #expect(Set(tags) == Set(["a", "b"]))
    }

    @Test func markdownExtensionPropertiesAreWrittenToTheNote() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = store.inboxURL.appendingPathComponent("A.markdown")
        try store.writeNote(Note(body: "body"), at: url)
        try store.updateProperties(at: url) { $0["status"] = .text("Done") }
        let actual = try store.readNote(at: url).frontmatter["status"]
        #expect(actual == .text("Done"))
    }
}

@Suite struct MoveAndLockRegressionTests {
    @Test func movingANotePreservesItsImageWhenNamesCollide() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let target = try store.createBase(named: "Other")
        let path = ".assets/photo.png"
        for base in [store.inboxURL, target] {
            try FileManager.default.createDirectory(at: base.appendingPathComponent(".assets"), withIntermediateDirectories: true)
        }
        let original = Data("original image".utf8)
        try original.write(to: store.inboxURL.appendingPathComponent(path))
        try Data("unrelated image".utf8).write(to: target.appendingPathComponent(path))
        let note = try store.createNote(inBase: store.inboxURL, title: "Photo", properties: [Property(key: "cover", value: .text(path))])
        try store.writeNote(Note(frontmatter: try store.readNote(at: note).frontmatter, body: "![](\(path))"), at: note)
        let moved = try store.move(note, toBase: target)
        let saved = try store.readNote(at: moved)
        let cover = try #require(saved.frontmatter["cover"]?.textValue)
        let resolved = try #require(ImageSource.resolve(cover, base: target, vault: store.root, byName: ["photo.png": store.inboxURL.appendingPathComponent(path)]))
        let actual = String(decoding: try Data(contentsOf: resolved), as: UTF8.self)
        #expect(actual == "original image")
    }

    @Test func movingANoteCopiesAnImageAnotherNoteStillShows() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let target = try store.createBase(named: "Other")
        let assets = store.inboxURL.appendingPathComponent(".assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try Data("shared".utf8).write(to: assets.appendingPathComponent("shared.png"))
        try Data("own".utf8).write(to: assets.appendingPathComponent("own.png"))
        let moving = try store.createNote(inBase: store.inboxURL, title: "Moving")
        let staying = try store.createNote(inBase: store.inboxURL, title: "Staying")
        try store.writeNote(Note(body: "![](.assets/shared.png) ![](.assets/own.png)"), at: moving)
        try store.writeNote(Note(body: "![](.assets/shared.png)"), at: staying)
        let moved = try store.move(moving, toBase: target)
        #expect(try store.readNote(at: moved).body == "![](.assets/shared.png) ![](.assets/own.png)")
        let carried = target.appendingPathComponent(".assets")
        #expect(FileIO.exists(carried.appendingPathComponent("shared.png")))
        #expect(FileIO.exists(carried.appendingPathComponent("own.png")))
        // The other note still shows the shared one; nothing shows the moved one there.
        #expect(FileIO.exists(assets.appendingPathComponent("shared.png")))
        #expect(!FileIO.exists(assets.appendingPathComponent("own.png")))
    }

    @Test func aNoteConflictCopyIsNamedAfterTheNote() {
        let url = URL(fileURLWithPath: "/tmp/V/Inbox/Dune.md")
        let copy = VaultSync.conflictCopyURL(for: url, device: "iPhone", day: "2026-11-07")
        #expect(copy.lastPathComponent == "Dune (conflict iPhone 2026-11-07).md")
    }

    @Test func renamingANoteDoesNotRetargetLinksToItsHomonym() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let other = try store.createBase(named: "Other")
        let first = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let second = try store.createNote(inBase: other, title: "Dune")
        let reference = try store.createNote(inBase: other, title: "Reference")
        try store.writeNote(Note(body: "See [[Dune]]"), at: reference)
        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)
        #expect(try index.item(titled: "Dune", preferredBase: "Other", in: store)?.url == second)
        try store.renameNote(at: first, to: "Dune Messiah")
        let actual = try store.readNote(at: reference).body
        #expect(actual == "See [[Dune]]")
    }

    @Test func lockingAPDFKeepsItsPropertiesVisibleInTheIndex() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let pdf = store.inboxURL.appendingPathComponent("Lease.pdf")
        try Data("%PDF-test".utf8).write(to: pdf)
        try store.updateProperties(at: pdf) { $0.tags = ["housing"] }
        let locked = try Locker(store: store, key: VaultKey()).lockItem(at: pdf)
        #expect(try store.baseConfig(at: store.inboxURL).files[locked.url.lastPathComponent]?.tags == ["housing"])
        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)
        let item = try #require(try index.item(path: store.relativePath(of: locked.url), in: store))
        #expect(item.tags == ["housing"])
    }

    @Test func renamingAndUnlockingAPDFPreservesItsProperties() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let pdf = store.inboxURL.appendingPathComponent("Lease.pdf")
        try Data("%PDF-test".utf8).write(to: pdf)
        try store.updateProperties(at: pdf) { $0.tags = ["housing"] }
        let locked = try Locker(store: store, key: VaultKey()).lockItem(at: pdf)
        let renamed = try Locker.renameLockedFile(at: locked.url, to: "Flat")
        let restored = try Locker(store: store, key: locked.key).unlockItem(at: renamed)
        let actual = try store.baseConfig(at: store.inboxURL).files[restored.lastPathComponent]?.tags
        #expect(actual == ["housing"])
    }

    @Test func aLockedPDFConflictCopyKeepsItsKeyIdentity() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let pdf = store.inboxURL.appendingPathComponent("Lease.pdf")
        try Data("%PDF-test".utf8).write(to: pdf)
        let locked = try Locker(store: store, key: VaultKey()).lockItem(at: pdf)
        // The naming and copying used by VaultSync.resolveConflicts.
        let copy = VaultSync.conflictCopyURL(for: locked.url, device: "iPhone", day: "2026-11-07")
        #expect(copy.lastPathComponent == "Lease (conflict iPhone 2026-11-07).pdf.locked")
        try FileIO.write(FileIO.read(locked.url), to: copy)
        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)
        let item = try #require(try index.item(path: store.relativePath(of: copy), in: store))
        #expect(item.lockID == locked.id)
        #expect(item.kind == .pdf)
    }
}
