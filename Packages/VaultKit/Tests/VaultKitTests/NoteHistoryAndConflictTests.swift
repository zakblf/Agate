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
    @Test func lockingANoteDeletesItsVersionsInClear() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let history = NoteHistory(store: store, folder: NoteHistory.defaultLocation(forVault: store.root))
        defer { try? FileManager.default.removeItem(at: history.folder) }
        let secret = try store.createNote(inBase: store.inboxURL, title: "Secret")
        let other = try store.createNote(inBase: store.inboxURL, title: "Other")
        history.keepVersion(of: secret)
        history.keepVersion(of: other)
        #expect(history.versions(of: secret).count == 1)
        try Locker(store: store, key: VaultKey()).lockItem(at: secret)
        #expect(history.versions(of: secret).isEmpty)
        #expect(history.versions(of: other).count == 1)
    }

    @Test func lockingABaseDeletesItsNotesVersions() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let history = NoteHistory(store: store, folder: NoteHistory.defaultLocation(forVault: store.root))
        defer { try? FileManager.default.removeItem(at: history.folder) }
        let base = try store.createBase(named: "Private")
        let secret = try store.createNote(inBase: base, title: "Secret")
        let other = try store.createNote(inBase: store.inboxURL, title: "Other")
        history.keepVersion(of: secret)
        history.keepVersion(of: other)
        #expect(history.versions(of: secret).count == 1)
        try Locker(store: store, key: VaultKey()).lockBase(at: base)
        #expect(history.versions(of: secret).isEmpty)
        #expect(history.versions(of: other).count == 1)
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
