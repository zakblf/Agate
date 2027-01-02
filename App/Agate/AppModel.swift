import AppKit
import Observation
import SwiftUI
import VaultKit

/// The state of the open vault: the sidebar, the open base and its notes,
/// the open note, and what the window presents. Views read it; all file
/// work goes through VaultKit. Its actions live in extensions by domain:
/// bases, views, fields, notes, tabs, undo and security.
@MainActor
@Observable
final class AppModel {
    // MARK: Vault

    /// The open vault's notes, in memory; nil while no vault is open.
    private(set) var session: VaultSession?
    private(set) var store: VaultStore?
    private(set) var sidebar: [SidebarNode] = [] {
        didSet {
            basesByID = Dictionary(sidebar.flatMap(\.allBases).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }
    var vaultConfig = VaultConfig()
    /// The notes changed most recently across the vault, for Home and the
    /// palette.
    var recentItems: [BaseItem] { session?.recent ?? [] }
    /// True while the vault is indexed for the first time, so Home does not
    /// say it is empty while it is still reading the notes.
    var isIndexing: Bool { session?.isIndexing ?? false }
    /// Image files of the vault by lowercased name, so `[[dune.jpg]]` or a
    /// bare file name in an Image field finds its file wherever it is.
    private(set) var imageFiles: [String: URL] = [:] {
        didSet {
            imageURLs = [:]
            imageChanges += 1
        }
    }
    /// Image values already resolved to a file or a link.
    @ObservationIgnored var imageURLs: [String: URL?] = [:]
    /// How many times they did, for a view that keeps what it read.
    @ObservationIgnored private(set) var imageChanges = 0
    /// The chats of the open vault, for the sidebar and the chat column.
    private(set) var chats: ChatLibrary?
    private(set) var syncStatus = SyncStatus()
    /// The vaults the menu bar's Vault menu lists, in its order: the
    /// same for every vault open (`Vaults`).
    var spaces: [Space] {
        get { Vaults.shared.spaces }
        set { Vaults.shared.spaces = newValue }
    }
    /// The space of the open vault.
    var currentSpaceID: UUID?

    // MARK: Windows

    /// The main windows, each with its tabs.
    var windows: [WindowModel] = []
    /// The window in front, which the menus, the palette and the actions
    /// below act on.
    var activeWindow: WindowModel?
    /// The view last picked in each base, for windows that open it next,
    /// remembered across launches.
    /// Sorts tried on a view and not yet saved to it, by base and view:
    /// the view shows them until Update View writes them or they are put
    /// back. Only in memory.
    var unsavedSorts: [UnsavedSortKey: [SortRule]?] = [:]
    @ObservationIgnored var preferredViewIDs: [String: String] = UserDefaults.standard.dictionary(forKey: "selectedViews") as? [String: String] ?? [:]
    @ObservationIgnored var saveTask: Task<Void, Never>?
    /// Opens a note in its own window; set by the main window, since menus
    /// cannot reach the scene's `openWindow`.
    /// Where the notes and bases renamed or moved went, for the notes open
    /// in a window of their own.
    var movedNotes: [String: String] = [:]
    @ObservationIgnored var openNoteWindow: @MainActor (String) -> Void = { _ in }
    /// While the app quits, closing windows must not close their tabs.
    @ObservationIgnored var isTerminating = false
    @ObservationIgnored var keyMonitor: Any?
    /// Keeps the pointer from the page under a floating window.
    @ObservationIgnored var pointerMonitor: Any?
    /// Opens the vault once the window made for it shows, so its tabs
    /// come back in that window (`Vaults.openInNewWindow`).
    @ObservationIgnored var openOnceShown: (() -> Void)?

    /// A short message at the bottom of the front window, with Undo.
    var toast: Toast?
    var errorMessage: String?
    /// Names of notes iCloud had two versions of, both kept.
    var conflictNotice: String?
    /// A copy kept by the last conflict, to compare with its note.
    @ObservationIgnored var conflictCopy: URL?

    // MARK: Undo

    @ObservationIgnored weak var undoManager: UndoManager?
    @ObservationIgnored var toastTask: Task<Void, Never>?

    // MARK: Security

    /// The keys of the notes, files and bases unlocked now, each on its
    /// own: only in memory. The vault key itself is never kept; Touch ID
    /// gives it for each unlock.
    var keyring = Keyring() {
        didSet {
            session?.setKeyring(keyring)
            if !oldValue.ids.isSubset(of: keyring.ids) {
                CoverCache.shared.removeAll()
                NoteFaceCache.removeAll()
                FolderPictures.shared.removeAll()
            }
        }
    }
    // The app's lock and look are the same for every vault open: they
    // live in `Vaults`.

    /// The whole app is behind Touch ID until the user unlocks it.
    var isAppLocked: Bool {
        get { Vaults.shared.isAppLocked }
        set { Vaults.shared.isAppLocked = newValue }
    }
    /// Touch ID is being asked to open the app: each locked window asks as
    /// it shows, and only one prompt should come up.
    var isUnlockingApp: Bool {
        get { Vaults.shared.isUnlockingApp }
        set { Vaults.shared.isUnlockingApp = newValue }
    }
    /// Ask for Touch ID or the password when Agate opens.
    var requiresAppUnlock: Bool {
        get { Vaults.shared.requiresAppUnlock }
        set { Vaults.shared.requiresAppUnlock = newValue }
    }
    /// Whether the open vault reopens its tabs at launch, from Settings ›
    /// Vault; without it, the vault opens on Home. Kept for each vault.
    var restoresTabs = true
    /// Light, dark, or as the system, from Settings.
    var appearance: AppAppearance {
        get { Vaults.shared.appearance }
        set { Vaults.shared.appearance = newValue }
    }
    /// The accent color, from Settings.
    var accent: AccentChoice {
        get { Vaults.shared.accent }
        set { Vaults.shared.accent = newValue }
    }
    /// Boring Mode, from Settings: a plain white or black page, or, off,
    /// one tinted with the accent (`PageTint`).
    var isBoring: Bool {
        get { Vaults.shared.isBoring }
        set { Vaults.shared.isBoring = newValue }
    }
    /// The Dock's icon, from Settings: the accent's pebble unless one is
    /// picked.
    var appIcon: AppIconChoice {
        get { Vaults.shared.appIcon }
        set { Vaults.shared.appIcon = newValue }
    }
    @ObservationIgnored var pendingKeyAction: ((VaultKey) throws -> Void)?
    @ObservationIgnored var lastActivity = Date()
    @ObservationIgnored var idleTask: Task<Void, Never>?
    @ObservationIgnored var activityMonitor: Any?
    @ObservationIgnored var absenceObservers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    // MARK: Caches and services

    /// Every base by id, kept with the sidebar so lookups stay cheap.
    @ObservationIgnored private(set) var basesByID: [String: SidebarNode] = [:]
    var index: SearchIndex? { session?.index }
    /// Saves made by the app itself, so the watcher does not reload the open
    /// note under the user's cursor.
    @ObservationIgnored var ownWrites: [String: Date] = [:]
    @ObservationIgnored private var watcher: VaultWatcher?
    @ObservationIgnored private var syncMonitor: SyncMonitor?
    @ObservationIgnored private var accessedURL: URL?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    /// The files changed on disk since the last pass read them back.
    @ObservationIgnored private var changedPaths: Set<String> = []

    var isVaultOpen: Bool { store != nil }
    /// Where the welcome screen stands, for the toolbar's arrows while no
    /// vault is open.
    let welcomeSteps = WelcomeSteps()

    // MARK: The front window

    // What the front window shows, for the menus, the palette and the
    // actions they start. A window's own views read their window instead.

    var selectedBaseID: String? {
        get { activeWindow?.selectedBaseID }
        set { activeWindow?.selectedBaseID = newValue }
    }
    var selectedItemID: String? {
        get { activeWindow?.selectedItemID }
        set { activeWindow?.selectedItemID = newValue }
    }
    var isNoteExpanded: Bool {
        get { activeWindow?.isNoteExpanded ?? false }
        set { activeWindow?.isNoteExpanded = newValue }
    }
    var sheet: AppSheet? {
        get { activeWindow?.sheet }
        set { activeWindow?.sheet = newValue }
    }
    var isSearchPresented: Bool {
        get { activeWindow?.isSearchPresented ?? false }
        set { activeWindow?.isSearchPresented = newValue }
    }
    var isSidebarVisible: Bool {
        get { activeWindow?.isSidebarVisible ?? true }
        set { activeWindow?.isSidebarVisible = newValue }
    }
    var isFilterPanelOpen: Bool {
        get { activeWindow?.isFilterPanelOpen ?? false }
        set { activeWindow?.isFilterPanelOpen = newValue }
    }
    var selectedBase: SidebarNode? { activeWindow?.selectedBase }
    var selectedItem: BaseItem? { activeWindow?.selectedItem }
    var items: [BaseItem] { activeWindow?.items ?? [] }
    var currentView: ViewConfig? { activeWindow?.currentView }
    var visibleItems: [BaseItem] { activeWindow?.visibleItems ?? [] }

    func selectView(_ id: String) {
        activeWindow?.selectView(id)
    }

    /// Remembers the view picked in a base, for the windows that open it
    /// next and the next launch.
    func rememberView(_ id: String, for baseID: String) {
        guard preferredViewIDs[baseID] != id else { return }
        preferredViewIDs[baseID] = id
        windowPlacesChanged()
    }

    /// An item as it is now in memory, by its path.
    func currentItem(id: String) -> BaseItem? {
        session?.content(of: (id as NSString).deletingLastPathComponent).items.first { $0.id == id }
    }

    /// The bases the windows show.
    var shownBases: [SidebarNode] {
        var seen = Set<String>()
        return windows.compactMap(\.selectedBase).filter { seen.insert($0.id).inserted }
    }

    /// A base by its path.
    func base(id: String) -> SidebarNode? {
        // `basesByID` is not observed; reading the sidebar makes views
        // follow its changes.
        _ = sidebar
        return basesByID[id]
    }

    // MARK: Opening

    func restoreLastVault() {
        guard let url = VaultBookmarks.restore() else { return }
        open(url, saveBookmark: false)
    }

    func open(_ url: URL, saveBookmark: Bool = true) {
        // A vault is open once: its window comes to the front instead.
        if let other = Vaults.shared.model(at: url), other !== self {
            return other.bringToFront()
        }
        openStore(at: url, saveBookmark: saveBookmark) { try VaultStore(root: url) }
    }

    func create(at url: URL) {
        openStore(at: url) { try VaultStore.create(at: url) }
    }

    private func openStore(at url: URL, saveBookmark: Bool = true, _ make: () throws -> VaultStore) {
        closeVault()
        Perf.mark("Open: start")
        let accessing = url.startAccessingSecurityScopedResource()
        do {
            let store = try make()
            Perf.mark("Open: store ready")
            if accessing { accessedURL = url }
            if saveBookmark { VaultBookmarks.save(url) }
            install(store)
            rememberSpace(at: url)
            RecentVaults.note(url)
            Vaults.shared.saveOpenVaults()
        } catch {
            if accessing { url.stopAccessingSecurityScopedResource() }
            show(error)
        }
    }

    func closeVault() {
        session?.flushDocuments()
        // What was deleted can no longer be put back.
        store?.trashSetAside()
        watcher?.stop()
        watcher = nil
        syncMonitor?.stop()
        syncMonitor = nil
        syncStatus = SyncStatus()
        reloadTask?.cancel()
        changedPaths = []
        saveTabs()
        unsavedSorts = [:]
        keyring = Keyring()
        store = nil
        vaultConfig = VaultConfig()
        currentSpaceID = nil
        session = nil
        chats = nil
        sidebar = []
        imageFiles = [:]
        movedNotes = [:]
        conflictNotice = nil
        conflictCopy = nil
        for window in windows { window.reset() }
        toast = nil
        accessedURL?.stopAccessingSecurityScopedResource()
        accessedURL = nil
    }

    private func install(_ store: VaultStore) {
        let index: SearchIndex
        do {
            let location = SearchIndex.defaultLocation(forVault: store.root)
            index = try SearchIndex(url: location)
            Perf.mark("Open: index opened")
            SearchIndex.removeStale(besides: location)
            NoteHistory.keepsVersions = true
            NoteHistory(store: store).removeExpired()
            Perf.mark("Open: old versions removed")
        } catch {
            guard let memory = try? SearchIndex(url: nil) else { return show(error) }
            index = memory
        }
        self.store = store
        // Older vaults kept bases in group folders: they come to the top
        // of the vault, each in the category of its folder.
        var moved: [(from: String, to: String)] = []
        do {
            moved = try store.bringBasesToTop()
        } catch {
            show(error)
        }
        Perf.mark("Open: bases in place")
        let session = VaultSession(store: store, index: index)
        session.onEvent = { [weak self] event in self?.noteEvent(event) }
        self.session = session
        // Kept by the vault's place, as its index is.
        chats = ChatLibrary(spaceID: SearchIndex.defaultLocation(forVault: store.root).deletingPathExtension().lastPathComponent)
        reloadSidebar()
        Perf.mark("Open: sidebar read")
        restoreTabs()
        Perf.mark("Open: tabs restored")
        for move in moved {
            remapPaths(from: move.from, to: move.to)
        }
        let bases = openBases
        Task {
            await session.start(bases: bases)
            guard self.session === session else { return }
            // iCloud is asked about every file once the notes show, not
            // while the index reads the same folders.
            syncMonitor?.start()
        }
        refreshImageFiles()
        let watcher = VaultWatcher(root: store.root) { [weak self] paths in
            self?.filesChanged(paths, checksSync: true)
        }
        watcher.start()
        self.watcher = watcher
        // The watcher hears of files iCloud adds or changes, so the whole
        // vault is listed only then, and every few minutes in case.
        let monitor = SyncMonitor(store: store) { [weak self] status in
            self?.syncChanged(status)
        }
        syncMonitor = monitor
        // Deleted notes now go to the system's Trash, and what was set aside
        // for Undo before the vault last closed goes there too.
        Task.detached(priority: .background) {
            try? store.removeOldTrash()
            store.trashSetAside()
        }
        if sidebar.allSatisfy({ $0.allBases.isEmpty }) {
            offerImport(onlyIfFound: true)
        }
        Perf.mark("Open: done on the main thread")
    }

    private func noteEvent(_ event: VaultSession.Event) {
        switch event {
        case .wrote(let url):
            ownWrites[url.path] = Date()
        case .keptCopy(let url):
            ownWrites[url.path] = Date()
            reloadSidebar()
            conflictCopy = url
            conflictNotice = store?.title(of: url)
        case .failed(let error):
            show(error)
        }
    }

    /// Asks iCloud for what changed in the folder, unless files are
    /// already coming down and checked every two seconds.
    func checkSync() {
        guard syncStatus.isInICloud, !syncStatus.isDownloading else { return }
        syncMonitor?.poke()
    }

    private func syncChanged(_ status: SyncStatus) {
        guard status != syncStatus || !status.conflictCopies.isEmpty else { return }
        let arrived = syncStatus.pending.subtracting(status.pending)
        syncStatus = status
        if !status.conflictCopies.isEmpty {
            conflictCopy = status.conflictCopies.first.flatMap { store?.url(forRelativePath: $0) }
            conflictNotice = status.conflictCopies.map { ($0 as NSString).lastPathComponent }.joined(separator: "\n")
        }
        // Files that came down and copies kept of a conflict are read back
        // with the watcher's changes, in the same pass: a note alone
        // re-reads only itself.
        let changed = arrived.union(status.conflictCopies)
        guard let store, !changed.isEmpty else { return }
        filesChanged(changed.map { store.url(forRelativePath: $0).path })
    }

    // MARK: Loading

    func reloadSidebar() {
        guard let store else { return }
        do {
            // Counts come from the notes in memory (`noteCount`), so the
            // bases are not listed here on the main thread.
            var nodes = try store.sidebar(countItems: false)
            if !keyring.isEmpty {
                nodes = Self.revealLockedBases(nodes, store: store, keyring: keyring)
            }
            // Assigned only when they changed: every view that reads them
            // is drawn again, and the image cache is kept.
            if nodes != sidebar { sidebar = nodes }
            // Unreadable, still coming from iCloud maybe, it leaves those
            // shown.
            if let config = try? store.vaultConfig() {
                if config != vaultConfig { vaultConfig = config }
                rememberVaultIcon()
            }
            // A base that is gone, deleted here or elsewhere, leaves Home.
            for window in windows {
                if let id = window.selectedBaseID, basesByID[id] == nil { window.openHome() }
            }
        } catch {
            show(error)
        }
    }

    /// Puts a base's new settings in the sidebar without reading the vault
    /// again: changing a view or a column touches only its own base.
    func replaceConfig(_ config: BaseConfig, ofBase id: String) {
        func patched(_ nodes: [SidebarNode]) -> [SidebarNode] {
            nodes.map { node in
                var node = node
                if node.id == id {
                    node.config = config
                } else if !node.children.isEmpty {
                    node.children = patched(node.children)
                }
                return node
            }
        }
        sidebar = patched(sidebar)
    }

    /// Checks the bases the windows show against the disk, after a change
    /// made here or elsewhere. Their notes are already on screen from
    /// memory; only what changed is patched in.
    func reloadItems() async {
        guard let session else { return }
        for base in shownBases {
            await session.refresh(base)
        }
        // A note that is gone closes.
        for window in windows {
            if let id = window.selectedItemID, window.loadedBaseID != nil, !window.items.contains(where: { $0.id == id }) {
                window.selectedItemID = nil
            }
        }
    }

    /// Reads a base's folder the first time a window shows it, or again
    /// when it was not checked for a minute; changes in between come from
    /// the watcher. Its notes stay on screen meanwhile.
    func loadIfNeeded(_ base: SidebarNode) {
        guard let session else { return }
        Task { await session.refresh(base, ifOlderThan: 60) }
    }

    /// Checks every base against the disk in the background, for search,
    /// Home and the bases not open yet.
    func refreshAll() async {
        guard let session else { return }
        await session.refreshAll(bases: openBases)
    }

    /// Refreshes Home's recent notes from the index as it is.
    func refreshRecent() async {
        await session?.refreshRecent()
    }

    /// The number of notes of a base: from memory once its notes are
    /// known, so badges follow every change without listing folders.
    func noteCount(of node: SidebarNode) -> Int {
        guard let session else { return node.itemCount }
        let content = session.content(of: node.id)
        return content.isLoaded ? content.items.count : node.itemCount
    }

    /// The notes of every base open.
    var openNoteCount: Int { openBases.reduce(0) { $0 + noteCount(of: $1) } }

    /// The notes that match `query`, searched off the main thread, as the
    /// palette asks while one types. Without words, all that `bounds` keep.
    func search(_ query: String, within bounds: SearchBounds = SearchBounds()) async -> [BaseItem] {
        guard let store, let index = session?.index else { return [] }
        return await Task.detached(priority: .userInitiated) {
            (try? index.search(query, within: bounds, in: store, limit: query.isEmpty ? 500 : 60)) ?? []
        }.value
    }

    /// What there is to filter by, for the search.
    func searchContents(within bounds: SearchBounds) async -> SearchContents {
        guard let index = session?.index else { return SearchContents() }
        return await Task.detached(priority: .userInitiated) {
            (try? index.contents(within: bounds, changedSince: .monthStart)) ?? SearchContents()
        }.value
    }

    func refreshImageFiles() {
        guard let store else { return }
        Task {
            let files = await Task.detached(priority: .utility) { store.imageFilesByName() }.value
            if self.store === store, files != imageFiles { imageFiles = files }
        }
    }

    /// Reads back files changed on disk by something other than Agate.
    /// From the watcher, they may also be iCloud's: it is asked what
    /// else is coming.
    private func filesChanged(_ paths: [String], checksSync: Bool = false) {
        let now = Date()
        ownWrites = ownWrites.filter { now.timeIntervalSince($0.value) < 2 }
        // What a lock or an unlock writes out of sight is not the vault's yet.
        let fresh = paths.filter { ownWrites[$0] == nil && !Locker.isInStaging($0) }
        guard !fresh.isEmpty else { return }
        if checksSync { checkSync() }
        // Kept until the pass runs: changes reported meanwhile join it.
        changedPaths.formUnion(fresh)
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let session, let store else { return }
            let external = Array(changedPaths)
            changedPaths = []
            let notes = external.map { URL(fileURLWithPath: $0) }.filter { isNoteFile($0, in: store) }
            if notes.count == external.count {
                // Only notes changed: re-read those, nothing else.
                let counts = Set(notes.filter { !FileManager.default.fileExists(atPath: $0.path) || !isKnown($0, in: store) }
                    .map { store.relativePath(of: $0.deletingLastPathComponent()) })
                for note in notes { await session.refresh(file: note) }
                if !counts.isEmpty { reloadSidebar() }
                if notes.contains(where: { ItemKind.isImage($0) }) { refreshImageFiles() }
                await refreshRecent()
            } else {
                reloadSidebar()
                await reloadItems()
                await refreshAll()
                await session.reloadOpenDocuments(at: Set(external))
                refreshImageFiles()
            }
            NotificationCenter.default.post(name: .vaultFilesChanged, object: nil, userInfo: ["paths": external])
        }
    }

    /// A visible note, PDF or image directly inside an open base, or a note
    /// in none.
    private func isNoteFile(_ url: URL, in store: VaultStore) -> Bool {
        guard !url.lastPathComponent.hasPrefix("."), let kind = store.itemKind(of: url) else { return false }
        let baseID = store.relativePath(of: url.deletingLastPathComponent())
        return baseID.isEmpty ? kind == .note : base(id: baseID)?.kind == .base
    }

    private func isKnown(_ url: URL, in store: VaultStore) -> Bool {
        let baseID = store.relativePath(of: url.deletingLastPathComponent())
        let id = store.relativePath(of: url)
        return session?.content(of: baseID).items.contains { $0.id == id } ?? false
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func show(_ error: Error) {
        errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

/// The floating windows a window can show, one at a time.
enum AppSheet: Identifiable {
    case name(NamePrompt)
    case encryptionSetUp
    case recoveryEntry
    case recoveryWords([String])
    /// The import sheet: at the preview of this vault's folders, or
    /// at its first step when nil.
    case importAssistant([ImportCandidate]?)
    /// What an import did and left behind, from its toast's Details.
    case importReport(VaultConverter.Report)
    /// A note's past versions.
    case versionHistory(URL)
    /// A note and the copies its conflicts left, to merge.
    case conflict(URL)
    #if DEBUG
    /// The CSV import page opened directly for snapshots.
    case csvImport(CSVImportDraft)
    #endif

    var id: String {
        switch self {
        case .name(let prompt): "name-" + prompt.id
        case .encryptionSetUp: "encryption"
        case .recoveryEntry: "recovery-entry"
        case .recoveryWords: "recovery-words"
        case .importAssistant: "import"
        case .importReport: "import-report"
        case .versionHistory(let url): "history-" + url.path
        case .conflict(let url): "conflict-" + url.path
        #if DEBUG
        case .csvImport(let draft): "csv-import-" + draft.id.uuidString
        #endif
        }
    }
}

extension Notification.Name {
    static let vaultFilesChanged = Notification.Name("AgateVaultFilesChanged")
}

/// Remembers the last vault across launches with a security-scoped bookmark,
/// which the sandbox requires to reopen a folder the user picked.
enum VaultBookmarks {
    private static let key = "lastVaultBookmark"

    static func save(_ url: URL) {
        guard let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Forgets the last vault: the next launch opens on the welcome screen.
    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    static func restore() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
        else { return nil }
        if stale { save(url) }
        return url
    }
}
