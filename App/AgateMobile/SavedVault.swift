import Foundation
import VaultKit

/// A vault the Home switcher moves to, as the Mac's sidebar keeps them:
/// a bookmark of the folder picked in the Files browser (the only one iOS
/// grants access to) and the vault's place inside it.
struct SavedVault: Codable, Hashable, Identifiable {
    var id = UUID()
    var bookmark: Data
    var subpath: String
    /// The vault's folder when it was last opened, to find it again when
    /// it is picked anew in the Files browser.
    var path: String
    /// The name given in Settings, in place of the folder's.
    var title: String?
    /// The icon in its `vault.json` when it was last read, for the lists of
    /// vaults, which show it while another vault is open.
    var icon: String?

    var folderName: String { (path as NSString).lastPathComponent }
    var name: String { title ?? folderName }
    var iconChoice: IconChoice { IconChoice(icon) ?? .vaultDefault }

    /// The picked folder, where its bookmark finds it now.
    func scope() -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    /// The vault's folder, in the one picked.
    static func root(of scope: URL, subpath: String) -> URL {
        subpath.isEmpty ? scope : scope.appendingPathComponent(subpath, isDirectory: true)
    }

    static func path(of scope: URL, subpath: String) -> String {
        root(of: scope, subpath: subpath).standardizedFileURL.path
    }

    /// Its files and the bases "Agate" in Share can save to, once `scope` is
    /// open.
    func read(in scope: URL) -> (store: VaultStore, bases: [SidebarNode])? {
        guard let store = try? VaultStore(root: Self.root(of: scope, subpath: subpath)),
              let sidebar = try? store.sidebar(countItems: false) else { return nil }
        return (store, sidebar.flatMap(\.allBases).filter(\.takesShares))
    }
}

extension SidebarNode {
    /// Whether "Agate" in Share can save to it: a base, a locked one when it
    /// has a key of its own.
    var takesShares: Bool { kind == .base || (kind == .lockedBase && lock != nil) }
}

/// What the app shares with "Agate" in Share, which runs apart from it:
/// the vaults, in the app group's preferences.
enum AppGroup {
    static let id = "group.com.zakblf.agate"
    static let vaultsKey = "vaults"

    static var defaults: UserDefaults? { UserDefaults(suiteName: id) }

    /// The look picked in Settings, copied for the sheet to match the app:
    /// light or dark, the accent and Boring Mode.
    static let lookKeys = ["appearance", "accentColor", "boringMode"]

    static func shareLook() {
        guard let defaults else { return }
        for key in lookKeys {
            defaults.set(UserDefaults.standard.object(forKey: key), forKey: key)
        }
    }

    /// The vaults as the app last saved them.
    static var vaults: [SavedVault] {
        guard let data = defaults?.data(forKey: vaultsKey) else { return [] }
        return (try? JSONDecoder().decode([SavedVault].self, from: data)) ?? []
    }
}
