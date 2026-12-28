import Foundation
import Testing
@testable import VaultKit

@Suite struct RecoveryKeyTests {
    @Test func keyRoundTripsThroughTwentyFourWords() throws {
        let key = VaultKey()
        let words = key.recoveryWords
        #expect(words.count == 24)
        #expect(try VaultKey(recoveryWords: words) == key)
        #expect(try VaultKey(recoveryWords: [words.joined(separator: " ").uppercased()]) == key)
    }

    @Test func matchesTheBIP39TestVector() throws {
        // Entropy of 32 zero bytes, from the BIP-39 test vectors.
        let words = RecoveryKey.words(for: Data(repeating: 0, count: 32))
        #expect(words.prefix(3) == ["abandon", "abandon", "abandon"])
        #expect(words.last == "art")
    }

    @Test func rejectsMistypedKeys() throws {
        let words = VaultKey().recoveryWords
        #expect(throws: LockError.self) { try VaultKey(recoveryWords: Array(words.dropLast())) }
        #expect(throws: LockError.invalidRecoveryWord("notaword")) {
            try VaultKey(recoveryWords: Array(words.dropLast()) + ["notaword"])
        }
    }

    @Test func sealedDataOnlyOpensWithItsKey() throws {
        let key = VaultKey()
        let sealed = try key.seal(Data("secret".utf8))
        #expect(!String(decoding: sealed, as: UTF8.self).contains("secret"))
        #expect(try key.unseal(sealed) == Data("secret".utf8))
        #expect(throws: LockError.wrongKey) { try VaultKey().unseal(sealed) }
    }
}

@Suite struct LockerTests {
    @Test func setUpRecordsACheckOfTheKey() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let key = try Locker.setUp(in: store)
        #expect(try store.vaultConfig().isEncryptionSetUp)
        #expect(try Locker.verify(key, in: store))
        #expect(try !Locker.verify(VaultKey(), in: store))
    }

    @Test func encryptionIsSetUpOnlyOnce() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let key = try Locker.setUp(in: store)
        #expect(throws: LockError.alreadySetUp) { try Locker.setUp(in: store) }
        #expect(try Locker.verify(key, in: store))
    }

    @Test func aCopyOfTheSettingsReadBeforeSetUpKeepsTheKeyCheck() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        var stale = try store.vaultConfig()
        let key = try Locker.setUp(in: store)
        stale.favorites = ["Inbox"]
        try store.saveVaultConfig(stale)
        let config = try store.vaultConfig()
        #expect(config.favorites == ["Inbox"])
        #expect(config.isEncryptionSetUp)
        #expect(try Locker.verify(key, in: store))
    }

    @Test func settingsNotDownloadedYetAreNotReplaced() throws {
        let folder = try TemporaryFolder()
        let root = folder.url.appendingPathComponent("V")
        let config = root.appendingPathComponent(VaultLayout.configDirectory)
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        try Data().write(to: config.appendingPathComponent("." + VaultLayout.vaultConfigFile + ".icloud"))
        let store = try VaultStore(root: root)
        #expect(!FileManager.default.fileExists(atPath: store.vaultConfigURL.path))
        #expect(throws: (any Error).self) { try store.saveVaultConfig(VaultConfig()) }
        #expect(!FileManager.default.fileExists(atPath: store.vaultConfigURL.path))
    }

    @Test func aSealedPathCannotLeadOutOfItsBase() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        let unlocked = try Locker(store: store, key: VaultKey()).lockBase(at: base)
        let locker = Locker(store: store, key: unlocked.key)
        try locker.writePayload(LockedPayload(name: "../Escape.md", data: Data("x".utf8)), to: locker.newLockedURL(in: unlocked.url))
        #expect(throws: LockError.self) { try locker.unlockBase(at: unlocked.url) }
        #expect(!FileManager.default.fileExists(atPath: store.root.appendingPathComponent("Escape.md").path))
        #expect(Locker.contained(".assets/scan.png", in: base) != nil)
        for path in ["", "/etc/passwd", "../x", ".assets/../../x", "a//b"] {
            #expect(Locker.contained(path, in: base) == nil)
        }
    }

    func keyring(_ unlocked: Unlocked) -> Keyring {
        var keyring = Keyring()
        keyring.insert(unlocked.key, for: unlocked.id)
        return keyring
    }

    @Test func aLockedNoteKeepsItsTitleAndPropertiesAndSealsItsText() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let vault = VaultKey()
        let url = try store.createNote(inBase: store.inboxURL, title: "Diary", properties: [Property(key: "mood", value: .text("calm"))])
        var note = try store.readNote(at: url)
        note.body = "Private thoughts"
        try store.writeNote(note, at: url)

        let unlocked = try Locker(store: store, key: vault).lockItem(at: url)
        #expect(unlocked.url == url)
        let raw = try String(contentsOf: url, encoding: .utf8)
        #expect(!raw.contains("Private"))
        #expect(raw.contains("mood: calm"))
        let locked = try #require(try store.readNote(at: url).lockedBody)
        #expect(locked.key.id == unlocked.id)
        #expect(try locked.key.open(with: vault) == unlocked.key)
        #expect(throws: LockError.wrongKey) { try locked.key.open(with: VaultKey()) }

        let opened = try #require(try store.readNote(at: url).opened(with: keyring(unlocked)))
        #expect(opened.body == "Private thoughts")
        #expect(opened.frontmatter["mood"] == .text("calm"))
        #expect(try store.readNote(at: url).opened(with: Keyring()) == nil)

        try Locker(store: store, key: unlocked.key).unlockNote(at: url)
        #expect(try store.readNote(at: url).body == "Private thoughts")
        #expect(try store.readNote(at: url).lockedBody == nil)
    }

    @Test func aLockedBodyReadsBackAsWritten() throws {
        let (wrapped, key) = try WrappedKey.make(with: VaultKey())
        let locked = try LockedBody.seal(.init(body: String(repeating: "word ", count: 100)), key: key, wrapped: wrapped)
        let parsed = try #require(LockedBody(body: locked.text))
        #expect(parsed == locked)
        #expect(try parsed.open(with: key).body == String(repeating: "word ", count: 100))
        #expect(LockedBody(body: "Some text\n```agate-locked\n```") == nil)
    }

    @Test func aLockedFileKeepsItsNameAndSealsItsBytes() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let pdf = store.inboxURL.appendingPathComponent("Lease.pdf")
        try Data("%PDF-SECRET".utf8).write(to: pdf)

        let unlocked = try Locker(store: store, key: VaultKey()).lockItem(at: pdf)
        #expect(unlocked.url.lastPathComponent == "Lease.pdf.locked")
        #expect(!String(decoding: try Data(contentsOf: unlocked.url), as: UTF8.self).contains("SECRET"))
        #expect(try LockedFile.key(of: unlocked.url)?.id == unlocked.id)
        #expect(store.title(of: unlocked.url) == "Lease")
        let locker = Locker(store: store, key: unlocked.key)
        #expect(try locker.contents(of: unlocked.url).data == Data("%PDF-SECRET".utf8))

        let renamed = try Locker.renameLockedFile(at: unlocked.url, to: "Flat")
        #expect(renamed.lastPathComponent == "Flat.pdf.locked")
        let restored = try locker.unlockItem(at: renamed)
        #expect(restored.lastPathComponent == "Flat.pdf")
        #expect(try Data(contentsOf: restored) == Data("%PDF-SECRET".utf8))
    }

    @Test func theIndexNeverHoldsALockedNotesText() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "Diary", properties: [Property(key: "mood", value: .text("calm"))])
        var note = try store.readNote(at: url)
        note.body = "Private thoughts"
        try store.writeNote(note, at: url)
        let indexURL = folder.url.appendingPathComponent("index.sqlite")
        let index = try SearchIndex(url: indexURL)
        try index.refreshAll(in: store)
        #expect(try index.search("private", in: store).map(\.title) == ["Diary"])

        let unlocked = try Locker(store: store, key: VaultKey()).lockItem(at: url)
        try index.refreshAll(in: store)
        try index.refresh(file: url, in: store)
        #expect(try index.search("private", in: store).isEmpty)
        // Its title and properties stay in clear, so they are found.
        let found = try index.search("diary", in: store)
        #expect(found.map(\.title) == ["Diary"])
        #expect(found.first?.lockID == unlocked.id)
        #expect(found.first?.excerpt == "")
        #expect(found.first?.properties["mood"] == .text("calm"))
        let reopened = try SearchIndex(url: indexURL)
        #expect(try reopened.search("thoughts", in: store).isEmpty)
    }

    @Test func noIndexFileKeepsALockedNotesText() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "Diary")
        var note = try store.readNote(at: url)
        note.body = "Quixotically zanzibar"
        try store.writeNote(note, at: url)
        let indexURL = folder.url.appendingPathComponent("index.sqlite")
        let index = try SearchIndex(url: indexURL)
        try index.refreshAll(in: store)
        #expect(try index.search("zanzibar", in: store).map(\.title) == ["Diary"])

        _ = try Locker(store: store, key: VaultKey()).lockItem(at: url)
        try index.refreshAll(in: store)
        for suffix in ["", "-wal", "-shm"] {
            let bytes = (try? Data(contentsOf: URL(fileURLWithPath: indexURL.path + suffix))) ?? Data()
            for word in ["zanzibar", "Quixotically", "quixotically"] {
                #expect(bytes.range(of: Data(word.utf8)) == nil, "\(word) in index.sqlite\(suffix)")
            }
        }
    }

    @Test func addedItemIsSealedFromTheStart() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let locker = Locker(store: store, key: VaultKey())
        let url = try locker.addItem(Data("Private thoughts".utf8), named: "Diary.md", inFolder: store.inboxURL)
        #expect(url.pathExtension == "locked")
        #expect(!String(decoding: try Data(contentsOf: url), as: UTF8.self).contains("Private"))
        let (title, note) = try locker.readNote(at: url)
        #expect(title == "Diary")
        #expect(note.body == "Private thoughts")
    }

    @Test func lockedBaseShowsItsNameAndIconAndSealsTheRest() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health", config: BaseConfig(icon: "heart"))
        try store.createNote(inBase: base, title: "Blood test")
        try FileManager.default.createDirectory(at: base.appendingPathComponent(".assets"), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: base.appendingPathComponent(".assets/scan.png"))

        let unlocked = try Locker(store: store, key: VaultKey()).lockBase(at: base)
        #expect(!FileManager.default.fileExists(atPath: base.path))
        #expect(unlocked.url.lastPathComponent == "Health.lockedbase")
        let node = try #require(try store.sidebar().first)
        #expect(node.kind == .lockedBase)
        #expect(node.name == "Health")
        #expect(node.lock?.icon == "heart")
        #expect(node.lock?.key.id == unlocked.id)
        #expect(node.config == nil)

        let locker = Locker(store: store, key: unlocked.key)
        let header = try locker.header(ofLockedBase: unlocked.url)
        #expect(header.config.icon == "heart")
        let items = try locker.items(inLockedBase: unlocked.url)
        #expect(items.map(\.title) == ["Blood test"])
        #expect(items.first?.isLocked == true)

        var config = header.config
        config.icon = "cross"
        try locker.saveHeader(name: "Health", config: config, ofLockedBase: unlocked.url)
        #expect(BaseLock.read(at: unlocked.url)?.icon == "cross")

        let renamed = try Locker.renameLockedBase(at: unlocked.url, to: "Care", store: store)
        #expect(renamed.lastPathComponent == "Care.lockedbase")
        try locker.createNote(inFolder: renamed, title: "Vaccines", template: header.config.template)
        let restored = try locker.unlockBase(at: renamed)
        #expect(restored.lastPathComponent == "Care")
        #expect(try store.itemFiles(inBase: restored).map { $0.url.lastPathComponent }.sorted() == ["Blood test.md", "Vaccines.md"])
        #expect(try Data(contentsOf: restored.appendingPathComponent(".assets/scan.png")) == Data([1, 2, 3]))
        #expect(try store.baseConfig(at: restored).icon == "cross")
    }

    /// Files of a base's `.assets/` folder by name.
    private func assets(in base: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: base.appendingPathComponent(".assets").path).sorted()
    }

    @Test func lockedNoteSealsTheImagesOnlyItsTextShows() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = store.inboxURL
        let pasted = try store.saveAsset(Data("PIXELS-PASTED".utf8), extension: "png", inBase: base)
        let cover = try store.addAsset(Data("PIXELS-COVER".utf8), named: "cover.jpg", inBase: base)
        let shared = try store.addAsset(Data("PIXELS-SHARED".utf8), named: "shared.png", inBase: base)
        let url = try store.createNote(inBase: base, title: "Diary", properties: [Property(key: "cover", value: .text(cover))])
        var note = try store.readNote(at: url)
        note.body = "Today\n\n\(pasted)\n\n![](\(shared))\n"
        try store.writeNote(note, at: url)
        let other = try store.createNote(inBase: base, title: "Other")
        var otherNote = try store.readNote(at: other)
        otherNote.body = "![](\(shared))"
        try store.writeNote(otherNote, at: other)
        let before = try assets(in: base)

        let unlocked = try Locker(store: store, key: VaultKey()).lockItem(at: url)
        // The cover stays in clear with the properties; the shared image
        // stays in clear for the other note, and the locked one holds its
        // own sealed copy of it, as of the pasted one.
        let files = try assets(in: base)
        #expect(files.filter { $0.hasSuffix(".locked") }.count == 2)
        #expect(files.filter { !$0.hasSuffix(".locked") } == ["cover.jpg", "shared.png"])
        for name in files where name.hasSuffix(".locked") {
            let raw = try Data(contentsOf: base.appendingPathComponent(".assets").appendingPathComponent(name))
            #expect(!String(decoding: raw, as: UTF8.self).contains("PIXELS"))
        }

        // Editing the locked note keeps its sealed images.
        let locked = try #require(try store.readNote(at: url).lockedBody)
        var opened = try #require(try store.readNote(at: url).opened(with: keyring(unlocked)))
        opened.body += "More\n"
        try store.writeNote(try opened.sealed(as: locked, key: unlocked.key), at: url)

        try Locker(store: store, key: unlocked.key).unlockNote(at: url)
        #expect(try assets(in: base) == before)
        #expect(try store.readNote(at: url).body == opened.body)
    }

    @Test func anImageWhoseNameWasTakenComesBackUnderAFreeOne() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = store.inboxURL
        let picture = try store.addAsset(Data("OLD".utf8), named: "picture.jpg", inBase: base)
        let url = try store.createNote(inBase: base, title: "Diary")
        var note = try store.readNote(at: url)
        note.body = "![](\(picture))"
        try store.writeNote(note, at: url)

        let unlocked = try Locker(store: store, key: VaultKey()).lockItem(at: url)
        _ = try store.addAsset(Data("NEW".utf8), named: "picture.jpg", inBase: base)
        try Locker(store: store, key: unlocked.key).unlockNote(at: url)

        #expect(try store.readNote(at: url).body == "![](.assets/picture%202.jpg)")
        #expect(try Data(contentsOf: base.appendingPathComponent(".assets/picture 2.jpg")) == Data("OLD".utf8))
        #expect(try Data(contentsOf: base.appendingPathComponent(".assets/picture.jpg")) == Data("NEW".utf8))
    }

    @Test func aLockedNoteInALockedBaseGetsItsImagesBack() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        let vault = VaultKey()
        let scan = try store.addAsset(Data("SCAN".utf8), named: "scan.png", inBase: base)
        let url = try store.createNote(inBase: base, title: "Blood test")
        var note = try store.readNote(at: url)
        note.body = "![](\(scan))"
        try store.writeNote(note, at: url)
        try Locker(store: store, key: vault).lockItem(at: url)

        let unlocked = try Locker(store: store, key: vault).lockBase(at: base)
        #expect(throws: LockError.imageInLockedItem) {
            try store.addAsset(Data("CLEAR".utf8), named: "leak.png", inBase: unlocked.url)
        }
        let restored = try Locker(store: store, key: unlocked.key).unlockBase(at: unlocked.url)
        #expect(try store.itemFiles(inBase: restored).map { $0.url.lastPathComponent } == ["Blood test.md"])
        #expect(try store.readNote(at: restored.appendingPathComponent("Blood test.md")).body == "![](\(scan))")
        #expect(try assets(in: restored) == ["scan.png"])
        #expect(try Data(contentsOf: restored.appendingPathComponent(scan)) == Data("SCAN".utf8))
    }

    // MARK: The first builds' way

    // Only removing the lock is kept for what the first builds locked with
    // the vault key itself.

    @Test func aNoteLockedTheOldWayCanStillBePutBackInClear() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let legacy = Locker(store: store, key: VaultKey())
        let old = legacy.newLockedURL(in: store.inboxURL)
        try legacy.writePayload(LockedPayload(name: "Diary.md", data: Data("Private".utf8)), to: old)

        let restored = try legacy.unlockItem(at: old)
        #expect(restored.lastPathComponent == "Diary.md")
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(try store.readNote(at: restored).body == "Private")
    }

    @Test func aBaseLockedTheOldWayCanStillBePutBackInClear() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("V"))
        let legacy = Locker(store: store, key: VaultKey())
        let old = legacy.newLockedURL(in: store.root, extension: VaultLayout.lockedBaseExtension)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try legacy.writeHeader(LockedBaseHeader(name: "Health", config: BaseConfig(icon: "heart")), in: old)
        try legacy.createNote(inFolder: old, title: "Blood test", template: nil)

        let restored = try legacy.unlockBase(at: old)
        #expect(restored.lastPathComponent == "Health")
        #expect(try store.itemFiles(inBase: restored).map { $0.url.lastPathComponent } == ["Blood test.md"])
    }

    @Test func findsTheAssetPathsOfANote() {
        let text = """
        ---
        cover: .assets/dune.jpg
        ---
        ![](.assets/Pasted%202026-10-14%2022.15.03.png) ![](<.assets/a b.png>) [[x.png]] ![](../Other/.assets/no.png)
        """
        #expect(Locker.assetPaths(in: text) == [".assets/dune.jpg", ".assets/Pasted 2026-10-14 22.15.03.png", ".assets/a b.png"])
    }
}

@Suite struct TrashTests {
    /// Stands for the system's Trash, which a test leaves alone.
    private func trash(_ url: URL, in folder: TemporaryFolder) throws -> URL {
        let trashed = folder.url.appendingPathComponent(url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: trashed)
        return trashed
    }

    @Test func undoPutsBackWhereItWas() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "Draft")
        let restored = try store.putBack(try trash(url, in: folder), at: url)
        #expect(restored.lastPathComponent == "Draft.md")
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func undoTakesAFreeName() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "Draft")
        let trashed = try trash(url, in: folder)
        _ = try store.createNote(inBase: store.inboxURL, title: "Draft")
        let restored = try store.putBack(trashed, at: url)
        #expect(restored.lastPathComponent == "Draft 2.md")
    }

    @Test func aLockedBaseGivenAFreeNameStaysLocked() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = store.root.appendingPathComponent("Diary.lockedbase", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let held = try store.setAside(base)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        #expect(try store.putBack(held, at: base).lastPathComponent == "Diary 2.lockedbase")
    }

    @Test func aSetAsideBaseComesBackOrGoesToTheTrash() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = store.root.appendingPathComponent("Reads", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try store.saveBaseConfig(BaseConfig(), at: base)
        let held = try store.setAside(base)
        #expect(!FileManager.default.fileExists(atPath: base.path))
        #expect(held.path.hasPrefix(store.setAsideURL.path))
        try #require(try store.sidebar().allSatisfy { $0.name != "Reads" })
        let restored = try store.putBack(held, at: base)
        #expect(restored == base)
        #expect(FileManager.default.fileExists(atPath: base.appendingPathComponent("base.json").path))
        #expect((try? FileManager.default.contentsOfDirectory(atPath: store.setAsideURL.path))?.isEmpty ?? true)

        _ = try store.setAside(base)
        store.trashSetAside()
        #expect(!FileManager.default.fileExists(atPath: store.setAsideURL.path))
        #expect(!FileManager.default.fileExists(atPath: base.path))
    }

    @Test func oldTrashIsDeleted() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let old = store.root.appendingPathComponent(".trash/Inbox/Loose.md")
        try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "x".write(to: old, atomically: true, encoding: .utf8)
        try store.removeOldTrash()
        #expect(!FileManager.default.fileExists(atPath: store.root.appendingPathComponent(".trash").path))
        #expect(FileManager.default.fileExists(atPath: store.inboxURL.path))
    }
}

@Suite struct ImportTests {
    @Test func foldersOfNotesBecomeBasesWithInferredFields() throws {
        let folder = try TemporaryFolder()
        let root = folder.url.appendingPathComponent("Obsidian")
        let books = root.appendingPathComponent("Books")
        try FileManager.default.createDirectory(at: books, withIntermediateDirectories: true)
        let notes = [
            ("Dune", "status: Read\nrating: 5\nfinished: 2025-01-02\ntags: [scifi]\ndone: true"),
            ("Emma", "status: To read\nrating: 3\nfinished: 2025-03-04\ntags: [classic, romance]\ndone: false"),
            ("Ubik", "status: Read\nrating: 4\nfinished: 2025-05-06\ndone: true"),
        ]
        for (title, yaml) in notes {
            try "---\n\(yaml)\n---\nText".write(to: books.appendingPathComponent("\(title).md"), atomically: true, encoding: .utf8)
        }
        try "Loose".write(to: root.appendingPathComponent("Welcome.md"), atomically: true, encoding: .utf8)
        let store = try VaultStore(root: root)

        let plan = try VaultImporter.plan(for: store)
        #expect(plan.map(\.id) == ["Notes", "Books"])
        let fields = try #require(plan.last?.fields)
        let types = Dictionary(uniqueKeysWithValues: fields.map { ($0.id, $0.type) })
        #expect(types == ["status": .select, "rating": .rating, "finished": .date, "tags": .multiSelect, "done": .checkbox])
        #expect(fields.first { $0.id == "status" }?.options == ["Read", "To read"])

        try VaultImporter.apply(plan, in: store)
        #expect(store.isBase(books))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Notes/Welcome.md").path))
        #expect(try store.sidebar().filter(\.isBase).map(\.name) == ["Books", "Notes"])
        #expect(try VaultImporter.plan(for: store).isEmpty)
    }

    @Test func theImportAssistantLeavesSymbolicLinksAlone() throws {
        let folder = try TemporaryFolder()
        let root = folder.url.appendingPathComponent("Vault")
        let outside = folder.url.appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try "Private".write(to: outside.appendingPathComponent("Taxes.md"), atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("ext"), withDestinationURL: outside)
        let store = try VaultStore(root: root)

        let plan = try VaultImporter.plan(for: store)
        #expect(plan.isEmpty)
        try VaultImporter.apply(plan, in: store)
        #expect(FileManager.default.fileExists(atPath: outside.appendingPathComponent("Taxes.md").path))
    }
}

@Suite struct SearchSyntaxTests {
    @Test func parsesTagsAndBases() {
        let query = SearchQuery.parse(#"dune #scifi in:"Reading list" in:Books"#)
        #expect(query.terms == ["dune"])
        #expect(query.tags == ["scifi"])
        #expect(query.bases == ["Reading list", "Books"])
    }

    @Test func filtersByTagAndBase() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let books = try store.createBase(named: "Books")
        try store.createNote(inBase: books, title: "Dune", properties: [Property(key: "tags", value: .list(["SciFi"]))])
        try store.createNote(inBase: store.inboxURL, title: "Dune notes", properties: [Property(key: "tags", value: .list(["scifi"]))])
        try store.createNote(inBase: books, title: "Emma")
        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)

        #expect(try index.search("#scifi", in: store).map(\.title).sorted() == ["Dune", "Dune notes"])
        #expect(try index.search("dune in:books", in: store).map(\.title) == ["Dune"])
        #expect(try index.search("in:Inbox", in: store).map(\.title) == ["Dune notes"])
    }

    @Test func countsTags() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let books = try store.createBase(named: "Books")
        try store.createNote(inBase: books, title: "Dune", properties: [Property(key: "tags", value: .list(["scifi", "reading"]))])
        try store.createNote(inBase: books, title: "Emma", properties: [Property(key: "tags", value: .list(["reading"]))])
        try store.createNote(inBase: store.inboxURL, title: "Idea", properties: [Property(key: "tags", value: .list(["Reading"]))])
        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)

        #expect(try index.tagCounts().map(\.count) == [3, 1])
        #expect(try index.tagCounts().last == TagCount(name: "scifi", count: 1))

        // A #tag written in the text counts and filters too.
        let plan = try store.createNote(inBase: store.inboxURL, title: "Plan")
        try (String(contentsOf: plan, encoding: .utf8) + "\nIdeas for #travel, and #reading again.\n")
            .write(to: plan, atomically: true, encoding: .utf8)
        try index.refreshAll(in: store)
        #expect(try index.tagCounts().first?.count == 4)
        #expect(try index.tagCounts().contains(TagCount(name: "travel", count: 1)))
        #expect(try index.search("#travel", in: store).map(\.title) == ["Plan"])

        // Kept to a base and a tag, with or without words, and what is there.
        var bounds = SearchBounds()
        bounds.base = "Books"
        #expect(try index.tagCounts(within: bounds).map(\.count) == [2, 1])
        #expect(try index.search("", within: bounds, in: store).count == 2)
        let contents = try index.contents(within: bounds, changedSince: .distantPast)
        #expect(contents.count == 2 && contents.changed == 2 && contents.pictures == 0 && contents.files == 0)
        bounds.tags = ["scifi"]
        #expect(try index.search("", within: bounds, in: store).map(\.title) == ["Dune"])
        #expect(try index.search("em", within: bounds, in: store).isEmpty)
        bounds.tags = []
        bounds.kinds = [.pdf]
        #expect(try index.search("", within: bounds, in: store).isEmpty)
        bounds.kinds = [.note]
        bounds.changedSince = .distantFuture
        #expect(try index.search("dune", within: bounds, in: store).isEmpty)
    }
}

@Suite struct SyncTests {
    @Test func placeholdersMapToTheirRealFile() {
        let url = URL(fileURLWithPath: "/v/Books/.Dune.md.icloud")
        #expect(VaultSync.realURL(forPlaceholder: url)?.lastPathComponent == "Dune.md")
        #expect(VaultSync.realURL(forPlaceholder: URL(fileURLWithPath: "/v/Books/Dune.md")) == nil)
    }

    @Test func notDownloadedNotesAreListedUnderTheirName() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        try Data().write(to: store.inboxURL.appendingPathComponent(".Far away.md.icloud"))
        let files = try store.itemFiles(inBase: store.inboxURL)
        #expect(files.map { $0.url.lastPathComponent } == ["Far away.md"])
    }

    @Test func assetsGoInTheBaseAssetsFolder() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let markdown = try store.saveAsset(Data([0]), extension: "png", inBase: store.inboxURL)
        #expect(markdown.hasPrefix("![](.assets/Pasted%20"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.inboxURL.appendingPathComponent(".assets").path).count == 1)
    }
}

/// Turning encryption on, with a key store in place of the keychain.
@Suite struct EncryptionSetUpTests {
    final class KeyStore: VaultKeyStore, @unchecked Sendable {
        let refuses: Bool
        var saved: [String: VaultKey] = [:]
        init(refuses: Bool) { self.refuses = refuses }
        func save(_ key: VaultKey, vaultID: String) throws -> Bool {
            if refuses { throw LockError.keychain(-25293) }
            saved[vaultID] = key
            return true
        }
    }

    @Test func theKeyIsKeptUnderTheVaultsID() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let keys = KeyStore(refuses: false)
        let setUp = try Locker.turnOnEncryption(in: store, keepingKeyIn: keys)
        #expect(setUp.keepingError == nil)
        let id = try #require(setUp.config?.id)
        #expect(keys.saved[id] == setUp.key)
        #expect(try Locker.verify(setUp.key, in: store))
    }

    @Test func aRefusedKeyStillGivesItsRecoveryWords() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let setUp = try Locker.turnOnEncryption(in: store, keepingKeyIn: KeyStore(refuses: true))
        #expect(setUp.keepingError as? LockError == .keychain(-25293))
        // The words open the vault: the key is not lost with the keychain.
        let typed = try VaultKey(recoveryWords: setUp.recoveryWords)
        #expect(try Locker.verify(typed, in: store))
        #expect(setUp.config?.keyCheck != nil)
        // And a second set up is refused rather than locking out the first.
        #expect(throws: LockError.alreadySetUp) {
            try Locker.turnOnEncryption(in: store, keepingKeyIn: KeyStore(refuses: false))
        }
    }
}

/// Audit C9: a sealed file cut off is damaged, not opened with a wrong key.
@Suite struct UnsealErrorTests {
    @Test func aCutOffFileIsDamagedAndAnotherKeyIsWrong() throws {
        let key = VaultKey()
        let sealed = try key.seal(Data("Dune".utf8))
        #expect(throws: LockError.damaged("note")) { try key.unseal(sealed.prefix(VaultKey.magic.count + 10), name: "note") }
        #expect(throws: LockError.wrongKey) { try VaultKey().unseal(sealed, name: "note") }
        #expect(try key.unseal(sealed) == Data("Dune".utf8))
    }
}

/// Audit N1 (8 November): every locked note holds its own sealed copy of
/// the images its text shows; the image in clear goes only once every note
/// showing it is locked with its copy, and comes back on the first unlock.
@Suite struct SharedImageTests {
    struct Setup {
        let folder: TemporaryFolder
        let store: VaultStore
        let first: URL
        let second: URL
        var map: URL { store.inboxURL.appendingPathComponent(".assets/map.png") }
        var assets: [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: store.inboxURL.appendingPathComponent(".assets").path)) ?? []).sorted()
        }
        func body(_ url: URL) throws -> String { try store.readNote(at: url).body }
    }

    func setup() throws -> Setup {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let assets = store.inboxURL.appendingPathComponent(".assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try Data("MAP".utf8).write(to: assets.appendingPathComponent("map.png"))
        let first = try store.createNote(inBase: store.inboxURL, title: "First")
        let second = try store.createNote(inBase: store.inboxURL, title: "Second")
        try store.writeNote(Note(body: "![](.assets/map.png) one"), at: first)
        try store.writeNote(Note(body: "![](.assets/map.png) two"), at: second)
        return Setup(folder: folder, store: store, first: first, second: second)
    }

    func mapIs(_ s: Setup) -> Bool { (try? Data(contentsOf: s.map)) == Data("MAP".utf8) }

    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)])
    func lockBothThenUnlockInEveryOrder(secondFirst: Bool, unlockSecondFirst: Bool) throws {
        let s = try setup()
        let key = VaultKey()
        let order = secondFirst ? [s.second, s.first] : [s.first, s.second]
        let a = try Locker(store: s.store, key: key).lockItem(at: order[0])
        // The other note still shows it in clear: kept, and said so.
        #expect(mapIs(s))
        #expect(a.sharedInClear == ["Inbox/.assets/map.png"])
        let b = try Locker(store: s.store, key: key).lockItem(at: order[1])
        // Both locked, each with its own copy: the clear one goes.
        #expect(!FileIO.exists(s.map))
        #expect(b.sharedInClear.isEmpty && b.leftInClear.isEmpty)
        #expect(!s.assets.contains { $0 == "map.png" })

        let keys = [order[0]: a.key, order[1]: b.key]
        let unlockOrder = unlockSecondFirst ? [s.second, s.first] : [s.first, s.second]
        try Locker(store: s.store, key: keys[unlockOrder[0]]!).unlockNote(at: unlockOrder[0])
        // The first unlocked brings it back for itself.
        #expect(mapIs(s))
        #expect(try s.body(unlockOrder[0]).hasPrefix("![](.assets/map.png)"))
        try Locker(store: s.store, key: keys[unlockOrder[1]]!).unlockNote(at: unlockOrder[1])
        // The second finds the same image: no copy under another name.
        #expect(mapIs(s))
        #expect(try s.body(unlockOrder[1]).hasPrefix("![](.assets/map.png)"))
        #expect(s.assets == ["map.png"])
    }

    @Test func oneDeletedWhileTheOtherIsLocked() throws {
        let s = try setup()
        let key = VaultKey()
        let a = try Locker(store: s.store, key: key).lockItem(at: s.first)
        let b = try Locker(store: s.store, key: key).lockItem(at: s.second)
        #expect(!FileIO.exists(s.map))
        let aside = try s.store.setAside(s.first)
        try Locker(store: s.store, key: b.key).unlockNote(at: s.second)
        #expect(mapIs(s))
        // Put back and unlocked, the deleted one shows it too.
        let back = try s.store.putBack(aside, at: s.first)
        try Locker(store: s.store, key: a.key).unlockNote(at: back)
        #expect(mapIs(s))
        #expect(try s.body(back) == "![](.assets/map.png) one")
    }

    @Test func aNoteThatCantBeReadKeepsTheImageInClear() throws {
        let s = try setup()
        // Locked under another vault key: this one can't read it.
        _ = try Locker(store: s.store, key: VaultKey()).lockItem(at: s.first)
        let b = try Locker(store: s.store, key: VaultKey()).lockItem(at: s.second)
        #expect(mapIs(s))
        #expect(b.sharedInClear == ["Inbox/.assets/map.png"])
    }

    @Test func aNoteNotDownloadedYetKeepsTheImageInClear() throws {
        let s = try setup()
        let key = VaultKey()
        _ = try Locker(store: s.store, key: key).lockItem(at: s.first)
        // The second note is still in iCloud: its placeholder is all there is.
        let placeholder = s.store.inboxURL.appendingPathComponent(".Second.md.icloud")
        try FileManager.default.moveItem(at: s.second, to: placeholder)
        let third = try s.store.createNote(inBase: s.store.inboxURL, title: "Third")
        try s.store.writeNote(Note(body: "![](.assets/map.png) three"), at: third)
        let c = try Locker(store: s.store, key: key).lockItem(at: third)
        #expect(mapIs(s))
        #expect(c.sharedInClear == ["Inbox/.assets/map.png"])
        // A PDF or image not downloaded yet shows no image: it is no reason to keep it.
        try FileManager.default.removeItem(at: placeholder)
        try Data().write(to: s.store.inboxURL.appendingPathComponent(".Lease.pdf.icloud"))
        try Locker(store: s.store, key: c.key).unlockNote(at: third)
        let again = try Locker(store: s.store, key: key).lockItem(at: third)
        #expect(!FileIO.exists(s.map))
        #expect(again.sharedInClear.isEmpty)
    }

    @Test func checkingTheLockSaysWhatStaysInClear() throws {
        let s = try setup()
        let a = try Locker(store: s.store, key: VaultKey()).lockItem(at: s.first)
        #expect(throws: LockError.sharedInClear(["Inbox/.assets/map.png"])) { try a.checkNothingLeftInClear() }
    }
}
