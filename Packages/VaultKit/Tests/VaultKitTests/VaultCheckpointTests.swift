import Foundation
import Testing
@testable import VaultKit

@Suite struct VaultCheckpointTests {
    func makeVault() throws -> (TemporaryFolder, VaultStore, NoteHistory) {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        return (folder, store, NoteHistory(store: store, folder: folder.url.appendingPathComponent("History")))
    }

    @Test func nothingChangedIsNothingToUndo() throws {
        let (folder, store, _) = try makeVault()
        defer { withExtendedLifetime(folder) {} }
        _ = try store.createNote(inBase: store.inboxURL, title: "Dune")
        #expect(VaultCheckpoint(of: store).changes().isEmpty)
    }

    @Test func putsBackWhatWasChangedAndDeleted() throws {
        let (folder, store, history) = try makeVault()
        defer { withExtendedLifetime(folder) {} }
        let dune = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let emma = try store.createNote(inBase: store.inboxURL, title: "Emma")
        let (duneBefore, emmaBefore) = (try FileIO.read(dune), try FileIO.read(emma))
        let checkpoint = VaultCheckpoint(of: store)
        try FileIO.write("changed", to: dune)
        try FileManager.default.removeItem(at: emma)

        let changes = checkpoint.changes()
        #expect(changes.map(\.path) == [dune, emma].map { store.relativePath(of: $0) })
        #expect(try VaultCheckpoint.undo(changes, in: store, history: history).isEmpty)
        #expect(try FileIO.read(dune) == duneBefore)
        #expect(try FileIO.read(emma) == emmaBefore)
        // What was taken back can still be read.
        #expect(history.versions(of: dune).count == 1)
    }

    @Test func leavesANoteChangedAgainSince() throws {
        let (folder, store, history) = try makeVault()
        defer { withExtendedLifetime(folder) {} }
        let dune = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let checkpoint = VaultCheckpoint(of: store)
        try FileIO.write("by the AI", to: dune)
        let changes = checkpoint.changes()
        try FileIO.write("by the person", to: dune)

        #expect(try VaultCheckpoint.undo(changes, in: store, history: history) == changes)
        #expect(try FileIO.readString(dune) == "by the person")
    }

    #if os(macOS)
    @Test func aBaseMadeGoesToTheTrash() throws {
        let (folder, store, history) = try makeVault()
        defer { withExtendedLifetime(folder) {} }
        let checkpoint = VaultCheckpoint(of: store)
        let base = try store.createBase(named: "Films")
        _ = try store.createNote(inBase: base, title: "Alien")

        let changes = checkpoint.changes()
        #expect(changes.count == 2)
        #expect(changes.allSatisfy { $0.before == nil })
        #expect(try VaultCheckpoint.undo(changes, in: store, history: history).isEmpty)
        #expect(!FileIO.exists(base))
        #expect(FileIO.exists(store.inboxURL))
    }
    #endif
}
