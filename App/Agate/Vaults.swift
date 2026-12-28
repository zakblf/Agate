import AppKit
import Observation
import SwiftUI
import VaultKit

/// Every vault open in Agate, as Obsidian does: each one has its own model
/// and its own windows, side by side. What they share lives here: the
/// list of vaults, the app's look, and its lock. The menus, Settings and
/// the palette act on the vault of the main window in front.
@MainActor
@Observable
final class Vaults {
    static let shared = Vaults()

    /// One model a vault, and the window on the welcome screen.
    private(set) var models: [AppModel] = []
    /// The model of the main window in front, or of the last one that was.
    private(set) var front: AppModel

    /// Models whose window is asked for and not drawn yet.
    @ObservationIgnored private var waiting: [AppModel] = []
    /// Models given to a window that has not shown yet: none other takes them.
    @ObservationIgnored private var claimed: [AppModel] = []
    /// Opens a main window; set by the first one, since the Dock's menu
    /// cannot reach the scene's `openWindow`.
    @ObservationIgnored var openMainWindow: @MainActor () -> Void = {}
    /// Opens a main window when none is open yet; set by the menus.
    @ObservationIgnored var openFirstWindow: @MainActor () -> Void = {}
    @ObservationIgnored private var didStart = false
    /// Folders asked for by the Finder or the Dock before the first window
    /// started the app: opened once it has.
    @ObservationIgnored private var pendingFolders: [URL] = []
    /// A page sent by the browser extension came before the first window.
    @ObservationIgnored private var isWaitingToOpen = false
    /// AppKit has finished launching Agate. A folder it was opened for
    /// from the Dock comes by then, after the first window starts: that
    /// vault opens alone, not the ones open when Agate quit.
    @ObservationIgnored private var didFinishLaunching = false
    /// The vaults to open once both the first window and AppKit are ready.
    @ObservationIgnored private var restoreOnceLaunched: (() -> Void)?
    @ObservationIgnored private(set) var isRestored = false
    /// The menu bar's Base and Note menus.
    @ObservationIgnored private var menuBarMenus: MenuBarMenus?

    // MARK: Shared by every vault

    /// The vaults the menu bar's Vault menu and the Dock list, in order.
    var spaces: [Space] = [] {
        didSet { SpaceList.save(spaces) }
    }
    /// Light, dark, or as the system, from Settings.
    var appearance: AppAppearance = .saved {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "appearance")
            appearance.apply()
            appIcon.apply(accent: accent)
        }
    }
    /// The accent color, from Settings.
    var accent: AccentChoice = .saved {
        didSet {
            UserDefaults.standard.set(accent.rawValue, forKey: "accentColor")
            accent.apply()
            appIcon.apply(accent: accent)
        }
    }
    /// Boring Mode, from Settings.
    var isBoring: Bool = PageTint.savedBoring {
        didSet {
            UserDefaults.standard.set(isBoring, forKey: "boringMode")
            PageTint.apply(isBoring: isBoring)
        }
    }
    /// The Dock's icon, from Settings.
    var appIcon: AppIconChoice = .saved {
        didSet {
            appIcon.save()
            appIcon.apply(accent: accent)
        }
    }
    /// Ask for Touch ID or the password when Agate opens.
    var requiresAppUnlock: Bool = UserDefaults.standard.bool(forKey: "requiresAppUnlock") {
        didSet { UserDefaults.standard.set(requiresAppUnlock, forKey: "requiresAppUnlock") }
    }
    /// Every window is behind Touch ID until the user unlocks Agate.
    var isAppLocked = false
    /// Touch ID is being asked to open the app: one prompt for all windows.
    @ObservationIgnored var isUnlockingApp = false

    private init() {
        let first = AppModel()
        models = [first]
        front = first
    }

    // MARK: Launch and quit

    /// Once, as the first window shows: the Dock's icon, the menus, and
    /// the vaults open when Agate last quit, each in its window.
    func start() async {
        guard !didStart else { return }
        didStart = true
        Perf.mark("App: first window shows")
        // The Dock shows the bundle's icon until the app sets its own.
        appIcon.apply(accent: accent, later: true)
        // Drawn again in light or dark as the Mac changes.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { Vaults.shared.appIcon.apply(accent: Vaults.shared.accent) }
        }
        menuBarMenus = MenuBarMenus()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { for model in Vaults.shared.models { model.checkSync() } }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { Vaults.shared.terminate() }
        }
        let model = front
        let scripted = await ScriptedRun.run(model)
        guard !scripted else { return }
        if requiresAppUnlock { isAppLocked = true }
        model.startIdleWatch()
        spaces = SpaceList.load()
        let restore = { [self] in
            if pendingFolders.isEmpty {
                // Read first: opening a vault saves the list again.
                let wereOpen = OpenVaultList.load().compactMap { id in spaces.first { $0.id == id } }
                if let first = wereOpen.first {
                    // Only the vaults open at quit, as Obsidian: one whose
                    // window was closed before stays closed, though it may
                    // be the last one opened. The front one in this window.
                    model.openSpace(first)
                } else {
                    // Saved before Agate opened several vaults at once.
                    model.restoreLastVault()
                }
                // The other vaults that were open, each in a window of its own.
                let others = wereOpen.dropFirst().filter { $0.id != model.currentSpaceID }
                for space in others {
                    // Each window opened comes in front: once the last one
                    // has, the vault in front at quit comes back in front.
                    openInNewWindow(space, then: space == others.last ? {
                        DispatchQueue.main.async { model.bringToFront() }
                    } : nil)
                }
            } else {
                // The folder Agate was opened for, in this first window.
                open(pendingFolders.removeFirst(), in: model)
            }
            RecentVaults.list(spaces)
            isRestored = true
            for url in pendingFolders { open(url) }
            pendingFolders = []
        }
        if didFinishLaunching { restore() } else { restoreOnceLaunched = restore }
    }

    /// AppKit has finished launching Agate: the vaults open now.
    func finishedLaunching() {
        didFinishLaunching = true
        // Launched for a folder or for a page the extension sent, SwiftUI
        // opens no window: the vaults open in one made here.
        if !pendingFolders.isEmpty || isWaitingToOpen { openFirstWindowIfNone() }
        isWaitingToOpen = false
        restoreOnceLaunched?()
        restoreOnceLaunched = nil
    }

    /// A page sent by the browser extension is to be saved, or a Markdown
    /// file opened from the Finder. Launched for it, Agate has no window,
    /// and without one nothing starts: neither the list of vaults nor the
    /// vaults open last. The first window is made, as for a folder.
    func fileOrPageArrived() {
        guard !didStart else { return }
        if didFinishLaunching { openFirstWindowIfNone() } else { isWaitingToOpen = true }
    }

    private func openFirstWindowIfNone() {
        guard waiting.isEmpty, models.allSatisfy({ $0.windows.isEmpty }) else { return }
        openFirstWindow()
    }

    private func terminate() {
        saveOpenVaults()
        for model in models {
            model.saveTabs()
            model.isTerminating = true
            // Already tried, and the user chose to quit without them.
            if !quitsWithoutSaving { model.session?.flushDocuments() }
            model.store?.trashSetAside()
        }
    }

    /// Set once the user chose to quit though notes could not be saved.
    private var quitsWithoutSaving = false

    /// Asked before the app quits: the notes not on disk yet are written
    /// first, off the main thread, and when one can't be (a full disk, a
    /// file iCloud holds for long), the user chooses whether to quit.
    func shouldTerminate() -> NSApplication.TerminateReply {
        let sessions = models.compactMap(\.session).filter(\.hasUnsavedChanges)
        guard !sessions.isEmpty else { return .terminateNow }
        Task {
            let saved = await Self.save(sessions, within: .seconds(5))
            var quits = saved
            if !saved {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = String(localized: "Some notes could not be saved.")
                alert.informativeText = String(localized: "Their last changes are not on disk yet. Agate keeps trying while it stays open; if you quit now, they are lost.")
                alert.addButton(withTitle: String(localized: "Don’t Quit"))
                alert.addButton(withTitle: String(localized: "Quit Anyway"))
                // This says it all: the write's own error is not shown too.
                for model in models { model.errorMessage = nil }
                let response: NSApplication.ModalResponse
                if let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
                    // A sheet, not a modal loop inside this task: the
                    // other writes keep going while it shows.
                    response = await alert.beginSheetModal(for: window)
                } else {
                    response = alert.runModal()
                }
                quits = response == .alertSecondButtonReturn
                quitsWithoutSaving = quits
            }
            NSApp.reply(toApplicationShouldTerminate: quits)
        }
        return .terminateLater
    }

    /// Whether every note of `sessions` reached the disk before `limit`.
    /// The first of the two answers: a write iCloud holds for good must
    /// not keep the app from quitting.
    private static func save(_ sessions: [VaultSession], within limit: Duration) async -> Bool {
        let answer = FirstAnswer()
        return await withCheckedContinuation { continuation in
            answer.continuation = continuation
            Task {
                var saved = true
                for session in sessions where !(await session.saveDocuments()) { saved = false }
                answer.give(saved)
            }
            Task {
                try? await Task.sleep(for: limit)
                answer.give(false)
            }
        }
    }

    /// Remembers which vaults are open, to open them again next launch.
    func saveOpenVaults() {
        guard !ScriptedRun.isActive else { return }
        let open = ([front] + models.filter { $0 !== front }).compactMap { $0.isVaultOpen ? $0.currentSpaceID : nil }
        OpenVaultList.save(open)
    }

    // MARK: Windows

    /// The model a main window that opens shows: the one it was opened
    /// for, else one left without a window (at launch, or once every
    /// window closed), else a new one on the welcome screen.
    func claimModel() -> AppModel {
        let model = !waiting.isEmpty ? waiting.removeFirst() : models.first { model in
            model.windows.isEmpty && !claimed.contains { $0 === model }
        } ?? newModel()
        // Taken by this window: a vault opened beside it gets another.
        claimed.append(model)
        return model
    }

    /// A model's window has shown.
    func windowShown(for model: AppModel) {
        claimed.removeAll { $0 === model }
    }

    private func newModel() -> AppModel {
        let model = AppModel()
        model.startIdleWatch()
        models.append(model)
        return model
    }

    /// The model of the main window in front.
    func activate(_ model: AppModel) {
        if front !== model { front = model }
    }

    /// A vault's last window closed: its vault closes too, unless it is
    /// the only one, which stays as before for the Dock to show again.
    func lastWindowClosed(of model: AppModel) {
        guard models.count > 1 else { return }
        model.closeVault()
        model.stopIdleWatch()
        models.removeAll { $0 === model }
        waiting.removeAll { $0 === model }
        claimed.removeAll { $0 === model }
        if front === model, let next = models.first(where: { !$0.windows.isEmpty }) ?? models.first {
            front = next
        }
        saveOpenVaults()
    }

    /// The model that has this folder open.
    func model(at url: URL) -> AppModel? {
        model(atPath: url.standardizedFileURL.path)
    }

    func model(atPath path: String) -> AppModel? {
        models.first { $0.store?.root.standardizedFileURL.path == path }
    }

    /// The model showing a space.
    func model(showing space: Space) -> AppModel? {
        models.first { $0.isVaultOpen && $0.currentSpaceID == space.id } ?? model(atPath: space.path)
    }

    /// Shows a vault, from the Dock or a menu: its window comes to the
    /// front if it is open, else it opens in a window on the welcome
    /// screen, or in a new one.
    func show(_ space: Space) {
        if let model = model(showing: space) {
            return model.bringToFront()
        }
        if let welcome = models.first(where: { !$0.isVaultOpen && !$0.windows.isEmpty }) {
            welcome.openSpace(space)
            return welcome.bringToFront()
        }
        openInNewWindow(space)
    }

    /// Opens a folder from the Finder or the Dock's recent vaults: the
    /// vault it is, shown as from the Dock's menu, or a new one.
    func open(_ url: URL) {
        guard isRestored else { return pendingFolders.append(url) }
        if let space = space(at: url) {
            return show(space)
        }
        if let model = model(at: url) {
            return model.bringToFront()
        }
        guard isVault(url) else { return }
        if let welcome = models.first(where: { !$0.isVaultOpen && !$0.windows.isEmpty }) {
            welcome.open(url)
            return welcome.bringToFront()
        }
        openInNewWindow { $0.open(url) }
    }

    /// Opens a folder in a model's window, as its vault's space if known.
    private func open(_ url: URL, in model: AppModel) {
        if let space = space(at: url) {
            model.openSpace(space)
        } else if isVault(url) {
            model.open(url)
        }
    }

    private func space(at url: URL) -> Space? {
        let path = url.standardizedFileURL.path
        return spaces.first { $0.path == path }
    }

    /// Whether a folder is a vault: another one does not open.
    private func isVault(_ url: URL) -> Bool {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        return FileManager.default.fileExists(atPath: url.appendingPathComponent(VaultLayout.configDirectory).path)
    }

    /// Opens a vault in a window of its own. Already open, its window
    /// comes to the front instead: a vault is open once.
    /// `then` runs once the window shows, after the vault opens in it.
    func openInNewWindow(_ space: Space, then: (() -> Void)? = nil) {
        if let model = model(showing: space) {
            return model.bringToFront()
        }
        openInNewWindow(opening: { $0.openSpace(space) }, then: then)
    }

    /// Opens a window for a model that opens a vault in it.
    private func openInNewWindow(opening open: @escaping (AppModel) -> Void, then: (() -> Void)? = nil) {
        // The model left without a window takes it, as the Dock would.
        let model = models.first { model in
            model.windows.isEmpty && !waiting.contains { $0 === model } && !claimed.contains { $0 === model }
        } ?? newModel()
        // The vault it kept for the Dock closes: the window shows the one
        // asked for, alone.
        if model.isVaultOpen { model.closeVault() }
        // Opened once the window is there, for its tabs to come back in it.
        model.openOnceShown = { [weak model] in
            if let model { open(model) }
            then?()
        }
        showWindow(of: model)
    }

    /// Asks for a window for a model that has none.
    private func showWindow(of model: AppModel) {
        waiting.append(model)
        NSApp.activate()
        openMainWindow()
    }

    /// Brings a model's window to the front, making one if it has none.
    func bringToFront(_ model: AppModel) {
        guard let window = model.activeWindow?.window ?? model.windows.first?.window else {
            if !waiting.contains(where: { $0 === model }) { showWindow(of: model) }
            return
        }
        NSApp.activate()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }
}

extension AppModel {
    /// Brings this vault's window to the front.
    func bringToFront() {
        Vaults.shared.bringToFront(self)
    }
}

/// The vaults in the Dock's menu, as its recent documents: the Dock shows
/// them while Agate is quit too, when it cannot ask for its own menu.
@MainActor
enum RecentVaults {
    /// A vault just opened, at the top of the list.
    static func note(_ url: URL) {
        guard !ScriptedRun.isActive else { return }
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    /// Every vault in the list, the first one on top, and none forgotten.
    static func list(_ spaces: [Space]) {
        guard !ScriptedRun.isActive else { return }
        NSDocumentController.shared.clearRecentDocuments(nil)
        let folders = spaces.reversed().map { space in
            var stale = false
            return (try? URL(
                resolvingBookmarkData: space.bookmark, options: .withSecurityScope, relativeTo: nil,
                bookmarkDataIsStale: &stale)) ?? URL(fileURLWithPath: space.path, isDirectory: true)
        }
        noteEach(folders[...])
    }

    /// One folder at a time, after the clearing: AppKit drops the ones
    /// noted in the same turn as it.
    private static func noteEach(_ folders: ArraySlice<URL>) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            guard let url = folders.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            // A folder moved away or deleted stays out of the Dock.
            if FileManager.default.fileExists(atPath: url.path) { note(url) }
            // The list takes the folder after a moment, while Agate can
            // still reach it: the sandbox refuses it otherwise.
            if accessing {
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { url.stopAccessingSecurityScopedResource() }
            }
            noteEach(folders.dropFirst())
        }
    }
}

/// The size of a main window that opens beside others: the one in front's,
/// a step down and to the right, as Obsidian's. Alone, it keeps the size
/// SwiftUI gives it, the last window's.
@MainActor
enum MainWindowFrame {
    /// The main windows seen, each sized once.
    private static let seen = NSHashTable<NSWindow>.weakObjects()

    static func fit(_ window: NSWindow) {
        guard !seen.contains(window) else { return }
        let others = seen.allObjects.filter { $0 !== window && $0.isVisible }
        seen.add(window)
        guard let other = others.first(where: \.isMainWindow) ?? others.last else { return }
        var frame = other.frame
        frame.origin.x += 22
        frame.origin.y -= 22
        frame = window.constrainFrameRect(frame, to: other.screen)
        // Hidden until SwiftUI has given it its own size and this one is
        // back: the window shows at once at its size.
        window.alphaValue = 0
        window.setFrame(frame, display: false)
        DispatchQueue.main.async {
            window.setFrame(frame, display: true)
            window.alphaValue = 1
        }
    }
}

/// The vaults open when Agate quit, by space, the front one first.
@MainActor
enum OpenVaultList {
    private static let key = "openVaults"

    static func load() -> [UUID] {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:))
    }

    static func save(_ ids: [UUID]) {
        UserDefaults.standard.set(ids.map(\.uuidString), forKey: key)
    }
}

/// The root of a main window: it takes the model of the vault it opens
/// for, before its own model and views are made.
struct VaultWindowRoot: View {
    @Environment(\.openWindow) private var openWindow
    @State private var model: AppModel?

    var body: some View {
        Group {
            if let model {
                MainWindowRoot()
                    .environment(model)
            } else {
                Color.clear
            }
        }
        .onAppear {
            Vaults.shared.openMainWindow = { [openWindow] in openWindow(id: "main") }
            if model == nil { model = Vaults.shared.claimModel() }
        }
        .task { await Vaults.shared.start() }
    }
}

/// A note in a window of its own, with the vault it is in.
struct NoteWindowRef: Codable, Hashable {
    /// The vault's folder.
    var vault: String
    /// The note's path in the vault.
    var path: String
}

/// The root of a note's window: the note, from its vault's model.
struct NoteWindowRoot: View {
    let ref: NoteWindowRef?

    var body: some View {
        let vaults = Vaults.shared
        NoteWindow(path: ref?.path ?? "")
            .environment(ref.flatMap { vaults.model(atPath: $0.vault) } ?? vaults.front)
    }
}

/// Settings and the menu bar's Vault menu, about the vault in front.
struct FrontVault<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .environment(Vaults.shared.front)
    }
}

/// Resumes its continuation with the first answer given, once.
@MainActor
private final class FirstAnswer {
    var continuation: CheckedContinuation<Bool, Never>?

    func give(_ value: Bool) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}
