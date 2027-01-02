import Foundation
import Observation
import SwiftUI
import VaultKit

/// Runs file work off the main actor. VaultKit reads and writes through
/// `NSFileCoordinator`, which can wait on iCloud, so none of it should run
/// on the main thread.
func runInBackground<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
    try await Task.detached(priority: .userInitiated) { try body() }.value
}

/// What the app asks the user when an action needs the vault key.
enum EncryptionPrompt: String, Identifiable {
    case setUp
    case enterRecoveryKey

    var id: String { rawValue }
}

/// The state of the open vault on iPhone: bases, iCloud status and, while
/// unlocked, the vault key. The notes themselves live in the same in-memory
/// `VaultSession` as on the Mac; all file work runs off the main thread.
@MainActor
@Observable
final class MobileModel {
    private(set) var session: VaultSession?
    private(set) var store: VaultStore?
    var sidebar: [SidebarNode] = [] {
        didSet {
            basesByID = Dictionary(sidebar.flatMap(\.allBases).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }
    /// The sidebar's bases by id, kept with it, for `node(id:)`.
    @ObservationIgnored private(set) var basesByID: [String: SidebarNode] = [:]
    var vaultConfig = VaultConfig()
    /// Every image in the vault by lowercased file name, for covers that
    /// name a file in `[[cover.png]]`.
    private(set) var imageFiles: [String: URL] = [:] {
        didSet { imageURLs = [:] }
    }
    @ObservationIgnored var imageURLs: [String: URL?] = [:]
    /// Bases renamed while open, by their old id, so their screens follow.
    var renamedBases: [String: String] = [:]
    /// Renaming a base, picking its icon or confirming its trashing, asked
    /// over the app from a base's menus.
    var basePrompt: BasePrompt?
    var recentItems: [BaseItem] { session?.recent ?? [] }
    private(set) var syncStatus = SyncStatus()
    /// The most files waiting at once since iCloud began bringing the
    /// vault down, so the download shows how far it has gone; 0 once
    /// everything is here.
    private(set) var syncPeak = 0
    /// Conflict copies made by the last sync pass, shown once in a banner.
    var conflictNotice: [String] = []
    /// A note's history, or its conflict, over the app.
    var noteSheet: NoteSheet?
    var errorMessage: String?
    private(set) var isOpening = false
    /// Moving from the open vault to another, so the tabs give way to a
    /// spinner rather than the welcome screen.
    var isSwitching = false
    /// The vaults the Home switcher moves between, in the order first
    /// opened, and the one open now.
    var vaults: [SavedVault] = VaultList.load() {
        didSet { VaultList.save(vaults) }
    }
    var currentVaultID: UUID?
    /// The base opened last, in whichever vault.
    var lastOpened = ShareSettings.lastOpened
    /// The chat, and the vault's chats.
    let chat = ChatSession()
    private(set) var chats: ChatLibrary?
    /// Settings › AI, opened from the chat to connect a model.
    var showsAISettings = false
    /// The chat's panel.
    var showsChat = false
    /// The Options panel, under its button.
    let options = OptionsSheet()
    /// The bar, folded as a page scrolls down.
    let dockFold = DockFold()
    /// The tab in front, and where it is: the page the chat is about.
    var tab = SnapshotMode.tab
    var pages = PageTabs(path: SnapshotMode.path)
    /// The bases and notes renamed or moved since the vault opened.
    var moves: [(old: String, new: String)] = []
    /// The note just made, whose page opens with the keyboard on its title:
    /// already read, so it slides in whole.
    @ObservationIgnored var madeNote: (path: String, document: NoteDocument?)?
    /// The title being typed on a note's page and not its name yet: the
    /// page's menu is used without the field losing the keyboard.
    @ObservationIgnored var typedTitle: (url: URL, title: String)?
    /// A note to show on Home, by its path: one "Agate" in Share saved
    /// and asked to open (`openSharedNote`). Home opens it and clears it.
    var openRequest: String?
    /// Bumped whenever files may have changed, so open screens re-read.
    var changeCount = 0

    var showsSettings = false
    /// The 24-word entry, opened straight from a locked base or note.
    var showsRecoveryEntry = false
    /// What the last import did, shown once over the app.
    var importReport: VaultConverter.Report?
    #if DEBUG
    /// The CSV import sheet opened directly for snapshots.
    var snapshotCSV: CSVImportPresentation?
    #endif
    var encryptionPrompt: EncryptionPrompt?

    // MARK: Security state (memory only)

    /// The keys of the notes, files and bases unlocked now, each on its
    /// own. Dropped when the app goes to the background. The vault key
    /// itself is never kept: Face ID gives it for each unlock.
    /// Set only through unlock and relock, in MobileModel+Security.
    var keyring = Keyring() {
        didSet {
            session?.setKeyring(keyring)
            if !oldValue.ids.isSubset(of: keyring.ids) { forgetPictures() }
        }
    }
    /// The settings of the locked bases unlocked now, by id.
    var unlockedBases: [String: BaseConfig] = [:]
    /// Whether the whole app is behind the Face ID screen.
    var isAppLocked = false
    var requiresAuthentication: Bool = UserDefaults.standard.bool(forKey: "requireAuthentication") {
        didSet { UserDefaults.standard.set(requiresAuthentication, forKey: "requireAuthentication") }
    }

    /// Light, dark, or as the system, from Settings.
    var appearance: AppAppearance = .saved {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "appearance")
            AppGroup.shareLook()
            appearance.apply()
        }
    }
    /// The accent color, from Settings.
    var accent: AccentChoice = .saved {
        didSet {
            UserDefaults.standard.set(accent.rawValue, forKey: "accentColor")
            AppGroup.shareLook()
            accent.apply()
            appIcon.apply(accent: accent)
        }
    }
    /// Boring Mode, from Settings: a plain white or black page, or, off,
    /// one tinted with the accent (`PageTint`).
    var isBoring: Bool = PageTint.savedBoring {
        didSet {
            UserDefaults.standard.set(isBoring, forKey: "boringMode")
            AppGroup.shareLook()
            PageTint.isBoring = isBoring
        }
    }
    /// The Home Screen's icon, from Settings: the accent's pebble unless
    /// one is picked.
    var appIcon: AppIconChoice = .saved {
        didSet {
            appIcon.save()
            appIcon.apply(accent: accent)
        }
    }
    /// The message after a deletion or a move, with Undo.
    var toast: Toast?
    /// Cards in a row of each Cards view on this iPhone, by base and view.
    var phoneCardsPerRow: [String: Int] = UserDefaults.standard.dictionary(forKey: "cardsPerRow") as? [String: Int] ?? [:] {
        didSet { UserDefaults.standard.set(phoneCardsPerRow, forKey: "cardsPerRow") }
    }
    /// Columns on screen at once of each Kanban view on this iPhone, by
    /// base and view.
    var phoneColumnsPerScreen: [String: Int] = UserDefaults.standard.dictionary(forKey: "columnsPerScreen") as? [String: Int] ?? [:] {
        didSet { UserDefaults.standard.set(phoneColumnsPerScreen, forKey: "columnsPerScreen") }
    }
    /// The open view of each base, remembered across launches.
    var selectedViewIDs: [String: String] = UserDefaults.standard.dictionary(forKey: "selectedViews") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(selectedViewIDs, forKey: "selectedViews") }
    }

    @ObservationIgnored private var monitor: SyncMonitor?
    /// Hears of the files iCloud and other apps change in the vault while
    /// the app is on screen.
    @ObservationIgnored private var presenter: FolderPresenter?
    @ObservationIgnored private var accessedURL: URL?
    @ObservationIgnored private var shownConflicts: Set<String> = []
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var promptsOnActive = false
    @ObservationIgnored private var wasInBackground = false
    /// Whether each note shown is still coming down from iCloud, one flag
    /// per note: a file that arrives redraws its own row only.
    @ObservationIgnored private var pendingFlags: [String: PendingFlag] = [:]
    /// The files coming down, read by the rows without observing the
    /// whole sync status.
    @ObservationIgnored private var pendingNow: Set<String> = []

    var isVaultOpen: Bool { store != nil }
    /// Whether a locked note, file or base is open now.
    var isUnlocked: Bool { !keyring.isEmpty }
    var vaultName: String { currentVault?.name ?? store?.name ?? "" }
    var currentVault: SavedVault? { vaults.first { $0.id == currentVaultID } }

    // MARK: Opening

    func restoreLastVault() async {
        guard store == nil else { return }
        if vaults.isEmpty, let legacy = VaultBookmarks.takeLegacy() {
            vaults = [legacy]
            VaultList.lastID = legacy.id
        }
        guard let vault = vaults.first(where: { $0.id == VaultList.lastID }), let scope = vault.scope() else { return }
        await open(scope: scope, subpath: vault.subpath, creating: false)
    }

    /// Opens a vault folder picked in the Files browser.
    func openPicked(_ url: URL) async {
        await open(scope: url, subpath: "", creating: false)
    }

    /// Creates a vault named `name` in the picked folder, inside a "Agate"
    /// folder unless the picked folder is already one.
    func createVault(named name: String, in parent: URL) async {
        let clean: String
        do {
            clean = try VaultStore.sanitize(name)
        } catch {
            show(error)
            return
        }
        let subpath = parent.lastPathComponent == "Agate" ? clean : "Agate/" + clean
        await open(scope: parent, subpath: subpath, creating: true)
    }

    func open(scope: URL, subpath: String, creating: Bool) async {
        closeVault()
        isOpening = true
        defer { isOpening = false }
        let accessing = scope.startAccessingSecurityScopedResource()
        let root = SavedVault.root(of: scope, subpath: subpath)
        do {
            let store: VaultStore = try await Task.detached(priority: .userInitiated) { () async throws -> VaultStore in
                if creating { return try VaultStore.create(at: root) }
                await VaultBookmarks.waitForVaultConfig(at: root)
                return try VaultStore(root: root)
            }.value
            if accessing { accessedURL = scope }
            rememberVault(scope: scope, subpath: subpath, root: root)
            install(store)
        } catch {
            if accessing { scope.stopAccessingSecurityScopedResource() }
            show(error)
        }
    }

    func closeVault() {
        savePages()
        flushDocuments()
        relock()
        monitor?.stop()
        monitor = nil
        presenter?.stop()
        presenter = nil
        store = nil
        session = nil
        // Its pages and its chats go with it.
        pages = PageTabs()
        chat.startNew()
        chats = nil
        moves = []
        renamedBases = [:]
        basePrompt = nil
        madeNote = nil
        typedTitle = nil
        // Its Undo is for this vault's files.
        toast = nil
        sidebar = []
        imageFiles = [:]
        vaultConfig = VaultConfig()
        syncStatus = SyncStatus()
        syncPeak = 0
        pendingFlags = [:]
        pendingNow = []
        reloadTask?.cancel()
        conflictNotice = []
        shownConflicts = []
        accessedURL?.stopAccessingSecurityScopedResource()
        accessedURL = nil
        currentVaultID = nil
    }

    /// Closes the vault, back to the welcome screen, which lists it with
    /// the others to open again.
    func closeToWelcome() {
        closeVault()
        VaultList.lastID = nil
    }

    private func install(_ store: VaultStore) {
        let index: SearchIndex
        do {
            let location = SearchIndex.defaultLocation(forVault: store.root)
            index = try SearchIndex(url: location)
            SearchIndex.removeStale(besides: location)
            NoteHistory.keepsVersions = true
            NoteHistory(store: store).removeExpired()
        } catch {
            guard let memory = try? SearchIndex(url: nil) else { return show(error) }
            index = memory
        }
        self.store = store
        restorePages()
        let session = VaultSession(store: store, index: index)
        session.onEvent = { [weak self] event in self?.noteEvent(event) }
        self.session = session
        // Kept by the vault's place, as its index is.
        chats = ChatLibrary(spaceID: SearchIndex.defaultLocation(forVault: store.root).deletingPathExtension().lastPathComponent)
        Task {
            // Older vaults kept bases in group folders: they come to the
            // top of the vault, each in the category of its folder.
            do {
                try await runInBackground { _ = try store.bringBasesToTop() }
            } catch {
                show(error)
            }
            await reloadSidebar(countingNotes: true)
            await session.start(bases: allBases)
            guard self.session === session else { return }
            // iCloud is asked about every file once the notes show, not
            // while the index reads the same folders.
            monitor?.start()
            // Deleted notes go to the Files app’s Recently Deleted.
            _ = try? await runInBackground { try store.removeOldTrash() }
        }
        monitor = SyncMonitor(store: store) { [weak self] status in
            self?.syncChanged(status)
        }
        let presenter = FolderPresenter(root: store.root, onConflict: { [weak self] in self?.checkSync() }) { [weak self] paths in
            self?.filesChanged(paths)
        }
        presenter.start()
        self.presenter = presenter
    }

    // MARK: Scene phases

    func enterBackground() {
        wasInBackground = true
        savePages()
        // A suspended app's presenter would hold up other apps' writes:
        // it comes back with the app, which then reads everything again.
        presenter?.stop()
        // Queued, not waited for: the main thread is not held behind a long
        // write (links rewritten in a big vault) while iOS counts the time.
        // The background task keeps the app until the queue is empty, and
        // locked notes are sealed with the keys they were asked with.
        session?.queueSaves()
        finishWritesInBackground()
        relock(waiting: false)
        // Less memory held makes iOS less likely to close the app while it
        // is away, which would mean opening the vault again on return.
        session?.trimMemory()
        if requiresAuthentication && store != nil {
            isAppLocked = true
            promptsOnActive = true
        }
    }

    /// Asks iOS for the time to finish the writes still queued (a value
    /// set from a view, links rewritten after a rename), which it would
    /// otherwise suspend halfway.
    private func finishWritesInBackground() {
        let task = BackgroundTask()
        task.id = UIApplication.shared.beginBackgroundTask(withName: "Save notes") {
            MainActor.assumeIsolated { task.end() }
        }
        VaultSession.afterQueuedWrites {
            Task { @MainActor in task.end() }
        }
    }

    func becameActive() {
        // Files may have changed while the app was away: everything shown
        // is read again, and iCloud asked what else is coming.
        if wasInBackground, store != nil {
            presenter?.start()
            scheduleReload()
        }
        wasInBackground = false
        monitor?.poke()
        Task { await openSharedNote() }
        if promptsOnActive {
            promptsOnActive = false
            Task { await authenticateApp() }
        }
    }

    /// Lets go of what can be made again, when iOS runs short of memory.
    func trimMemory() {
        forgetPictures()
        session?.trimMemory()
    }

    /// The covers, Home's folders and the tabs' pages: a locked note may be
    /// in any of them.
    private func forgetPictures() {
        CoverCache.shared.removeAll()
        FolderPictures.shared.removeAll()
        pages.forgetPictures()
    }

    func authenticateApp() async {
        guard isAppLocked else { return }
        if await DeviceOwner.authenticate(reason: String(localized: "Unlock Agate.")) {
            isAppLocked = false
        }
    }

    // MARK: Loading

    /// Reads the bases and the vault's settings again. Their notes are
    /// counted from memory (`noteCount`), so the bases' folders are listed
    /// only with `countingNotes`, before the notes are in memory.
    func reloadSidebar(countingNotes: Bool = false) async {
        guard let store else { return }
        do {
            let loaded: ([SidebarNode], VaultConfig?) = try await runInBackground {
                try (store.sidebar(countItems: countingNotes), try? store.vaultConfig())
            }
            guard self.store === store else { return }
            sidebar = loaded.0
            // Unreadable, still coming from iCloud maybe, it leaves those
            // shown.
            if let config = loaded.1 {
                vaultConfig = config
                rememberVaultIcon()
            }
            let files = await Task.detached(priority: .utility) { store.imageFilesByName() }.value
            if self.store === store, files != imageFiles { imageFiles = files }
            await loadLockedHeaders()
        } catch {
            show(error)
        }
    }

    /// Reads the settings of the locked bases whose key is in memory.
    func loadLockedHeaders() async {
        let keyring = keyring
        guard let store, !keyring.isEmpty else {
            unlockedBases = [:]
            return
        }
        let locked = allBases.compactMap { node -> (String, URL, VaultKey)? in
            guard node.kind == .lockedBase, let key = keyring.key(for: node.lock?.key.id) else { return nil }
            return (node.id, node.url, key)
        }
        let headers: [String: BaseConfig] = (try? await runInBackground {
            var result: [String: BaseConfig] = [:]
            for (id, url, key) in locked { result[id] = try? Locker(store: store, key: key).header(ofLockedBase: url).config }
            return result
        }) ?? [:]
        guard self.keyring == keyring else { return }
        unlockedBases = headers
    }

    /// Brings a base's notes up to date with the disk. They are shown from
    /// memory meanwhile; a locked base only while unlocked.
    func loadItems(_ node: SidebarNode) async {
        guard let session, let node = openable(node) else { return }
        await session.refresh(node)
    }

    /// Checks every base against the disk, for search and Home.
    func refreshAll() async {
        await session?.refreshAll(bases: allBases.compactMap(openable))
    }

    /// Re-reads everything shown after files changed on disk.
    func reloadEverything() async {
        await reloadSidebar()
        await refreshAll()
        for node in allBases where node.kind == .lockedBase && content(of: node)?.isLoaded == true {
            await loadItems(node)
        }
        await session?.reloadOpenDocuments()
        changeCount += 1
    }

    /// Reads changed files back into their bases.
    func reloadBase(containing urls: URL...) async {
        for url in urls { await session?.refresh(file: url) }
        await session?.refreshRecent()
    }

    /// A base as the session can show it: a locked base gets its settings
    /// only while unlocked.
    func openable(_ node: SidebarNode) -> SidebarNode? {
        var node = node
        if node.kind == .lockedBase { node.config = unlockedBases[node.id] }
        return node.isOpen ? node : nil
    }

    /// Without words, all that `bounds` keep.
    func search(_ query: String, within bounds: SearchBounds = SearchBounds()) async -> [BaseItem] {
        guard let store, let index = session?.index else { return [] }
        return (try? await runInBackground {
            try index.search(query, within: bounds, in: store, limit: query.isEmpty ? 500 : 60)
        }) ?? []
    }

    /// What there is to filter by, for the search.
    func searchContents(within bounds: SearchBounds) async -> SearchContents {
        guard let index = session?.index else { return SearchContents() }
        return (try? await runInBackground { try index.contents(within: bounds, changedSince: .monthStart) }) ?? SearchContents()
    }

    // MARK: iCloud

    private func noteEvent(_ event: VaultSession.Event) {
        switch event {
        case .wrote:
            break
        case .keptCopy(let url):
            conflictNotice.append(store?.relativePath(of: url) ?? url.lastPathComponent)
            Task { await reloadSidebar() }
        case .failed(let error):
            show(error)
        }
    }

    /// Asks iCloud what else is coming, when something came from elsewhere.
    /// While files come down, a pass runs every two seconds already.
    private func checkSync() {
        guard syncStatus.isInICloud, !syncStatus.isDownloading else { return }
        monitor?.poke()
    }

    private func syncChanged(_ status: SyncStatus) {
        let previous = syncStatus
        guard status != previous || !status.conflictCopies.isEmpty else { return }
        syncStatus = status
        syncPeak = status.pending.isEmpty ? 0 : max(syncPeak, status.pending.count)
        pendingNow = status.pending
        for id in previous.pending.symmetricDifference(status.pending) {
            pendingFlags[id]?.isPending = status.pending.contains(id)
        }
        let fresh = status.conflictCopies.filter { !shownConflicts.contains($0) }
        if !fresh.isEmpty {
            shownConflicts.formUnion(fresh)
            conflictNotice = fresh
        }
        // Only what came down is read again: while a vault downloads, a
        // pass every two seconds finds a few more files.
        let arrived = previous.pending.subtracting(status.pending).union(status.conflictCopies)
        guard let store, !arrived.isEmpty else { return }
        let notes = arrived.map { store.url(forRelativePath: $0) }
        guard notes.allSatisfy(isNoteOfKnownBase) else { return scheduleReload() }
        Task {
            for note in notes { await session?.refresh(file: note) }
            await session?.refreshRecent()
            changeCount += 1
        }
    }

    /// Files changed in the vault, as the presenter heard: a note of a
    /// base already listed is read back alone, unless it is as the app wrote
    /// it; a file iCloud has still to
    /// download starts a sync pass; settings are read again only when they
    /// differ from the ones shown (the app's own writes are heard too);
    /// anything else reads everything again.
    private func filesChanged(_ paths: [String]) {
        guard let store else { return }
        var notes: [URL] = []
        var settings: [(url: URL, base: SidebarNode?)] = []
        var reloads = false
        var pokes = false
        let vaultSettings = store.vaultConfigURL.standardizedFileURL.path
        // What a lock or an unlock writes out of sight is not the vault's yet.
        for path in paths where !Locker.isInStaging(path) {
            let url = URL(fileURLWithPath: path)
            let relative = store.relativePath(of: url)
            guard relative != url.path, !relative.isEmpty else { continue }
            if VaultSync.realURL(forPlaceholder: url) != nil {
                pokes = true
            } else if path == vaultSettings {
                settings.append((url, nil))
            } else if url.lastPathComponent == VaultLayout.baseConfigFile,
                      let base = node(id: store.relativePath(of: url.deletingLastPathComponent())) {
                settings.append((url, base))
            } else if relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) {
                // Images, Finder's files, the sealed files of a base.
                continue
            } else if node(id: relative) != nil, url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                // A base's folder, for a change inside it heard on its own.
                continue
            } else if isNoteOfKnownBase(url) {
                notes.append(url)
            } else {
                reloads = true
            }
        }
        if pokes { monitor?.poke() }
        if reloads {
            if !pokes { checkSync() }
            return scheduleReload()
        }
        let shown = settings.map { ($0.url.deletingLastPathComponent(), $0.base?.config, $0.base == nil ? vaultConfig : nil) }
        guard !notes.isEmpty || !shown.isEmpty else { return }
        Task {
            let differ = (try? await runInBackground {
                shown.contains { folder, base, vault in
                    if let vault { return (try? store.vaultConfig()) != vault }
                    return (try? store.baseConfig(at: folder)) != base
                }
            }) ?? true
            if differ {
                checkSync()
                return scheduleReload()
            }
            var isChanged = false
            for note in notes {
                if await session?.refreshIfChanged(file: note) == true { isChanged = true }
            }
            if isChanged {
                checkSync()
                await session?.refreshRecent()
                changeCount += 1
            }
        }
    }

    /// Reads everything shown again, once for changes that come together.
    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await reloadEverything()
        }
    }

    /// A note, PDF or image of a base already listed, or a note in none,
    /// which can be read on its own: anything else may change the bases themselves.
    private func isNoteOfKnownBase(_ url: URL) -> Bool {
        guard let store, !url.lastPathComponent.hasPrefix("."), store.itemKind(of: url) != nil else { return false }
        // A new note changes its base's count, which the list shows.
        return item(atPath: store.relativePath(of: url)) != nil
    }

    func isPending(_ item: BaseItem) -> Bool {
        if let flag = pendingFlags[item.id] { return flag.isPending }
        let flag = PendingFlag(pendingNow.contains(item.id))
        pendingFlags[item.id] = flag
        return flag.isPending
    }

    // MARK: Errors

    func show(_ error: Error) {
        errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

/// The single vault earlier versions remembered, and waiting for a
/// vault's settings to come down from iCloud.
enum VaultBookmarks {
    private static let bookmarkKey = "vaultFolderBookmark"
    private static let subpathKey = "vaultSubpath"

    /// The vault an earlier version remembered, taken once into the list.
    static func takeLegacy() -> SavedVault? {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: bookmarkKey) else { return nil }
        let subpath = defaults.string(forKey: subpathKey) ?? ""
        defaults.removeObject(forKey: bookmarkKey)
        defaults.removeObject(forKey: subpathKey)
        var vault = SavedVault(bookmark: data, subpath: subpath, path: "")
        guard let scope = vault.scope() else { return nil }
        vault.path = SavedVault.path(of: scope, subpath: subpath)
        return vault
    }

    /// When `vault.json` is still in iCloud, downloads it before opening,
    /// so the vault is not mistaken for a new one.
    static func waitForVaultConfig(at root: URL) async {
        let folder = root.appendingPathComponent(VaultLayout.configDirectory, isDirectory: true)
        let real = folder.appendingPathComponent(VaultLayout.vaultConfigFile)
        let placeholder = folder.appendingPathComponent("." + VaultLayout.vaultConfigFile + ".icloud")
        let files = FileManager.default
        guard !files.fileExists(atPath: real.path), files.fileExists(atPath: placeholder.path) else { return }
        VaultSync.download(real)
        for _ in 0..<60 {
            if files.fileExists(atPath: real.path) { return }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
}

/// Whether one note is still coming down from iCloud, observed on its own.
@MainActor @Observable
final class PendingFlag {
    var isPending: Bool

    init(_ isPending: Bool) {
        self.isPending = isPending
    }
}

/// Time asked of iOS to finish work as the app leaves the screen, ended
/// once only.
@MainActor
private final class BackgroundTask {
    var id = UIBackgroundTaskIdentifier.invalid

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
