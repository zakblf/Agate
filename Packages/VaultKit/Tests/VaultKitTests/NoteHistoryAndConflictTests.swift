import Foundation
import Testing
@testable import VaultKit

@Suite struct NoteHistoryTests {
    func makeHistory() throws -> (TemporaryFolder, VaultStore, NoteHistory) {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let history = NoteHistory(store: store, folder: folder.url.appendingPathComponent("History"))
        return (folder, store, history)
    }

    @Test func keepsAtMostOneVersionEveryFiveMinutes() throws {
        let (folder, store, history) = try makeHistory()
        defer { withExtendedLifetime(folder) {} }
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let start = Date()
        history.keepVersion(of: url, now: start)
        try FileIO.write("first change", to: url)
        history.keepVersion(of: url, now: start.addingTimeInterval(60))
        #expect(history.versions(of: url).count == 1)
        history.keepVersion(of: url, now: start.addingTimeInterval(6 * 60))
        let versions = history.versions(of: url)
        #expect(versions.count == 2)
        #expect(try history.note(of: versions[0]).body == "first change")
    }

    @Test func forceKeepsAVersionAtOnceButNotTheSameTwice() throws {
        let (folder, store, history) = try makeHistory()
        defer { withExtendedLifetime(folder) {} }
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        history.keepVersion(of: url)
        history.keepVersion(of: url, force: true)
        #expect(history.versions(of: url).count == 1)
        try FileIO.write("other", to: url)
        history.keepVersion(of: url, force: true)
        #expect(history.versions(of: url).count == 2)
    }

    @Test func versionsOlderThanSevenDaysGo() throws {
        let (folder, store, history) = try makeHistory()
        defer { withExtendedLifetime(folder) {} }
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let old = Date().addingTimeInterval(-8 * 24 * 3600)
        history.keepVersion(of: url, now: old)
        try FileIO.write("new", to: url)
        history.keepVersion(of: url)
        #expect(history.versions(of: url).count == 1)
    }

    @Test func theHistoryFollowsARename() throws {
        let (folder, store, history) = try makeHistory()
        defer { withExtendedLifetime(folder) {} }
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        history.keepVersion(of: url)
        let renamed = try store.renameNote(at: url, to: "Arrakis")
        history.moved(from: url, to: renamed)
        #expect(history.versions(of: renamed).count == 1)
        #expect(history.versions(of: url).isEmpty)
    }

    /// In the default folder, where locking looks for them.
    func makeDefaultHistory() throws -> (TemporaryFolder, VaultStore, NoteHistory) {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        return (folder, store, NoteHistory(store: store, folder: NoteHistory.defaultLocation(forVault: store.root)))
    }

    /// What every file of the history holds, decompressed when it can be.
    func contents(of history: NoteHistory) throws -> [String] {
        try Locker.files(in: history.folder).map { file in
            let data = try Data(contentsOf: file)
            return String(decoding: (try? NoteHistory.decompress(data)) ?? data, as: UTF8.self)
        }
    }

    @Test func lockingANoteSealsItsVersions() throws {
        let (folder, store, history) = try makeDefaultHistory()
        defer { withExtendedLifetime(folder) { try? FileManager.default.removeItem(at: history.folder) } }
        let secret = try store.createNote(inBase: store.inboxURL, title: "Secret")
        let other = try store.createNote(inBase: store.inboxURL, title: "Other")
        try store.writeNote(Note(body: "First thoughts"), at: secret)
        try store.writeNote(Note(body: "Shopping"), at: other)
        history.keepVersion(of: secret)
        history.keepVersion(of: other)
        let kept = history.versions(of: secret)
        #expect(kept.count == 1)

        let vaultKey = VaultKey()
        let unlocked = try Locker(store: store, key: vaultKey).lockItem(at: secret)
        #expect(history.versions(of: secret) == kept)
        #expect(try contents(of: history).filter { $0.contains("First thoughts") }.isEmpty)
        let sealed = try history.note(of: kept[0])
        #expect(try sealed.opened(with: Keyring()) == nil)
        var keyring = Keyring()
        keyring.insert(unlocked.key, for: unlocked.id)
        #expect(try sealed.opened(with: keyring)?.body == "First thoughts")
        #expect(try history.note(of: history.versions(of: other)[0]).body == "Shopping")

        // A version kept while it is locked opens with the others.
        history.keepVersion(of: secret, force: true)
        #expect(history.versions(of: secret).count == 2)
        try Locker(store: store, key: unlocked.key).unlockNote(at: secret)
        for version in history.versions(of: secret) {
            #expect(try history.note(of: version).body == "First thoughts")
        }
    }

    @Test func versionsOfAnEarlierLockTakeTheNewKey() throws {
        let (folder, store, history) = try makeDefaultHistory()
        defer { withExtendedLifetime(folder) { try? FileManager.default.removeItem(at: history.folder) } }
        let url = try store.createNote(inBase: store.inboxURL, title: "Secret")
        try store.writeNote(Note(body: "First thoughts"), at: url)
        let locker = Locker(store: store, key: VaultKey())
        try locker.lockItem(at: url)
        history.keepVersion(of: url)
        // The lock is removed on another device, whose change syncs here.
        try store.writeNote(Note(body: "Second thoughts"), at: url)
        let again = try locker.lockItem(at: url)
        var keyring = Keyring()
        keyring.insert(again.key, for: again.id)
        let version = try #require(history.versions(of: url).first)
        #expect(try history.note(of: version).opened(with: keyring)?.body == "First thoughts")
    }

    @Test func lockingABaseSealsItsNotesVersionsWhole() throws {
        let (folder, store, history) = try makeDefaultHistory()
        defer { withExtendedLifetime(folder) { try? FileManager.default.removeItem(at: history.folder) } }
        let base = try store.createBase(named: "Private")
        let secret = try store.createNote(inBase: base, title: "Secret")
        let own = try store.createNote(inBase: base, title: "Own")
        let other = try store.createNote(inBase: store.inboxURL, title: "Other")
        try store.writeNote(
            Note(frontmatter: Frontmatter([Property(key: "Place", value: .text("Arrakis"))]), body: "First thoughts"), at: secret)
        try store.writeNote(Note(body: "Own thoughts"), at: own)
        for url in [secret, own, other] { history.keepVersion(of: url) }
        let kept = history.versions(of: secret).map(\.date)
        #expect(kept.count == 1)

        let locker = Locker(store: store, key: VaultKey())
        try locker.lockItem(at: own)
        let locked = try locker.lockBase(at: base)
        #expect(history.versions(of: secret).isEmpty)
        #expect(try Locker.files(in: history.folder).count == 3)
        let texts = try contents(of: history)
        #expect(!texts.contains { $0.contains("thoughts") || $0.contains("Arrakis") })
        #expect(history.versions(of: other).count == 1)

        let renamed = try Locker.renameLockedBase(at: locked.url, to: "Hidden", store: store)
        let back = try Locker(store: store, key: locked.key).unlockBase(at: renamed)
        let versions = history.versions(of: back.appendingPathComponent("Secret.md"))
        #expect(versions.map(\.date) == kept)
        let note = try history.note(of: try #require(versions.first))
        #expect(note.body == "First thoughts")
        #expect(note.frontmatter["Place"] == .text("Arrakis"))
        let ownVersion = try #require(history.versions(of: back.appendingPathComponent("Own.md")).first)
        #expect(try history.note(of: ownVersion).body == "Own thoughts")
        #expect(try Locker.files(in: history.folder).count == 3)
    }
}

@Suite struct NoteConflictTests {
    @Test func blocksSplitWhatIsSharedFromWhatDiffers() {
        let conflict = NoteConflict(mine: "a\nb\nc\nd", theirs: "a\nB\nc\nd\ne")
        #expect(conflict.changeIDs.count == 2)
        #expect(conflict.text(choosing: [:]) == "a\nb\nc\nd")
        let ids = conflict.changeIDs
        #expect(conflict.text(choosing: [ids[0]: .theirs, ids[1]: .theirs]) == "a\nB\nc\nd\ne")
        #expect(conflict.text(choosing: [ids[0]: .both, ids[1]: .theirs]) == "a\nb\nB\nc\nd\ne")
    }

    @Test func sameTextHasNoChange() {
        #expect(NoteConflict(mine: "x\ny", theirs: "x\ny").changeIDs.isEmpty)
        #expect(NoteConflict(mine: "", theirs: "new").changeIDs.count == 1)
    }

    @Test func findsTheCopiesKeptNextToANote() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let url = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let icloud = try store.createNote(inBase: store.inboxURL, title: "Dune (conflict iPhone 2026-11-14)")
        let other = try store.createNote(inBase: store.inboxURL, title: L10n.string("\("Dune") (Other Version)"))
        _ = try store.createNote(inBase: store.inboxURL, title: "Dune Messiah")
        let copies = Set(NoteConflict.copies(of: url, store: store).map(\.standardizedFileURL))
        #expect(copies == [icloud.standardizedFileURL, other.standardizedFileURL])
        #expect(NoteConflict.original(of: icloud, store: store)?.standardizedFileURL == url.standardizedFileURL)
        #expect(NoteConflict.original(of: other, store: store)?.standardizedFileURL == url.standardizedFileURL)
    }
}
