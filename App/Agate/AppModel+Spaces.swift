import AppKit
import Foundation
import VaultKit

/// A vault the sidebar's vault button moves to: its folder, kept with a
/// security-scoped bookmark so the sandbox lets Agate open it again, and
/// how this Mac names it.
struct Space: Codable, Hashable, Identifiable {
    var id = UUID()
    var bookmark: Data
    /// The folder's path when it was last opened, to find the space of a
    /// vault opened again from a panel.
    var path: String
    /// The name given in Agate; nil shows the folder's.
    var title: String?
    /// The icon in its `vault.json` when it was last read, for the lists of
    /// vaults, which show it while another vault is open.
    var icon: String?

    var folderName: String { (path as NSString).lastPathComponent }
    var name: String { title ?? folderName }
    var iconChoice: IconChoice { IconChoice(icon) ?? .vaultDefault }
}

/// The vaults in the list's order, kept in the app's preferences.
@MainActor
enum SpaceList {
    private static let key = "spaces"

    static func load() -> [Space] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let spaces = try? JSONDecoder().decode([Space].self, from: data)
        else { return [] }
        return spaces
    }

    static func save(_ spaces: [Space]) {
        guard !ScriptedRun.isActive, let data = try? JSONEncoder().encode(spaces) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

// Moving between vaults from the sidebar's vault button or ⌃1 to ⌃9, and
// how each one is named.
extension AppModel {
    var currentSpace: Space? {
        spaces.first { $0.id == currentSpaceID }
    }

    /// Makes the vault just opened the current space, adding it at the end
    /// of the list the first time.
    func rememberSpace(at url: URL) {
        guard store != nil else { return }
        let path = url.standardizedFileURL.path
        let bookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        if let index = spaces.firstIndex(where: { $0.path == path }) {
            // A bookmark made while the folder is open stays valid longest.
            if let bookmark, bookmark != spaces[index].bookmark { spaces[index].bookmark = bookmark }
            currentSpaceID = spaces[index].id
            return
        }
        let space = Space(bookmark: bookmark ?? Data(), path: path)
        spaces.append(space)
        currentSpaceID = space.id
    }

    /// Opens a space's vault.
    func openSpace(_ space: Space) {
        guard space.id != currentSpaceID || !isVaultOpen else { return }
        // Open in another window: that window comes to the front.
        if let other = Vaults.shared.model(showing: space), other !== self {
            return other.bringToFront()
        }
        guard let url = folder(of: space) else {
            errorMessage = String(localized: "Agate can’t find the vault “\(space.name)”. It may have been moved or deleted.")
            return
        }
        open(url)
    }

    /// The space's folder, where its bookmark finds it now, even moved or
    /// renamed in the Finder.
    private func folder(of space: Space) -> URL? {
        guard !space.bookmark.isEmpty else {
            return FileManager.default.fileExists(atPath: space.path) ? URL(fileURLWithPath: space.path, isDirectory: true) : nil
        }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: space.bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
        else { return nil }
        // Found again by its path once open, which renews the bookmark.
        if let index = spaces.firstIndex(where: { $0.id == space.id }) {
            spaces[index].path = url.standardizedFileURL.path
        }
        return url
    }

    func renameSpace(_ id: UUID, to name: String) {
        guard let index = spaces.firstIndex(where: { $0.id == id }) else { return }
        spaces[index].title = name == spaces[index].folderName ? nil : name
    }

    /// Draws the open vault with an icon, or with the box again (nil); kept
    /// in the vault, so every device shows it.
    func setVaultIcon(_ icon: String?) {
        updateVaultConfig { $0.icon = IconChoice(icon) == .vaultDefault ? nil : icon }
    }

    /// Keeps the open vault's icon with it in the list of vaults.
    func rememberVaultIcon() {
        guard let index = spaces.firstIndex(where: { $0.id == currentSpaceID }), spaces[index].icon != vaultConfig.icon else { return }
        spaces[index].icon = vaultConfig.icon
    }

    /// Forgets a vault: out of the list, its bookmark dropped. Its folder
    /// and files stay where they are. The open vault closes first, back to
    /// the welcome screen, and is no longer opened at launch.
    func forgetSpace(_ id: UUID) {
        if id == currentSpaceID {
            closeVault()
            VaultBookmarks.clear()
        }
        spaces.removeAll { $0.id == id }
        RecentVaults.list(spaces)
        Vaults.shared.saveOpenVaults()
    }
}
