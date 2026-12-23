import AppKit
import UserNotifications
import VaultKit

/// Pages sent by Save to Agate, the browser extension, in `agate://save`
/// links: checked against the extension's key, saved as notes of the base
/// they name, then shown, or confirmed by a notification while the
/// browser stays in front. A page sent to a locked base asks for Touch ID
/// and is sealed in it. The format is VaultKit's `WebSave`.
@MainActor
final class WebSaveHandler: NSObject {
    static let shared = WebSaveHandler()

    /// The last app in front other than Agate: the browser, given the
    /// focus back when a note is not to be shown.
    private var lastOtherApp: NSRunningApplication?
    /// Bases already said to be out of date since launch, by vault and
    /// path, so that each is said once.
    private var staleNoticed: Set<String> = []

    /// Called at launch, before any link can come.
    func start() {
        let current = NSRunningApplication.current
        if let front = NSWorkspace.shared.frontmostApplication, front != current { lastOtherApp = front }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let app, app != NSRunningApplication.current { self?.lastOtherApp = app }
            }
        }
        UNUserNotificationCenter.current().delegate = self
    }

    /// Takes a link sent by the extension; false for any other.
    func handle(_ url: URL) -> Bool {
        guard WebSaveLink.isSaveLink(url) else { return false }
        Vaults.shared.pageToSaveArrived()
        Task { await save(url) }
        return true
    }

    private func save(_ url: URL) async {
        // A link that launched Agate waits for its vaults to be back.
        for _ in 0..<100 where !Vaults.shared.isRestored {
            try? await Task.sleep(for: .milliseconds(100))
        }
        do {
            let request = try WebSaveLink.request(from: url) { NSPasteboard.general.string(forType: .string) }
            guard WebExtensionKey.matches(request.key, WebExtensionSettings.key) else { throw WebSaveError.wrongKey }
            guard let space = Vaults.shared.spaces.first(where: { $0.id.uuidString == request.vault }) else {
                throw WebSaveError.vaultNotFound
            }
            try await save(request, in: space)
        } catch {
            alert(String(localized: "The page wasn’t saved"), error.localizedDescription)
        }
    }

    private func save(_ request: WebSaveRequest, in space: Space) async throws {
        let model = Vaults.shared.model(showing: space)
        // The vault's own store when it is open, so that its window sees
        // the note at once; else one made for this note.
        let store: VaultStore
        var folder: URL?
        if let open = model?.store {
            store = open
        } else {
            guard let url = Self.folder(of: space) else { throw WebSaveError.vaultNotFound }
            folder = url.startAccessingSecurityScopedResource() ? url : nil
            store = try VaultStore(root: url)
        }
        defer { folder?.stopAccessingSecurityScopedResource() }

        guard let target = try await destination(for: request, in: store, model: model) else { return }
        let result: WebSaveResult
        let baseName: String
        // The key a locked base was opened with, for its window to show
        // the note.
        var opened: VaultKey?
        switch target {
        case .base(let base):
            result = try WebSaveImporter.save(request, inBase: base, store: store)
            baseName = base.lastPathComponent
        case .locked(let base, let key):
            result = try WebSaveImporter.save(request, inLockedBase: base, key: key, store: store)
            baseName = BaseLock.name(of: base)
            opened = key
        }
        let stale = result.isStale && staleNoticed.insert(space.id.uuidString + "/" + request.base).inserted
            ? String(localized: "The extension’s configuration for “\(baseName)” is out of date. Copy it again from Agate.")
            : nil

        if let model, model.isVaultOpen {
            await model.session?.refresh(file: result.url)
            model.reloadSidebar()
        }
        if request.open {
            await show(result.url, of: store, in: space, unlockingWith: opened)
            if let stale { alert(String(localized: "Saved in \(baseName)"), stale) }
        } else {
            // The key is used and dropped: the base stays as it was.
            giveFocusBack()
            // Its title is sealed with it: not in Notification Center.
            notify(saved: opened == nil ? result.title : nil, in: baseName, path: store.relativePath(of: result.url), space: space, note: stale)
        }
    }

    // MARK: Where the note goes

    /// The space's folder, where its bookmark finds it now.
    private static func folder(of space: Space) -> URL? {
        guard !space.bookmark.isEmpty else {
            return FileManager.default.fileExists(atPath: space.path) ? URL(fileURLWithPath: space.path, isDirectory: true) : nil
        }
        var stale = false
        return try? URL(resolvingBookmarkData: space.bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    /// Where a page goes: a base in clear, or a locked one with its key.
    private enum Destination {
        case base(URL)
        case locked(URL, VaultKey)
    }

    /// The base a page was sent to. A locked one is unlocked for it, after
    /// Touch ID, unless its window has it unlocked already; one that is
    /// gone asks for another. Nil when cancelled.
    private func destination(for request: WebSaveRequest, in store: VaultStore, model: AppModel?) async throws -> Destination? {
        if let base = WebSaveImporter.base(at: request.base, in: store) { return .base(base) }
        guard let locked = WebSaveImporter.lockedBase(at: request.base, in: store), let lock = BaseLock.read(at: locked) else {
            return chooseBase(in: store, for: request, isGone: true).map(Destination.base)
        }
        if let key = model?.keyring.key(for: lock.key.id) { return .locked(locked, key) }

        let panel = NSAlert()
        panel.messageText = String(localized: "“\(BaseLock.name(of: locked))” is locked")
        panel.informativeText = String(localized: "Unlock it to save this page there.")
        panel.addButton(withTitle: String(localized: "Unlock and Save"))
        panel.addButton(withTitle: String(localized: "Save Elsewhere…"))
        panel.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        NSApp.activate()
        switch panel.runModal() {
        case .alertFirstButtonReturn:
            guard let key = try await key(of: lock, in: store) else { return nil }
            return .locked(locked, key)
        case .alertSecondButtonReturn:
            return chooseBase(in: store, for: request, isGone: false).map(Destination.base)
        default:
            return nil
        }
    }

    /// The key of a locked base, after Touch ID or the Mac's password.
    /// Nil when the owner cancels, or when this Mac cannot give it.
    private func key(of lock: BaseLock, in store: VaultStore) async throws -> VaultKey? {
        guard let id = try store.vaultConfig().id else { throw LockError.notSetUp }
        let reason = String(localized: "unlock this base")
        do {
            let vaultKey = try await Task.detached(priority: .userInitiated) {
                try VaultKeychain.load(vaultID: id, reason: reason)
            }.value
            // This Mac was never given the vault's key: its recovery words
            // are asked for in the vault's window, not here.
            guard let vaultKey else {
                alert(
                    String(localized: "The page wasn’t saved"),
                    String(localized: "This Mac doesn’t have this vault’s key yet. Unlock the base in Agate, then save the page again."))
                return nil
            }
            return try lock.key.open(with: vaultKey)
        } catch is CancellationError {
            return nil
        }
    }

    /// Asks for a base in clear: when the one sent is gone (renamed or
    /// deleted since the extension was set up), or locked and the page is
    /// to go elsewhere. Nil when cancelled.
    private func chooseBase(in store: VaultStore, for request: WebSaveRequest, isGone: Bool) -> URL? {
        let bases = ((try? store.sidebar(countItems: false)) ?? []).flatMap(\.allBases).filter { $0.kind == .base }
        guard !bases.isEmpty else {
            alert(String(localized: "The page wasn’t saved"), WebSaveError.baseNotFound(request.base).localizedDescription)
            return nil
        }
        let panel = NSAlert()
        panel.messageText = String(localized: "Where should this page go?")
        if isGone { panel.informativeText = String(localized: "The base “\(request.base)” was renamed or deleted.") }
        let popUp = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 28), pullsDown: false)
        popUp.addItems(withTitles: bases.map(\.id))
        panel.accessoryView = popUp
        panel.addButton(withTitle: String(localized: "Save"))
        panel.addButton(withTitle: String(localized: "Cancel"))
        NSApp.activate()
        guard panel.runModal() == .alertFirstButtonReturn else { return nil }
        return bases[popUp.indexOfSelectedItem].url
    }

    // MARK: After

    /// Brings the vault forward and opens the note, once its window is
    /// there and has read it. A locked base opens first with `key`, the
    /// one Touch ID just gave; without it, a locked base still closed is
    /// shown as it is, with its own way to unlock.
    private func show(_ url: URL, of store: VaultStore, in space: Space, unlockingWith key: VaultKey? = nil) async {
        Vaults.shared.show(space)
        let path = store.relativePath(of: url)
        let baseID = store.relativePath(of: url.deletingLastPathComponent())
        var key = key
        for _ in 0..<100 {
            if let model = Vaults.shared.model(showing: space), model.isVaultOpen, let open = model.store, let index = model.index,
               let window = model.activeWindow ?? model.windows.first {
                if let node = model.base(id: baseID), node.kind == .lockedBase {
                    if let given = key {
                        await model.open(node, with: given)
                        key = nil
                    } else if !node.isOpen {
                        window.selectedBaseID = node.id
                        model.bringToFront()
                        return
                    }
                }
                await model.session?.refresh(file: open.root.appendingPathComponent(path))
                // A locked base's notes are not indexed: the note is among
                // those its window holds.
                let indexed = try? index.item(path: path, in: open)
                let item = indexed ?? model.session?.content(of: baseID).items.first { $0.id == path }
                if let item {
                    window.reveal(item)
                    model.bringToFront()
                    return
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Hands the focus back to the browser, which the link took from it.
    private func giveFocusBack() {
        guard let app = lastOtherApp, !app.isTerminated else { return }
        NSApp.yieldActivation(to: app)
        app.activate()
    }

    private func notify(saved title: String?, in baseName: String, path: String, space: Space, note: String?) {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Saved in \(baseName)")
        content.body = [title, note].compactMap { $0 }.joined(separator: "\n")
        content.userInfo = ["vault": space.id.uuidString, "path": path]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        Task {
            guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
            try? await center.add(request)
        }
    }

    /// Opens the note a notification was about, or a Markdown file of a
    /// vault opened from the Finder.
    func open(path: String, vault: String) {
        guard let space = Vaults.shared.spaces.first(where: { $0.id.uuidString == vault }) else { return }
        Task {
            Vaults.shared.show(space)
            for _ in 0..<100 {
                if let model = Vaults.shared.model(showing: space), model.isVaultOpen, let store = model.store {
                    return await show(store.root.appendingPathComponent(path), of: store, in: space)
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func alert(_ title: String, _ message: String) {
        let panel = NSAlert()
        panel.messageText = title
        panel.informativeText = message
        NSApp.activate()
        _ = panel.runModal()
    }
}

extension WebSaveHandler: UNUserNotificationCenterDelegate {
    /// Shown while Agate is in front too.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let path = info["path"] as? String, let vault = info["vault"] as? String else { return }
        await MainActor.run { WebSaveHandler.shared.open(path: path, vault: vault) }
    }
}

/// The key the extension must send, made the first time it is asked for
/// and kept in Agate's preferences on this Mac. Changing it refuses the
/// configurations already pasted.
@MainActor
enum WebExtensionSettings {
    private static let keyName = "webExtensionKey"

    static var key: String {
        if let key = UserDefaults.standard.string(forKey: keyName), !key.isEmpty { return key }
        let key = WebExtensionKey.generate()
        UserDefaults.standard.set(key, forKey: keyName)
        return key
    }

    static func changeKey() {
        UserDefaults.standard.set(WebExtensionKey.generate(), forKey: keyName)
    }
}
