import Foundation
import Testing
@testable import VaultKit

/// The whole path of a lost device: encryption turned on, a note, a PDF and
/// a base locked on one device, then the vault opened on a new device that
/// has only the vault's files (no keychain, no index, no history) and the
/// 24 recovery words written down when encryption was turned on.
@Suite struct RecoveryOnNewDeviceTests {
    final class KeyStore: VaultKeyStore, @unchecked Sendable {
        var saved: [String: VaultKey] = [:]
        func save(_ key: VaultKey, vaultID: String) throws -> Bool {
            saved[vaultID] = key
            return true
        }
    }

    /// The same file in another copy of the vault.
    private func same(_ url: URL, from first: URL, in second: URL) -> URL {
        url.standardizedFileURL.pathComponents
            .dropFirst(first.standardizedFileURL.pathComponents.count)
            .reduce(second) { $0.appendingPathComponent($1) }
    }

    /// Every regular file under `folder`, hidden ones included.
    private func files(in folder: URL) -> [URL] {
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
        return (enumerator?.allObjects as? [URL] ?? []).filter {
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
    }

    @Test func theRecoveryWordsOpenEverythingLockedOnAnotherDevice() throws {
        let folder = try TemporaryFolder()

        // The first device: encryption on, then three things locked.
        let first = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("First/V"))
        let keys = KeyStore()
        let setUp = try Locker.turnOnEncryption(in: first, keepingKeyIn: keys)
        #expect(setUp.keepingError == nil)
        let written = setUp.recoveryWords.joined(separator: " ")
        let vaultKey = setUp.key

        let note = try first.createNote(
            inBase: first.inboxURL, title: "Diary", properties: [Property(key: "mood", value: .text("calm"))])
        var diary = try first.readNote(at: note)
        diary.body = "Private thoughts"
        try first.writeNote(diary, at: note)
        try Locker(store: first, key: vaultKey).lockItem(at: note)

        let pdf = first.inboxURL.appendingPathComponent("Lease.pdf")
        try Data("%PDF-SECRET".utf8).write(to: pdf)
        let lockedPDF = try Locker(store: first, key: vaultKey).lockItem(at: pdf).url

        let base = try first.createBase(named: "Health", config: BaseConfig(icon: "heart", color: "red"))
        let bloodTest = try first.createNote(inBase: base, title: "Blood test")
        var results = try first.readNote(at: bloodTest)
        results.body = "Iron low"
        try first.writeNote(results, at: bloodTest)
        let lockedBase = try Locker(store: first, key: vaultKey).lockBase(at: base).url

        // The new device: a copy of the vault's files, and nothing else.
        let copy = folder.url.appendingPathComponent("Second/V")
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: first.root, to: copy)
        let second = try VaultStore(root: copy)
        let config = try second.vaultConfig()
        #expect(config.isEncryptionSetUp)

        // Nothing locked can be read from the files alone.
        for file in files(in: copy) {
            let bytes = try Data(contentsOf: file)
            for secret in ["Private thoughts", "SECRET", "Iron low", "Blood test"] {
                #expect(bytes.range(of: Data(secret.utf8)) == nil, "\(secret) in \(file.lastPathComponent)")
            }
        }

        // The words, typed as the Mac and the iPhone read them, give back
        // the vault's key, and only they do.
        let typed = try VaultKey(recoveryWords: [written])
        #expect(typed == vaultKey)
        #expect(try VaultKey(data: RecoveryKey.parse(written)) == vaultKey)
        #expect(try Locker.verify(typed, in: second))
        #expect(try !Locker.verify(VaultKey(), in: second))
        let id = try #require(config.id)
        let newKeys = KeyStore()
        _ = try newKeys.save(typed, vaultID: id)

        // The note: its text opens with the typed key.
        let noteHere = same(note, from: first.root, in: copy)
        let wrapped = try #require(try Locker.wrappedKey(of: noteHere, store: second))
        #expect(throws: LockError.wrongKey) { try wrapped.open(with: VaultKey()) }
        var keyring = Keyring()
        keyring.insert(try wrapped.open(with: typed), for: wrapped.id)
        let opened = try #require(try second.readNote(at: noteHere).opened(with: keyring))
        #expect(opened.body == "Private thoughts")
        #expect(opened.frontmatter["mood"] == .text("calm"))

        // The PDF: its bytes.
        let pdfHere = same(lockedPDF, from: first.root, in: copy)
        let pdfKey = try #require(try Locker.wrappedKey(of: pdfHere, store: second)).open(with: typed)
        #expect(try Locker(store: second, key: pdfKey).contents(of: pdfHere).data == Data("%PDF-SECRET".utf8))

        // The base: its settings, its notes and their text.
        let baseHere = same(lockedBase, from: first.root, in: copy)
        let baseKey = try #require(try Locker.wrappedKey(of: baseHere, store: second)).open(with: typed)
        let locker = Locker(store: second, key: baseKey)
        #expect(try locker.header(ofLockedBase: baseHere).config.color == "red")
        let items = try locker.items(inLockedBase: baseHere)
        #expect(items.map(\.title) == ["Blood test"])
        let read = try locker.readNote(at: try #require(items.first).url)
        #expect(read.title == "Blood test")
        #expect(read.note.body == "Iron low")

        // And everything can be put back in clear on the new device.
        try Locker(store: second, key: try wrapped.open(with: typed)).unlockNote(at: noteHere)
        #expect(try second.readNote(at: noteHere).body == "Private thoughts")
        let pdfBack = try Locker(store: second, key: pdfKey).unlockItem(at: pdfHere)
        #expect(try Data(contentsOf: pdfBack) == Data("%PDF-SECRET".utf8))
        let baseBack = try locker.unlockBase(at: baseHere)
        let notes = try second.itemFiles(inBase: baseBack).map(\.url)
        #expect(notes.map(\.lastPathComponent) == ["Blood test.md"])
        #expect(try second.readNote(at: try #require(notes.first)).body == "Iron low")
    }
}
