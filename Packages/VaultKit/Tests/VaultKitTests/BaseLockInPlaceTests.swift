import Foundation
import Testing
@testable import VaultKit

/// Locking or unlocking a base changes it where it is: the new folder is
/// made out of sight and takes the old one's place at once, the old one
/// stays whole until then, and the notes keep their dates.
@Suite struct BaseLockInPlaceTests {
    private func rootEntries(_ store: VaultStore) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: store.root.path).sorted()
    }

    private func leftovers(_ store: VaultStore) throws -> [String] {
        try rootEntries(store).filter { $0.hasPrefix(Locker.stagingPrefix) }
    }

    /// Every file under `folder`, by its path there, with its bytes.
    private func snapshot(_ folder: URL) throws -> [String: Data] {
        let path = folder.standardizedFileURL.path
        var files: [String: Data] = [:]
        for file in try Locker.files(in: folder) {
            files[String(file.path.dropFirst(path.count + 1))] = try Data(contentsOf: file)
        }
        return files
    }

    private func setDates(_ date: Date, of url: URL) throws {
        try FileManager.default.setAttributes([.creationDate: date, .modificationDate: date], ofItemAtPath: url.path)
    }

    private func dates(of url: URL) throws -> (created: Date?, modified: Date?) {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.creationDate] as? Date, attributes[.modificationDate] as? Date)
    }

    @Test func lockingAndUnlockingLeavesOneBaseAndNothingHidden() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        try store.createNote(inBase: base, title: "Blood test")
        let before = try rootEntries(store).filter { $0 != "Health" }

        let locked = try Locker(store: store, key: VaultKey()).lockBase(at: base)
        #expect(try rootEntries(store) == (before + ["Health.lockedbase"]).sorted())

        let back = try Locker(store: store, key: locked.key).unlockBase(at: locked.url)
        #expect(back.lastPathComponent == "Health")
        #expect(try rootEntries(store) == (before + ["Health"]).sorted())
        #expect(try store.itemFiles(inBase: back).map { $0.url.lastPathComponent } == ["Blood test.md"])
    }

    @Test func anUnlockThatFailsLeavesTheLockedBaseAsItWas() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        try store.createNote(inBase: base, title: "Blood test")
        try store.createNote(inBase: base, title: "Vaccines")
        let locked = try Locker(store: store, key: VaultKey()).lockBase(at: base)
        // One sealed note damaged: it cannot be opened, so nothing may change.
        let sealed = try #require(try Locker.files(in: locked.url).first { $0.pathExtension == VaultLayout.lockedNoteExtension })
        try Data("damaged".utf8).write(to: sealed)
        let before = try snapshot(locked.url)
        let entries = try rootEntries(store)

        #expect(throws: (any Error).self) { try Locker(store: store, key: locked.key).unlockBase(at: locked.url) }
        #expect(try snapshot(locked.url) == before)
        #expect(try rootEntries(store) == entries)
        #expect(try leftovers(store).isEmpty)
    }

    @Test func aLockThatFailsLeavesTheBaseAsItWas() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        try store.createNote(inBase: base, title: "Blood test")
        // A locked file no key of the vault opens: sealing it fails.
        try Data("not sealed".utf8).write(to: base.appendingPathComponent("Scan.\(VaultLayout.lockedNoteExtension)"))
        let before = try snapshot(base)
        let entries = try rootEntries(store)

        #expect(throws: (any Error).self) { try Locker(store: store, key: VaultKey()).lockBase(at: base) }
        #expect(try snapshot(base) == before)
        #expect(try rootEntries(store) == entries)
        #expect(try leftovers(store).isEmpty)
    }

    /// A note iCloud has not downloaded is on the disk as a placeholder,
    /// which must be neither sealed in its place nor passed over.
    @Test func aNoteNotDownloadedKeepsTheBaseAsItIs() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        let note = try store.createNote(inBase: base, title: "Blood test")
        try FileManager.default.moveItem(at: note, to: base.appendingPathComponent(".Blood test.md.icloud"))
        #expect(try Locker.files(in: base).contains { $0.lastPathComponent == "Blood test.md" })
        let entries = try rootEntries(store)
        #expect(throws: (any Error).self) { try Locker(store: store, key: VaultKey()).lockBase(at: base) }
        #expect(try rootEntries(store) == entries)

        try FileManager.default.moveItem(at: base.appendingPathComponent(".Blood test.md.icloud"), to: note)
        let locked = try Locker(store: store, key: VaultKey()).lockBase(at: base)
        let sealed = try #require(try Locker.files(in: locked.url).first { $0.pathExtension == VaultLayout.lockedNoteExtension })
        try FileManager.default.moveItem(
            at: sealed, to: locked.url.appendingPathComponent(".\(sealed.lastPathComponent).icloud"))
        #expect(throws: (any Error).self) { try Locker(store: store, key: locked.key).unlockBase(at: locked.url) }
        #expect(FileManager.default.fileExists(atPath: locked.url.path))
        #expect(try leftovers(store).isEmpty)
    }

    /// What another device writes while the base is sealed is not in the
    /// sealed copy: replacing the base would lose it.
    @Test func aChangeMeanwhileIsSeen() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        let note = try store.createNote(inBase: base, title: "Blood test")
        let before = try Locker.stamps(in: base)
        try Locker.checkUnchanged(base, named: "Health", since: before)

        try Data("Longer text, from the phone, than the note had until now.".utf8).write(to: note)
        #expect(throws: LockError.changedMeanwhile("Health")) {
            try Locker.checkUnchanged(base, named: "Health", since: before)
        }
        let changed = try Locker.stamps(in: base)
        try store.createNote(inBase: base, title: "Vaccines")
        #expect(throws: LockError.changedMeanwhile("Health")) {
            try Locker.checkUnchanged(base, named: "Health", since: changed)
        }
    }

    @Test func aFileDroppedInALockedBaseComesBackWithIt() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        try store.createNote(inBase: base, title: "Blood test")
        let locked = try Locker(store: store, key: VaultKey()).lockBase(at: base)
        try Data("Dropped".utf8).write(to: locked.url.appendingPathComponent("Blood test.md"))

        let back = try Locker(store: store, key: locked.key).unlockBase(at: locked.url)
        #expect(Set(try store.itemFiles(inBase: back).map(\.url.lastPathComponent)) == ["Blood test.md", "Blood test 2.md"])
        #expect(try String(contentsOf: back.appendingPathComponent("Blood test 2.md"), encoding: .utf8) == "Dropped")
    }

    @Test func leftoversAreRemovedOnceOldEnough() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let ours = { Locker.stagingPrefix + UUID().uuidString + Locker.stagingSuffix }
        let stale = store.root.appendingPathComponent(ours())
        let fresh = store.root.appendingPathComponent(ours())
        let notOurs = store.root.appendingPathComponent(Locker.stagingPrefix + "mine" + Locker.stagingSuffix)
        let noSuffix = store.root.appendingPathComponent(Locker.stagingPrefix + UUID().uuidString)
        for url in [stale, fresh, notOurs, noSuffix] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data("clear".utf8).write(to: url.appendingPathComponent("Note.md"))
        }
        try setDates(Date().addingTimeInterval(-3600), of: stale)
        try setDates(Date().addingTimeInterval(-3600), of: notOurs)
        try setDates(Date().addingTimeInterval(-3600), of: noSuffix)

        Locker.removeLeftovers(in: store.root)
        #expect(!FileManager.default.fileExists(atPath: stale.path))
        #expect(FileManager.default.fileExists(atPath: fresh.path))
        #expect(FileManager.default.fileExists(atPath: notOurs.path))
        #expect(FileManager.default.fileExists(atPath: noSuffix.path))
    }

    @Test func theWatchersPassOverWhatIsWrittenOutOfSight() {
        let staging = "/V/" + Locker.stagingPrefix + UUID().uuidString + Locker.stagingSuffix
        #expect(Locker.isInStaging(staging))
        #expect(Locker.isInStaging(staging + "/Note.md"))
        #expect(!Locker.isInStaging("/V/Health/Note.md"))
        #expect(!Locker.isInStaging("/V/" + Locker.stagingPrefix + "mine" + Locker.stagingSuffix + "/Note.md"))
    }

    @Test func aClearCopyRemovedMeanwhileIsNotReported() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        try store.createNote(inBase: base, title: "Blood test")
        struct Refused: Error {}
        // Another window's cleanup takes the copy away first, then this
        // removal fails: the lock succeeds, with nothing to report.
        let locked = try Locker(store: store, key: VaultKey()).lockBase(at: base, removing: { url in
            try FileManager.default.removeItem(at: url)
            throw Refused()
        })
        #expect(locked.url.lastPathComponent == "Health.lockedbase")
        #expect(try leftovers(store).isEmpty)
    }

    @Test func aLockThatCannotRemoveTheClearBaseSaysSo() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        try store.createNote(inBase: base, title: "Blood test")
        struct Refused: Error {}

        var thrown: Error?
        do {
            _ = try Locker(store: store, key: VaultKey()).lockBase(at: base, removing: { _ in throw Refused() })
        } catch {
            thrown = error
        }
        // The base is locked and in its place; its clear copy waits, hidden
        // and kept off iCloud, and the user is told.
        guard case .baseLeftInClear(let path) = thrown as? LockError else {
            Issue.record("expected baseLeftInClear, got \(String(describing: thrown))")
            return
        }
        let leftover = URL(fileURLWithPath: path)
        #expect(Locker.isStagingName(leftover.lastPathComponent))
        #expect(leftover.lastPathComponent.hasSuffix(".nosync"))
        #expect(FileManager.default.fileExists(atPath: leftover.appendingPathComponent("Blood test.md").path))
        #expect(try rootEntries(store).contains("Health.lockedbase"))
        #expect(!(try rootEntries(store).contains("Health")))
        #expect(try store.sidebar().first?.kind == .lockedBase)
    }

    @Test func aTakenNameGetsANumber() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        try store.createNote(inBase: base, title: "Blood test")
        let locked = try Locker(store: store, key: VaultKey()).lockBase(at: base)
        _ = try store.createBase(named: "Health")

        let back = try Locker(store: store, key: locked.key).unlockBase(at: locked.url)
        #expect(back.lastPathComponent == "Health 2")
        #expect(try store.itemFiles(inBase: back).map { $0.url.lastPathComponent } == ["Blood test.md"])
        #expect(try leftovers(store).isEmpty)
    }

    @Test func imagesAndOtherFilesComeBack() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        let note = try store.createNote(inBase: base, title: "Scan")
        try FileIO.write("![](.assets/scan.png)", to: note)
        try FileManager.default.createDirectory(at: base.appendingPathComponent(".assets"), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: base.appendingPathComponent(".assets/scan.png"))
        try Data("%PDF-test".utf8).write(to: base.appendingPathComponent("Report.pdf"))
        let before = try snapshot(base)

        let vaultKey = VaultKey()
        let locked = try Locker(store: store, key: vaultKey).lockBase(at: base)
        let back = try Locker(store: store, key: locked.key).unlockBase(at: locked.url)
        #expect(try snapshot(back) == before)
    }

    @Test func notesKeepTheirDates() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = try store.createBase(named: "Health")
        let note = try store.createNote(inBase: base, title: "Blood test")
        let pdf = base.appendingPathComponent("Report.pdf")
        try Data("%PDF-test".utf8).write(to: pdf)
        let past = Date(timeIntervalSince1970: 1_600_000_000)
        try setDates(past, of: note)
        try setDates(past, of: pdf)

        let locked = try Locker(store: store, key: VaultKey()).lockBase(at: base)
        let locker = Locker(store: store, key: locked.key)
        for item in try locker.items(inLockedBase: locked.url) {
            #expect(item.modified == past)
        }

        let back = try locker.unlockBase(at: locked.url)
        for name in ["Blood test.md", "Report.pdf"] {
            let kept = try dates(of: back.appendingPathComponent(name))
            #expect(kept.modified == past)
            #expect(kept.created == past)
        }
    }
}
