import Foundation
import SwiftUI
import VaultKit

// Locking and unlocking notes, files and bases one by one: each unlock
// asks for Face ID and keeps only that item's key in memory.
extension MobileModel {
    // MARK: Security

    /// The vault key, after Face ID or the passcode each time: the keychain
    /// asks for them itself. Asks to set up encryption, or for the recovery
    /// key, when that is missing. Used and dropped, never kept.
    func askVaultKey(reason: String = String(localized: "Unlock this note.")) async -> VaultKey? {
        guard store != nil else { return nil }
        guard vaultConfig.isEncryptionSetUp, let vaultID = vaultConfig.id else {
            encryptionPrompt = .setUp
            return nil
        }
        do {
            let key = try await runInBackground {
                try VaultKeychain.load(vaultID: vaultID, reason: reason)
            }
            guard let key else {
                encryptionPrompt = .enterRecoveryKey
                return nil
            }
            return key
        } catch is CancellationError {
            return nil
        } catch {
            show(error)
            return nil
        }
    }

    /// The key of a locked note or file: from memory while it is unlocked,
    /// after Face ID otherwise.
    private func itemKey(of item: BaseItem) async -> VaultKey? {
        if let key = keyring.key(for: item.lockID) { return key }
        guard let store else { return nil }
        do {
            let url = item.url
            guard let wrapped = try await runInBackground({ try Locker.wrappedKey(of: url, store: store) }),
                  let vaultKey = await askVaultKey()
            else { return nil }
            return try wrapped.open(with: vaultKey)
        } catch {
            show(error)
            return nil
        }
    }

    /// The key of a locked base: from memory while it is unlocked, after
    /// Face ID otherwise. A base of the first builds is sealed with the
    /// vault key itself.
    private func baseKey(of node: SidebarNode) async -> VaultKey? {
        guard let lock = node.lock else { return await askVaultKey(reason: String(localized: "Unlock this base.")) }
        if let key = keyring.key(for: lock.key.id) { return key }
        guard let vaultKey = await askVaultKey(reason: String(localized: "Unlock this base.")) else { return nil }
        do {
            return try lock.key.open(with: vaultKey)
        } catch {
            show(error)
            return nil
        }
    }

    /// The key of the locked note, file or base holding the file at `url`,
    /// while it is unlocked.
    func unlockedKey(forItemAt url: URL) -> VaultKey? {
        guard let store else { return nil }
        if url.deletingLastPathComponent().pathExtension == VaultLayout.lockedBaseExtension {
            let base = node(id: store.relativePath(of: url.deletingLastPathComponent()))
            return keyring.key(for: base?.lock?.key.id)
        }
        return keyring.key(for: (try? Locker.wrappedKey(of: url, store: store))?.id)
    }

    /// Opens a locked note or file on its own: its key joins the ones
    /// unlocked, and every other note and base stays locked. One locked
    /// by the first builds can only have its lock removed. Returns its
    /// URL once open.
    @discardableResult
    func unlock(_ item: BaseItem) async -> URL? {
        guard let store else { return nil }
        if item.isInLockedBase {
            let baseID = (item.id as NSString).deletingLastPathComponent
            guard let base = node(id: baseID) else { return nil }
            await unlock(base)
            return canOpen(base) ? item.url : nil
        }
        if item.isLegacyLocked {
            show(LockError.earlyLock)
            return nil
        }
        guard let key = await itemKey(of: item) else { return nil }
        if let id = item.lockID ?? (try? Locker.wrappedKey(of: item.url, store: store))?.id {
            keyring.insert(key, for: id)
        }
        changeCount += 1
        return item.url
    }

    /// Opens a locked base on its own, with every note and file in it.
    func unlock(_ node: SidebarNode) async {
        guard store != nil, node.kind == .lockedBase else { return }
        guard node.lock != nil else { return show(LockError.earlyLock) }
        guard let lock = node.lock, !keyring.contains(lock.key.id), let key = await baseKey(of: node) else { return }
        keyring.insert(key, for: lock.key.id)
        await loadLockedHeaders()
        if let opened = self.node(id: node.id) { await loadItems(opened) }
        changeCount += 1
    }

    /// The keys of every base, note and file locked and closed now: the
    /// bases from the list, the notes and files from the bases' notes in
    /// memory. Those locked the first builds' way are left out.
    private func closedKeys() async -> [WrappedKey] {
        var keys = allBases.compactMap { $0.lock?.key }
        if let store {
            let urls = allBases.filter { $0.kind == .base }.flatMap(loadedItems(of:))
                .filter { $0.isClosed && !$0.isLegacyLocked }.map(\.url)
            keys += (try? await runInBackground { urls.compactMap { try? Locker.wrappedKey(of: $0, store: store) } }) ?? []
        }
        var seen = Set<String>()
        return keys.filter { !keyring.contains($0.id) && seen.insert($0.id).inserted }
    }

    /// Whether anything is locked and closed now, for Unlock Everything.
    var hasClosedLocks: Bool {
        allBases.contains { base in
            if let lock = base.lock { return !keyring.contains(lock.key.id) }
            return loadedItems(of: base).contains { $0.isClosed && !$0.isLegacyLocked }
        }
    }

    /// Opens every locked base, note and file after one Face ID; they
    /// close again together, with Lock Everything or as the app is left.
    func unlockAll() async {
        let keys = await closedKeys()
        guard !keys.isEmpty, let vaultKey = await askVaultKey(reason: String(localized: "unlock everything")) else { return }
        do {
            var opened = keyring
            for key in keys { opened.insert(try key.open(with: vaultKey), for: key.id) }
            // Set once, so the notes and bases open in one pass.
            keyring = opened
        } catch {
            return show(error)
        }
        await loadLockedHeaders()
        await refreshAll()
        changeCount += 1
    }

    /// Closes everything unlocked: the keys, and all they decrypted, leave
    /// memory. The session puts locked notes back behind their padlock.
    func relock(waiting: Bool = true) {
        guard !keyring.isEmpty || !unlockedBases.isEmpty else { return }
        if waiting { flushDocuments() }
        keyring = Keyring()
        unlockedBases = [:]
        changeCount += 1
    }

    /// Closes one note or file again; the others stay as they are.
    func relock(_ item: BaseItem) {
        guard let id = item.lockID, keyring.contains(id) else { return }
        if item.isInLockedBase, let base = node(id: (item.id as NSString).deletingLastPathComponent) {
            return relock(base)
        }
        flushDocuments()
        keyring.remove(id)
        changeCount += 1
    }

    /// Closes one base again, with every note and file in it.
    func relock(_ node: SidebarNode) {
        guard let id = node.lock?.key.id, keyring.contains(id) else { return }
        flushDocuments()
        keyring.remove(id)
        unlockedBases[node.id] = nil
        changeCount += 1
    }

    /// Whether this device's keychain holds the vault key.
    func hasKeyOnDevice() -> Bool {
        guard let vaultID = vaultConfig.id else { return false }
        return VaultKeychain.contains(vaultID: vaultID)
    }

    /// Turns encryption on and returns the recovery words to show once.
    func setUpEncryption() async -> [String]? {
        guard let store else { return nil }
        let setUp: EncryptionSetUp
        do {
            setUp = try await runInBackground { try Locker.turnOnEncryption(in: store) }
        } catch {
            // Set up on another device since this copy was read: the
            // message asks for its recovery key.
            if (error as? LockError) == .alreadySetUp, let config = try? await runInBackground({ try store.vaultConfig() }) {
                vaultConfig = config
                changeCount += 1
            }
            show(error)
            return nil
        }
        // Shown whatever happened to the key on this device: the vault now
        // checks keys against it.
        if let config = setUp.config { vaultConfig = config }
        if let error = setUp.keepingError { show(error) }
        changeCount += 1
        return setUp.recoveryWords
    }

    /// Checks a typed recovery key and keeps it in this device's keychain.
    func useRecoveryKey(_ text: String) async -> Bool {
        guard let store else { return false }
        do {
            let key = try VaultKey(data: RecoveryKey.parse(text))
            let matches = try await runInBackground { try Locker.verify(key, in: store) }
            guard matches else { throw LockError.wrongKey }
            let config = try await runInBackground { try store.vaultConfig() }
            guard let vaultID = config.id else { throw LockError.notSetUp }
            try VaultKeychain.save(key, vaultID: vaultID)
            vaultConfig = config
            changeCount += 1
            return true
        } catch {
            show(error)
            return false
        }
    }

    /// Locks a note or file under a key of its own. It closes at once. True
    /// when its file moved (a PDF or image becomes `Name.pdf.locked`), so a
    /// screen showing it closes.
    @discardableResult
    func lock(_ item: BaseItem) async -> Bool {
        guard let store, let vaultKey = await askVaultKey(reason: String(localized: "Lock this note.")) else { return false }
        let url = item.url
        var moved = false
        do {
            let locked = try await moveFiles { try Locker(store: store, key: vaultKey).lockItem(at: url) }
            moved = locked.url != url
            await reloadBase(containing: locked.url)
            await session?.reloadOpenDocuments(at: [url.path])
            try locked.checkNothingLeftInClear()
        } catch {
            show(error)
        }
        // The tabs' cards may show it in clear.
        pages.forgetPictures()
        await refreshAll()
        changeCount += 1
        return moved
    }

    /// Puts a locked note or file back in clear for good. True when its
    /// file moved, so a screen showing it closes.
    @discardableResult
    func removeLock(from item: BaseItem) async -> Bool {
        guard let store else { return false }
        let found: VaultKey?
        if item.isLegacyLocked {
            found = await askVaultKey()
        } else {
            found = await itemKey(of: item)
        }
        guard let key = found else { return false }
        if let id = item.lockID { keyring.remove(id) }
        let url = item.url
        let isWhole = item.isSealedWhole
        var moved = false
        do {
            let locker = Locker(store: store, key: key)
            if isWhole {
                let restored = try await moveFiles { try locker.unlockItem(at: url) }
                moved = true
                await reloadBase(containing: restored)
            } else {
                try await moveFiles { try locker.unlockNote(at: url) }
                await session?.reloadOpenDocuments(at: [url.path])
            }
        } catch {
            show(error)
        }
        await reloadBase(containing: url)
        await refreshAll()
        changeCount += 1
        return moved
    }

    /// Locks a whole base under a key of its own. It closes at once.
    func lock(_ node: SidebarNode) async {
        guard let store, node.kind == .base, let vaultKey = await askVaultKey(reason: String(localized: "Lock this base.")) else { return }
        let url = node.url
        do {
            let locked = try await moveFiles { try Locker(store: store, key: vaultKey).lockBase(at: url) }
            let newID = store.relativePath(of: locked.url)
            if newID != node.id { renamedBases[node.id] = newID }
        } catch {
            show(error)
        }
        // The tabs' cards may show its notes in clear.
        pages.forgetPictures()
        await reloadSidebar()
        updatePages()
        await refreshAll()
    }

    /// Puts a locked base back in clear for good.
    func removeLock(from node: SidebarNode) async {
        guard let store, node.kind == .lockedBase, let key = await baseKey(of: node) else { return }
        if let id = node.lock?.key.id { keyring.remove(id) }
        unlockedBases[node.id] = nil
        let url = node.url
        do {
            let restored = try await moveFiles { try Locker(store: store, key: key).unlockBase(at: url) }
            let newID = store.relativePath(of: restored)
            if newID != node.id { renamedBases[node.id] = newID }
        } catch {
            show(error)
        }
        await reloadSidebar()
        updatePages()
        await refreshAll()
    }
}
