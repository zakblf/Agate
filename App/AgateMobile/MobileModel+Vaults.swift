import Foundation
import VaultKit

/// The vaults in the app's preferences, and which was open last.
@MainActor
enum VaultList {
    private static let key = "vaults"
    private static let lastKey = "lastVault"

    static func load() -> [SavedVault] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let vaults = try? JSONDecoder().decode([SavedVault].self, from: data)
        else { return [] }
        shareWithExtension(data)
        AppGroup.shareLook()
        return vaults
    }

    static func save(_ vaults: [SavedVault]) {
        guard let data = try? JSONEncoder().encode(vaults) else { return }
        UserDefaults.standard.set(data, forKey: key)
        shareWithExtension(data)
    }

    /// "Agate" in Share reads the vaults from the app group.
    private static func shareWithExtension(_ data: Data) {
        AppGroup.defaults?.set(data, forKey: AppGroup.vaultsKey)
    }

    static var lastID: UUID? {
        get { UserDefaults.standard.string(forKey: lastKey).flatMap(UUID.init(uuidString:)) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: lastKey) }
    }
}

// Moving between vaults from Home's switcher or the welcome screen.
extension MobileModel {
    /// Names the open vault in the list, as on the Mac; empty puts back
    /// its folder's name. The folder keeps its own.
    func renameVault(to name: String) {
        guard let currentVaultID else { return }
        renameVault(currentVaultID, to: name)
    }

    /// Names a vault of the list; empty puts back its folder's name.
    func renameVault(_ id: UUID, to name: String) {
        guard let index = vaults.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        vaults[index].title = trimmed.isEmpty || trimmed == vaults[index].folderName ? nil : trimmed
    }

    /// Draws the open vault with an icon, or with the box again; kept in
    /// the vault, so every device shows it.
    func setVaultIcon(_ icon: String) async {
        await updateVaultConfig { $0.icon = IconChoice(icon) == .vaultDefault ? nil : icon }
    }

    /// Keeps the open vault's icon with it in the list of vaults.
    func rememberVaultIcon() {
        guard let index = vaults.firstIndex(where: { $0.id == currentVaultID }), vaults[index].icon != vaultConfig.icon else { return }
        vaults[index].icon = vaultConfig.icon
    }

    /// Makes the vault just opened the current one, adding it at the end
    /// of the list the first time.
    func rememberVault(scope: URL, subpath: String, root: URL) {
        let path = root.standardizedFileURL.path
        // A bookmark made while the folder is open stays valid longest.
        let bookmark = try? scope.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        if let index = vaults.firstIndex(where: { $0.path == path }) {
            if let bookmark, bookmark != vaults[index].bookmark { vaults[index].bookmark = bookmark }
            vaults[index].subpath = subpath
            currentVaultID = vaults[index].id
        } else if let bookmark {
            let vault = SavedVault(bookmark: bookmark, subpath: subpath, path: path)
            vaults.append(vault)
            currentVaultID = vault.id
        }
        VaultList.lastID = currentVaultID
    }

    /// Opens a vault of the list in place of the open one.
    func openVault(_ vault: SavedVault) async {
        guard vault.id != currentVaultID else { return }
        guard let scope = vault.scope() else {
            errorMessage = String(localized: "Agate can’t find the vault “\(vault.name)”. It may have been moved or deleted. Open it again from the Files browser.")
            return
        }
        await switching { await open(scope: scope, subpath: vault.subpath, creating: false) }
    }

    /// Runs the closing of one vault and the opening of another behind a
    /// spinner, not the welcome screen.
    func switching(_ work: () async -> Void) async {
        isSwitching = true
        defer { isSwitching = false }
        await work()
    }

    /// A folder this iPhone may already write in, where a new vault goes
    /// next to the others: the Agate folder of a vault made here before,
    /// or the folder above it. Nil until a vault was made, or opened from
    /// inside its folder, rather than picked as a whole.
    var knownVaultsParent: URL? {
        for vault in vaults where !vault.subpath.isEmpty {
            guard let scope = vault.scope() else { continue }
            if vault.subpath.hasPrefix("Agate/") || scope.lastPathComponent == "Agate" { return scope }
        }
        return nil
    }

    /// Forgets a vault: out of the list, its bookmark dropped. Its folder
    /// and files stay where they are. The open vault closes first, back to
    /// the welcome screen.
    func forgetVault(_ id: UUID) {
        if id == currentVaultID { closeToWelcome() }
        vaults.removeAll { $0.id == id }
        if VaultList.lastID == id { VaultList.lastID = nil }
    }
}
