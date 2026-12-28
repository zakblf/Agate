import Foundation
import Observation
import UserNotifications
import VaultKit

/// "Agate" in Share: the page shared, the vaults and their bases, and the
/// note the sheet shows, until it is written straight into the vault.
/// Follows Settings › Save to Agate (`ShareSettings`).
@MainActor @Observable
final class ShareModel {
    /// A vault of the app's list, open for the sheet's time.
    struct Vault: Identifiable {
        let id: UUID
        let name: String
        let store: VaultStore
        let config: VaultConfig
        /// Bases the sheet can save to, in the sidebar's order: those
        /// Settings offers, locked ones included when they have a key of
        /// their own.
        let bases: [Base]
    }

    /// A base, with its path as `SharePlace` names it.
    struct Base: Identifiable {
        let path: String
        let node: SidebarNode
        var id: String { path }
    }

    enum Phase: Equatable {
        case reading
        case ready
        case saving
        /// Saved at once, in the quick mode: the sheet confirms it, with
        /// Edit and Undo for a moment.
        case saved
        /// Nothing to save to: no vault, or none this sheet can reach.
        case noVault
    }

    var phase = Phase.reading
    var page = WebPage(url: "")
    var vaults: [Vault] = []
    let settings = ShareSettings.load()
    /// The base the note goes to.
    var place: SharePlace? {
        didSet { if place != oldValue { startBase() } }
    }
    var title = ""
    var values: [String: PropertyValue] = [:]
    var templateID: String? {
        didSet { if templateID != oldValue { fill() } }
    }
    /// Whether the page's text goes into the note, under the template's.
    var keepsText = true
    /// The site's rule, changed in the sheet: saved with the note.
    private var siteRule: SharePlace??
    var errorMessage: String?
    /// The note saved at once in the quick mode, until Edit or Undo.
    private var saved: WebSaveResult?
    /// Locked bases opened with Face ID during this sheet: their settings
    /// and their key. By vault and base: two vaults can each have a base of
    /// the same path, never the same key.
    private(set) var unlocked: [SharePlace: (config: BaseConfig, key: VaultKey)] = [:]
    /// The folders opened through the app's bookmarks, closed at the end.
    private var scopes: [URL] = []

    /// The page's site, which rules name.
    var site: String { ShareSettings.site(of: page.url) }

    // MARK: Reading

    /// Reads the page and the vaults at once, then starts on the base
    /// Settings proposes; in the quick mode, saves at once.
    func load(_ items: [NSExtensionItem]) async {
        ShareLook.apply()
        let providers = items.flatMap { $0.attachments ?? [] }
        let settings = settings
        async let opening = Self.openVaults(settings: settings)
        let found = await SharedPage.read(providers)
        let opened = await opening
        page = found
        vaults = opened.vaults
        scopes = opened.scopes
        title = found.title.isEmpty ? site : found.title
        guard !vaults.isEmpty else {
            phase = .noVault
            return
        }
        place = proposedPlace
        phase = .ready
        if settings.mode == .quick, canSave {
            await saveAtOnce()
        }
    }

    /// The site's rule, then the base Settings proposes, then the first.
    private var proposedPlace: SharePlace? {
        var candidates: [SharePlace?] = [settings.rule(forSite: site)?.place]
        switch settings.proposal {
        case .lastUsed: candidates.append(ShareSettings.lastUsed)
        case .lastOpened: candidates.append(ShareSettings.lastOpened)
        case .fixed: candidates.append(settings.fixed)
        }
        // Whatever the choice, the last base used before the first one.
        candidates.append(ShareSettings.lastUsed)
        for candidate in candidates {
            if let candidate, base(at: candidate) != nil { return candidate }
        }
        for vault in vaults {
            if let base = vault.bases.first { return SharePlace(vault: vault.id, base: base.path) }
        }
        return nil
    }

    /// The vaults of the app's list, each opened through its bookmark.
    nonisolated private static func openVaults(settings: ShareSettings) async -> (vaults: [Vault], scopes: [URL]) {
        var vaults: [Vault] = []
        var scopes: [URL] = []
        for saved in AppGroup.vaults {
            guard let scope = saved.scope() else { continue }
            let accessing = scope.startAccessingSecurityScopedResource()
            guard let (store, nodes) = saved.read(in: scope) else {
                if accessing { scope.stopAccessingSecurityScopedResource() }
                continue
            }
            if accessing { scopes.append(scope) }
            let bases = nodes
                .map { Base(path: WebSaveImporter.path(ofBase: $0.url, in: store), node: $0) }
                .filter { settings.isOffered(SharePlace(vault: saved.id, base: $0.path)) }
            guard !bases.isEmpty else { continue }
            vaults.append(Vault(
                id: saved.id, name: saved.name, store: store, config: (try? store.vaultConfig()) ?? VaultConfig(), bases: bases))
        }
        return (vaults, scopes)
    }

    /// Closes the folders the bookmarks opened.
    func close() {
        for scope in scopes { scope.stopAccessingSecurityScopedResource() }
        scopes = []
        unlocked = [:]
    }

    // MARK: The base

    var vault: Vault? { vaults.first { $0.id == place?.vault } }
    var base: Base? { place.flatMap(base(at:)) }

    /// The vault the note goes to. Another vault starts on the base last
    /// used in it, or else on its first base.
    var vaultID: UUID? {
        get { place?.vault }
        set {
            guard let newValue, newValue != place?.vault,
                  let vault = vaults.first(where: { $0.id == newValue })
            else { return }
            if let last = ShareSettings.lastUsed, last.vault == newValue, base(at: last) != nil {
                place = last
            } else if let first = vault.bases.first {
                place = SharePlace(vault: newValue, base: first.path)
            }
        }
    }

    private func base(at place: SharePlace) -> Base? {
        vaults.first { $0.id == place.vault }?.bases.first { $0.path == place.base }
    }

    /// The base's settings: its own, or a locked one's once unlocked; nil
    /// for a locked base still closed.
    var config: BaseConfig? {
        guard let place, let base else { return nil }
        if base.node.kind == .lockedBase { return unlocked[place]?.config }
        return base.node.config ?? BaseConfig()
    }

    var isLockedAndClosed: Bool { base?.node.kind == .lockedBase && config == nil }

    /// What Settings fills in this base.
    private var pick: ShareSettings.BasePick {
        place.map(settings.pick(for:)) ?? ShareSettings.BasePick()
    }

    /// The fields the sheet shows: those Settings picks, every one until
    /// it picks some, never links to notes, which a page can't know.
    var fields: [FieldDefinition] {
        let all = (config?.fields ?? []).filter { $0.type != .link }
        guard let picked = pick.fields else { return all }
        return all.filter { picked.contains($0.id) }
    }

    var templates: [NamedTemplate] { config?.templates ?? [] }

    var canSave: Bool {
        (phase == .ready || phase == .saved) && base != nil && !isLockedAndClosed
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// A base just picked starts as Settings has it: its template, and
    /// the page's text if kept.
    private func startBase() {
        let pick = pick
        keepsText = pick.content && !page.text.isEmpty
        if templateID != pick.template {
            templateID = pick.template
        } else {
            fill()
        }
    }

    /// The base's fields as the page fills them, from the template picked.
    private func fill() {
        guard let config else {
            values = [:]
            return
        }
        let defaults = NoteTemplate.defaults(of: config.template(id: templateID)?.text)
        values = WebFill.values(for: fields, page: page, template: defaults)
    }

    /// The tag colors of the vault the note goes to.
    func tagColor(_ tag: String) -> BaseColor {
        if let name = vault?.config.tagColors[tag], let color = BaseColor(rawValue: name) { return color }
        return BaseColor.stable(for: tag)
    }

    /// Opens a locked base with Face ID: the vault key from the keychain,
    /// then the base's own.
    func unlock() async {
        guard let place, let vault, let base, base.node.kind == .lockedBase, let lock = base.node.lock else { return }
        guard vault.config.isEncryptionSetUp, let vaultID = vault.config.id else {
            errorMessage = String(localized: "Encryption is not set up on this vault.")
            return
        }
        let store = vault.store
        let url = base.node.url
        do {
            let opened = try await Task.detached(priority: .userInitiated) { () throws -> (BaseConfig, VaultKey)? in
                guard let vaultKey = try VaultKeychain.load(vaultID: vaultID, reason: String(localized: "Unlock this base.")) else { return nil }
                let key = try lock.key.open(with: vaultKey)
                return (try Locker(store: store, key: key).header(ofLockedBase: url).config, key)
            }.value
            guard let opened else {
                errorMessage = String(localized: "This iPhone doesn’t have the vault key yet. Open a locked note in Agate once, with your recovery key.")
                return
            }
            unlocked[place] = opened
            if self.place == place { fill() }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: The site's rule

    /// Whether pages of this site always start on the base picked.
    var isSiteRule: Bool {
        get {
            guard let place else { return false }
            let rule = siteRule ?? settings.rule(forSite: site)?.place
            return rule == place
        }
        set { siteRule = .some(newValue ? place : nil) }
    }

    // MARK: Saving

    /// Writes the note into the base, as the sheet shows it, and follows
    /// Settings: the base remembered, the note opened in Agate. True once
    /// it is written.
    func save() async -> Bool {
        phase = .saving
        guard let result = await write() else {
            phase = .ready
            return false
        }
        finishSaving(result)
        return true
    }

    /// The quick mode: saved as soon as the page is read.
    private func saveAtOnce() async {
        phase = .saving
        guard let result = await write() else {
            phase = .ready
            return
        }
        saved = result
        phase = .saved
    }

    /// The quick mode's confirmation went by: the note stays.
    func keepSaved() {
        guard let saved else { return }
        self.saved = nil
        finishSaving(saved)
    }

    /// Edit, in the quick mode: the note saved is taken back, and the
    /// sheet shows it to change before Save writes it again.
    func editSaved() {
        removeSaved()
        phase = .ready
    }

    /// Undo, in the quick mode: the note saved is taken back.
    func undoSaved() {
        removeSaved()
    }

    private func removeSaved() {
        guard let saved else { return }
        self.saved = nil
        do {
            try WebFill.remove(saved)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func write() async -> WebSaveResult? {
        guard let place, let vault, let base, !isLockedAndClosed else { return nil }
        let store = vault.store
        let url = base.node.url
        let key = base.node.kind == .lockedBase ? unlocked[place]?.key : nil
        let (title, values, page, templateID) = (title, values, page, templateID)
        let content = keepsText ? page.text : nil
        do {
            return try await Task.detached(priority: .userInitiated) { () throws -> WebSaveResult in
                if let key {
                    return try WebFill.save(
                        title: title, values: values, content: content, page: page, templateID: templateID,
                        inLockedBase: url, key: key, store: store)
                }
                return try WebFill.save(
                    title: title, values: values, content: content, page: page, templateID: templateID,
                    inBase: url, store: store)
            }.value
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// After a note is written for good: the base and the site's rule
    /// remembered, and the note handed to Agate if Settings asks.
    private func finishSaving(_ result: WebSaveResult) {
        guard let place, let vault else { return }
        ShareSettings.lastUsed = place
        if let siteRule, !site.isEmpty {
            var settings = ShareSettings.load()
            settings.setRule(siteRule, forSite: site)
            settings.save()
        }
        guard settings.after == .openNote else { return }
        ShareSettings.pendingNote = ShareSettings.PendingNote(
            vault: vault.id, path: vault.store.relativePath(of: result.url), date: Date())
        // In a locked base, its title is sealed with it: not in Notification
        // Center, nor on the Lock Screen.
        Self.notify(title: base?.node.kind == .lockedBase ? "" : result.title, base: base?.node.name ?? "")
    }

    /// "Saved in Reading": a touch opens Agate, which opens the note.
    /// Nothing shows unless Agate may send notifications.
    private static func notify(title: String, base: String) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Saved in \(base)")
        content.body = title
        let request = UNNotificationRequest(identifier: "share-saved", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
