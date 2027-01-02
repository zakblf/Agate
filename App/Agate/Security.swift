import AppKit
import SwiftUI
import VaultKit

// MARK: Encryption

extension AppModel {
    /// Minutes without any input before unlocked notes close again.
    static let relockDelay: TimeInterval = 5 * 60

    var isEncryptionSetUp: Bool { vaultConfig.isEncryptionSetUp }

    /// Runs `action` with the vault key, after Touch ID or the Mac's
    /// password each time (or after turning encryption on the first time).
    /// The key is used and dropped: only the keys it opens are kept.
    func withVaultKey(reason: String = String(localized: "unlock this note"), _ action: @escaping (VaultKey) throws -> Void) {
        guard let id = vaultConfig.id, isEncryptionSetUp else {
            pendingKeyAction = action
            sheet = .encryptionSetUp
            return
        }
        Task {
            do {
                let key = try await Task.detached(priority: .userInitiated) {
                    try VaultKeychain.load(vaultID: id, reason: reason)
                }.value
                if let key {
                    didUnlock(with: key, then: action)
                } else {
                    pendingKeyAction = action
                    sheet = .recoveryEntry
                }
            } catch is CancellationError {
            } catch {
                show(error)
            }
        }
    }

    /// Runs `action` with the key of a locked note or file: at once while
    /// it is unlocked, after Touch ID otherwise.
    func withKey(of item: BaseItem, _ action: @escaping (VaultKey) throws -> Void) {
        if let key = keyring.key(for: item.lockID) { return run(action, with: key) }
        guard let store else { return }
        do {
            guard let wrapped = try Locker.wrappedKey(of: item.url, store: store) else { return }
            withVaultKey { key in try action(wrapped.open(with: key)) }
        } catch {
            show(error)
        }
    }

    /// Runs `action` with the key of a locked base: at once while it is
    /// unlocked, after Touch ID otherwise. A base of the first builds is
    /// sealed with the vault key itself.
    func withKey(of node: SidebarNode, _ action: @escaping (VaultKey) throws -> Void) {
        guard let lock = node.lock else { return withVaultKey(reason: String(localized: "unlock this base"), action) }
        if let key = keyring.key(for: lock.key.id) { return run(action, with: key) }
        withVaultKey(reason: String(localized: "unlock this base")) { key in try action(lock.key.open(with: key)) }
    }

    private func run(_ action: (VaultKey) throws -> Void, with key: VaultKey) {
        do {
            try action(key)
        } catch {
            show(error)
        }
    }

    private func didUnlock(with key: VaultKey, then action: ((VaultKey) throws -> Void)?) {
        lastActivity = Date()
        pendingKeyAction = nil
        if let action { run(action, with: key) }
    }

    /// Turns encryption on: a new key in this Mac's keychain, and its 24
    /// recovery words shown once.
    func setUpEncryption() {
        guard let store else { return }
        let setUp: EncryptionSetUp
        do {
            setUp = try Locker.turnOnEncryption(in: store)
        } catch LockError.alreadySetUp {
            // Set up on another device since this copy was read: its key
            // comes with its recovery words.
            vaultConfig = (try? store.vaultConfig()) ?? vaultConfig
            sheet = .recoveryEntry
            return
        } catch {
            show(error)
            return
        }
        // Shown whatever happened to the key on this device: the vault now
        // checks keys against it.
        sheet = .recoveryWords(setUp.recoveryWords)
        if let config = setUp.config { vaultConfig = config }
        if let error = setUp.keepingError { show(error) }
        didUnlock(with: setUp.key, then: pendingKeyAction)
    }

    /// Accepts the recovery words typed on a Mac that does not have the key
    /// yet, and keeps the key in its keychain.
    func enterRecoveryKey(_ text: String) -> Bool {
        guard let store, let id = vaultConfig.id else { return false }
        do {
            let key = try VaultKey(recoveryWords: [text])
            guard try Locker.verify(key, in: store) else { throw LockError.wrongKey }
            try VaultKeychain.save(key, vaultID: id)
            didUnlock(with: key, then: pendingKeyAction)
            return true
        } catch {
            show(error)
            return false
        }
    }

    // MARK: Unlocking one by one

    /// Opens a locked note or file on its own: its key joins the ones
    /// unlocked, and every other note and base stays locked. One locked
    /// by the first builds can only have its lock removed.
    func unlock(_ item: BaseItem) {
        guard let store else { return }
        if item.isInLockedBase {
            if let base = base(of: item) { unlock(base) }
            return
        }
        if item.isLegacyLocked { return show(LockError.earlyLock) }
        do {
            guard let wrapped = try Locker.wrappedKey(of: item.url, store: store), !keyring.contains(wrapped.id) else { return }
            withVaultKey { [weak self] key in
                self?.keyring.insert(try wrapped.open(with: key), for: wrapped.id)
            }
        } catch {
            show(error)
        }
    }

    /// Opens a locked base on its own, with every note and file in it.
    func unlock(_ node: SidebarNode) {
        guard store != nil else { return }
        guard let lock = node.lock else { return show(LockError.earlyLock) }
        guard !keyring.contains(lock.key.id) else { return }
        withVaultKey(reason: String(localized: "unlock this base")) { [weak self] key in
            guard let self else { return }
            self.keyring.insert(try lock.key.open(with: key), for: lock.key.id)
            self.reloadSidebar()
            Task {
                // Its notes are read at once: the vault's check leaves
                // locked bases out, so the base showed empty until it was
                // opened again.
                if let opened = self.base(id: node.id), let session = self.session { await session.refresh(opened) }
                await self.refreshAll()
            }
        }
    }

    /// Opens a locked base with its key at hand, as `unlock(_:)` does after
    /// Touch ID: for a page sent to it, which asked for the key already.
    func open(_ node: SidebarNode, with key: VaultKey) async {
        guard let id = node.lock?.key.id else { return }
        lastActivity = Date()
        if !keyring.contains(id) {
            keyring.insert(key, for: id)
            reloadSidebar()
        }
        if let opened = base(id: node.id), let session { await session.refresh(opened) }
        await refreshAll()
    }

    /// The keys of every base, note and file locked and closed now: the
    /// bases from the sidebar, the notes and files from the bases' notes
    /// in memory. Those locked the first builds' way are left out.
    private func closedKeys() async -> [WrappedKey] {
        var keys = sidebar.flatMap(\.allBases).compactMap { $0.lock?.key }
        if let store, let session {
            let urls = openBases.filter { $0.kind == .base }.flatMap { session.content(of: $0.id).items }
                .filter { $0.isClosed && !$0.isLegacyLocked }.map(\.url)
            keys += await Task.detached(priority: .userInitiated) {
                urls.compactMap { try? Locker.wrappedKey(of: $0, store: store) }
            }.value
        }
        var seen = Set<String>()
        return keys.filter { !keyring.contains($0.id) && seen.insert($0.id).inserted }
    }

    /// Whether anything is locked and closed now, for Unlock Everything.
    var hasClosedLocks: Bool {
        if sidebar.flatMap(\.allBases).contains(where: { $0.lock.map { !keyring.contains($0.key.id) } ?? false }) { return true }
        guard let session else { return false }
        return openBases.contains { base in
            base.kind == .base && session.content(of: base.id).items.contains { $0.isClosed && !$0.isLegacyLocked }
        }
    }

    /// Opens every locked base, note and file after one Touch ID; they
    /// close again together, with Lock Everything or after a while.
    func unlockAll() {
        Task {
            let keys = await closedKeys()
            guard !keys.isEmpty else { return }
            withVaultKey(reason: String(localized: "unlock everything")) { [weak self] vaultKey in
                guard let self else { return }
                var keyring = self.keyring
                for key in keys { keyring.insert(try key.open(with: vaultKey), for: key.id) }
                // Set once, so the notes and bases open in one pass.
                self.keyring = keyring
                self.reloadSidebar()
                Task {
                    // The vault's check leaves locked bases out: those shown
                    // are read now.
                    for base in self.shownBases where base.kind == .lockedBase {
                        await self.session?.refresh(base)
                    }
                    await self.refreshAll()
                }
            }
        }
    }

    /// Closes one note or file again; the others stay as they are.
    func relock(_ item: BaseItem) {
        if item.isInLockedBase {
            if let base = base(of: item) { relock(base) }
            return
        }
        guard let id = item.lockID, keyring.contains(id) else { return }
        flush(item)
        keyring.remove(id)
    }

    /// Closes one base again, with every note and file in it.
    func relock(_ node: SidebarNode) {
        guard let id = node.lock?.key.id, keyring.contains(id) else { return }
        for window in windows {
            guard let item = window.selectedItem, item.isInLockedBase, base(of: item)?.id == node.id else { continue }
            flush(item)
            window.selectedItemID = nil
        }
        keyring.remove(id)
        reloadSidebar()
        for window in windows { window.retitleTabs() }
    }

    /// Closes everything unlocked: the keys leave memory.
    func lockNow() {
        guard !keyring.isEmpty else { return }
        for window in windows {
            guard let item = window.selectedItem else { continue }
            flush(item)
            if item.isInLockedBase { window.selectedItemID = nil }
        }
        keyring = Keyring()
        reloadSidebar()
        // Tabs behind the front one no longer show what was unlocked.
        for window in windows { window.retitleTabs() }
    }

    // MARK: Locking and removing locks

    /// Locks a note or file under a key of its own. It closes at once.
    func lock(_ item: BaseItem) {
        guard let store else { return }
        withVaultKey(reason: String(localized: "lock this note")) { [weak self] key in
            guard let self else { return }
            let showing = self.windows.filter { $0.selectedItemID == item.id }
            let url = item.url
            self.moveFiles({ try Locker(store: store, key: key).lockItem(at: url) }) { locked in
                if locked.url == url {
                    self.afterSealedInPlace(url)
                } else {
                    self.afterItemMoved(to: locked.url, showing: showing)
                }
                try locked.checkNothingLeftInClear()
            }
        }
    }

    /// Puts a locked note or file back in clear for good.
    func removeLock(_ item: BaseItem) {
        guard let store else { return }
        if item.isLegacyLocked {
            withVaultKey { [weak self] key in
                guard let self else { return }
                let showing = self.windows.filter { $0.selectedItemID == item.id }
                let source = item.url
                self.moveFiles({ try Locker(store: store, key: key).unlockItem(at: source) }) { url in
                    self.afterItemMoved(to: url, showing: showing)
                }
            }
            return
        }
        withKey(of: item) { [weak self] itemKey in
            guard let self else { return }
            let showing = self.windows.filter { $0.selectedItemID == item.id }
            if let id = item.lockID { self.keyring.remove(id) }
            let locker = Locker(store: store, key: itemKey)
            let url = item.url
            if item.isSealedWhole {
                self.moveFiles({ try locker.unlockItem(at: url) }) { restored in
                    self.afterItemMoved(to: restored, showing: showing)
                }
            } else {
                self.moveFiles({ try locker.unlockNote(at: url) }) { _ in
                    self.afterSealedInPlace(url)
                }
            }
        }
    }

    /// A note sealed or put back in clear in its own file: its row and its
    /// open views follow.
    private func afterSealedInPlace(_ url: URL) {
        Task {
            await session?.refresh(file: url)
            await session?.reloadOpenDocuments(at: [url.path])
        }
    }

    private func afterItemMoved(to url: URL, showing: [WindowModel]) {
        guard let store else { return }
        for window in showing { window.selectedItemID = nil }
        Task {
            await reloadItems()
            await refreshAll()
            for window in showing { window.selectedItemID = store.relativePath(of: url) }
        }
    }

    private func afterBaseMoved(to url: URL, showing: [WindowModel]) {
        guard let store else { return }
        reloadSidebar()
        for window in showing { window.selectedBaseID = store.relativePath(of: url) }
        Task { await refreshAll() }
    }

    /// Locks a whole base under a key of its own. It closes at once.
    func lock(_ node: SidebarNode) {
        guard let store else { return }
        withVaultKey(reason: String(localized: "lock this base")) { [weak self] key in
            guard let self else { return }
            let showing = self.windows.filter { $0.selectedBaseID == node.id }
            let url = node.url
            self.moveFiles({ try Locker(store: store, key: key).lockBase(at: url) }) { locked in
                self.afterBaseMoved(to: locked.url, showing: showing)
            }
        }
    }

    /// Puts a locked base back in clear for good.
    func removeLock(_ node: SidebarNode) {
        guard let store else { return }
        let unlock: (VaultKey) throws -> Void = { [weak self] key in
            guard let self else { return }
            let showing = self.windows.filter { $0.selectedBaseID == node.id }
            if let id = node.lock?.key.id { self.keyring.remove(id) }
            let source = node.url
            self.moveFiles({ try Locker(store: store, key: key).unlockBase(at: source) }) { url in
                self.afterBaseMoved(to: url, showing: showing)
            }
        }
        withKey(of: node, unlock)
    }

    // MARK: Idle and app lock

    /// Watches keyboard and mouse use, and closes encrypted content (and the
    /// app, if asked) after five minutes without any. Each vault open
    /// watches for its own keys.
    func startIdleWatch() {
        guard activityMonitor == nil else { return }
        activityMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] event in
            MainActor.assumeIsolated { self?.lastActivity = Date() }
            return event
        }
        // Away from the Mac at once: it sleeps, its screen locks, or another
        // user takes it over.
        let away: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.lockForAbsence() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            absenceObservers.append((workspace, workspace.addObserver(forName: name, object: nil, queue: .main, using: away)))
        }
        let system = DistributedNotificationCenter.default()
        absenceObservers.append((system, system.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main, using: away)))
        idleTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard let self else { return }
                guard Date().timeIntervalSince(self.lastActivity) > Self.relockDelay else { continue }
                self.lockNow()
                if self.requiresAppUnlock { self.isAppLocked = true }
            }
        }
    }

    /// Stops watching, once the vault's last window closed.
    func stopIdleWatch() {
        idleTask?.cancel()
        idleTask = nil
        for monitor in [activityMonitor, keyMonitor, pointerMonitor].compactMap({ $0 }) {
            NSEvent.removeMonitor(monitor)
        }
        for (center, token) in absenceObservers { center.removeObserver(token) }
        absenceObservers = []
        activityMonitor = nil
        keyMonitor = nil
        pointerMonitor = nil
    }

    private func lockForAbsence() {
        lockNow()
        if requiresAppUnlock { isAppLocked = true }
    }

    func unlockApp() {
        guard !isUnlockingApp else { return }
        isUnlockingApp = true
        Task {
            if await DeviceOwner.authenticate(reason: String(localized: "open Agate")) {
                isAppLocked = false
                lastActivity = Date()
            }
            isUnlockingApp = false
        }
    }

    // MARK: Import

    /// Looks for folders of notes that could become bases. When
    /// `onlyIfFound` is false, an empty result is shown too.
    func offerImport(onlyIfFound: Bool = false) {
        guard store != nil else { return }
        Task {
            let candidates = await importCandidates()
            if !candidates.isEmpty || !onlyIfFound {
                sheet = .importAssistant(candidates)
            }
        }
    }

    /// Opens the import sheet at its first step, where the notes to import
    /// are picked or dropped: a folder of notes or an Obsidian vault, or
    /// this vault's own folders.
    func showImportAssistant() {
        sheet = .importAssistant(nil)
    }

    /// What converting the folders of this vault would make.
    func importCandidates() async -> [ImportCandidate] {
        guard let store else { return [] }
        return (try? await Task.detached(priority: .userInitiated) {
            try VaultImporter.plan(for: store)
        }.value) ?? []
    }

    /// Copies the chosen folders of a folder of notes or an Obsidian vault
    /// into this vault, as bases.
    func importNotes(
        from source: URL, bases: Set<String>, structure: VaultConverter.Structure = .everyFolder
    ) async throws -> VaultConverter.Report {
        guard let store else { throw VaultError.notADirectory(source.lastPathComponent) }
        let report = try await ImportProgress.shared.run(.copying) { progress in
            try VaultConverter.convert(source, into: store, bases: bases, structure: structure, progress: progress)
        }
        reloadSidebar()
        Task { await refreshAll() }
        return report
    }

    /// Imports a CSV file's rows as notes in a new or existing base.
    func importCSV(_ draft: CSVImportDraft) async throws -> CSVImporter.Report {
        guard let store else { throw VaultError.notADirectory(draft.fileName) }
        let file = draft.file
        let columns = draft.columns
        let destination = draft.importerDestination
        let skipsExisting = draft.skipsExisting
        let report = try await ImportProgress.shared.run(.copying) { progress in
            try CSVImporter.importFile(
                file, columns: columns, into: store, destination: destination,
                skipsExisting: skipsExisting, progress: progress)
        }
        reloadSidebar()
        Task { await refreshAll() }
        return report
    }

    /// Says in a toast what a CSV import made.
    func announceCSVImport(_ report: CSVImporter.Report, isNewBase: Bool) {
        let notes = Counts.notes(report.notes)
        if isNewBase {
            showToast(String(localized: "\(report.base) imported: \(notes)."))
        } else {
            showToast(String(localized: "\(notes) added to \(report.base)."))
        }
    }

    func applyImport(_ candidates: [ImportCandidate]) {
        guard let store else { return }
        do {
            try VaultImporter.apply(candidates, in: store)
            reloadSidebar()
            Task { await refreshAll() }
        } catch {
            show(error)
        }
    }

    /// The sidebar with the settings of each locked base open now, so it
    /// shows its notes. A closed one shows only its name and icon.
    static func revealLockedBases(_ nodes: [SidebarNode], store: VaultStore, keyring: Keyring) -> [SidebarNode] {
        nodes.map { node in
            var node = node
            if node.kind == .lockedBase, let key = keyring.key(for: node.lock?.key.id),
               let header = try? Locker(store: store, key: key).header(ofLockedBase: node.url) {
                node.config = header.config
                node.itemCount = (try? store.itemFiles(inBase: node.url).filter { $0.kind == .locked }.count) ?? 0
            }
            node.children = revealLockedBases(node.children, store: store, keyring: keyring)
            return node
        }
    }
}
