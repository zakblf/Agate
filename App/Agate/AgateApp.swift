import AppKit
import SwiftUI
import VaultKit

@main
struct AgateApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Before anything reads a setting.
        SandboxMove.bringOverIfNeeded()
        // Agate draws its tabs in the toolbar: no system tab bar, and no
        // Show Tab Bar or Merge All Windows in the menus.
        NSWindow.allowsAutomaticWindowTabbing = false
        ScrollBars.useOverlay()
        // Before macOS's own controls read the accent.
        AccentChoice.useSystemAccent()
        ScriptedRun.prepare()
    }

    var body: some Scene {
        // A window per vault, as many as are open (`Vaults`), each with
        // its own tabs in the toolbar.
        WindowGroup(id: "main") {
            VaultWindowRoot()
                .keyboardFocusRings()
                .frame(minWidth: 900, minHeight: 560)
                // No gray bar of the system's behind the toolbar, which
                // macOS shows while the window is in front: the page's
                // own blur is the bar's background (`BlurBackdrop`).
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
        .defaultSize(width: 1280, height: 820)
        // A folder from the Dock opens in the window of its vault
        // (`AppDelegate`), not in one SwiftUI would add for it.
        .handlesExternalEvents(matching: [])
        .windowToolbarStyle(.unified)
        .commands { AppCommands() }

        WindowGroup(String(localized: "Note"), id: "note", for: NoteWindowRef.self) { $ref in
            NoteWindowRoot(ref: ref)
                .keyboardFocusRings()
                .frame(minWidth: 520, minHeight: 420)
        }
        .handlesExternalEvents(matching: [])
        .windowToolbarStyle(.unifiedCompact)

        Settings {
            FrontVault {
                SettingsView()
            }
            .keyboardFocusRings()
        }

        // From the Help menu only: neither at launch nor in the Window menu.
        Window(String(localized: "Keyboard Shortcuts"), id: ShortcutsView.windowID) {
            ShortcutsView()
                .frame(width: 460)
                .frame(minHeight: 400, idealHeight: 620)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commandsRemoved()
    }
}

/// The open and save panels used to pick or create a vault folder.
@MainActor
enum VaultPanels {
    /// The real iCloud Drive folder. In the sandbox, the home directory API
    /// points inside the app container, so the path is built from the
    /// account's actual home.
    static var iCloudDrive: URL? {
        guard let url = homeFolder?.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        else { return nil }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The account's real home folder, outside the app's container.
    static var homeFolder: URL? {
        guard let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir else { return nil }
        return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
    }

    /// Where new vaults go: a "Agate" folder in iCloud Drive, so vaults
    /// do not pile up at the top of iCloud Drive.
    static var vaultsFolder: URL? {
        iCloudDrive?.appendingPathComponent("Agate", isDirectory: true)
    }

    static func open(_ model: AppModel) {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Open a Vault")
        panel.prompt = String(localized: "Open")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = VaultsFolderAccess.existingFolder ?? iCloudDrive
        if panel.runModal() == .OK, let url = panel.url {
            model.open(url)
        }
    }

    /// Asks where the new vault goes, then makes it. Nothing it can't do is
    /// left unsaid: without iCloud Drive › Agate, the panel opens where
    /// the vault can go instead.
    static func create(_ model: AppModel) {
        guard let url = newVaultLocation() else { return }
        model.create(at: url)
    }

    /// Asks where a new vault goes, in iCloud Drive › Agate by default.
    static func newVaultLocation(named name: String = String(localized: "Personal")) -> URL? {
        let place = VaultsFolderAccess.placeForNewVault()
        if case .cancelled = place { return nil }
        let panel = NSSavePanel()
        panel.title = String(localized: "Create a Vault")
        panel.prompt = String(localized: "Create")
        panel.nameFieldLabel = String(localized: "Vault name:")
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        if case .folder(let folder) = place {
            panel.message = String(localized: "New vaults are kept together in iCloud Drive › Agate.")
            panel.directoryURL = folder
        } else {
            panel.message = String(localized: "Choose where to keep the new vault. In iCloud Drive, it is on your other devices too.")
            panel.directoryURL = iCloudDrive ?? homeFolder?.appendingPathComponent("Documents", isDirectory: true)
        }
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// Asks for a folder of notes or an Obsidian vault to import: which
    /// one it is, Agate finds by itself.
    static func importSource() -> URL? {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Notes")
        panel.message = String(localized: "Choose a folder of Markdown notes or an Obsidian vault. Agate copies its notes and leaves it as it is.")
        panel.prompt = String(localized: "Import")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = homeFolder?.appendingPathComponent("Documents", isDirectory: true)
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// Asks for the folder a new vault goes in, for Other Location….
    static func chooseVaultsFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose Where to Keep the Vault")
        panel.message = String(localized: "The vault is a folder made here. In iCloud Drive, it is on your other devices too.")
        panel.prompt = String(localized: "Choose")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = iCloudDrive ?? homeFolder?.appendingPathComponent("Documents", isDirectory: true)
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// The folder a vault made on the welcome screen goes in, asking only
    /// what macOS requires: iCloud Drive › Agate is confirmed once, and
    /// another place is picked when there is no iCloud Drive. The folder
    /// stays open to Agate until it quits, so the vault can be made and
    /// remembered.
    static func folder(for location: VaultLocation) -> URL? {
        switch location {
        case .agateFolder:
            switch VaultsFolderAccess.placeForNewVault() {
            case .folder(let folder): return folder
            case .anywhere: return chooseVaultsFolder()
            case .cancelled: return nil
            }
        case .folder(let folder):
            return folder
        }
    }
}

/// Where a vault made on the welcome screen goes.
enum VaultLocation: Hashable {
    /// iCloud Drive › Agate, where vaults are kept together.
    case agateFolder
    /// A folder picked with Other Location….
    case folder(URL)

    /// Where new vaults go until another place is picked: iCloud Drive ›
    /// Agate, or a place to pick when the Mac has no iCloud Drive.
    @MainActor static var initial: VaultLocation? {
        VaultPanels.iCloudDrive == nil ? nil : .agateFolder
    }

    var title: String {
        switch self {
        case .agateFolder: String(localized: "iCloud Drive › Agate")
        case .folder(let url): url.lastPathComponent
        }
    }

    var symbol: String {
        switch self {
        case .agateFolder: "icloud"
        case .folder: "folder"
        }
    }
}

/// Makes sure the iCloud Drive › Agate folder exists before a vault is
/// created. The app is sandboxed: it can only create that folder after the
/// user has picked iCloud Drive once in an open panel. The permission is
/// kept as a bookmark, so this is asked only the first time.
@MainActor
enum VaultsFolderAccess {
    private static let key = "vaultsFolderBookmark"

    /// The Agate folder if it is already there.
    static var existingFolder: URL? {
        guard let folder = VaultPanels.vaultsFolder, FileManager.default.fileExists(atPath: folder.path) else { return nil }
        return folder
    }

    /// Where a new vault goes.
    enum Place {
        /// iCloud Drive › Agate, ready.
        case folder(URL)
        /// Wherever the user picks in the save panel.
        case anywhere
        case cancelled
    }

    /// iCloud Drive › Agate, created first if needed, which macOS lets
    /// Agate do once the user has picked iCloud Drive. The first time, an
    /// alert says why that is asked, and any other place can be picked
    /// instead. The folder returned can be written to: Agate keeps it open
    /// until it quits.
    static func placeForNewVault() -> Place {
        if let folder = restore() { return .folder(folder) }
        guard let iCloud = VaultPanels.iCloudDrive else { return .anywhere }

        let alert = NSAlert()
        alert.messageText = String(localized: "Keep your vaults in iCloud Drive › Agate?")
        alert.informativeText = String(localized: "Agate creates a “Agate” folder in iCloud Drive for your vaults, so they are on your iPhone too. macOS asks you to confirm iCloud Drive once.")
        alert.addButton(withTitle: String(localized: "Continue"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.addButton(withTitle: String(localized: "Choose Another Place…"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: break
        case .alertThirdButtonReturn: return .anywhere
        default: return .cancelled
        }

        let panel = NSOpenPanel()
        panel.title = String(localized: "Allow Agate to Use iCloud Drive")
        panel.message = String(localized: "Click Allow to create the Agate folder here.")
        panel.prompt = String(localized: "Allow")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = existingFolder ?? iCloud
        guard panel.runModal() == .OK, let chosen = panel.url else { return .cancelled }

        let folder = chosen.lastPathComponent == "Agate" ? chosen : chosen.appendingPathComponent("Agate", isDirectory: true)
        let accessing = chosen.startAccessingSecurityScopedResource()
        defer { if accessing { chosen.stopAccessingSecurityScopedResource() } }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let data = try? folder.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(data, forKey: key)
            }
            return .folder(folder)
        } catch {
            let failure = NSAlert()
            failure.messageText = String(localized: "Agate couldn’t create the Agate folder")
            failure.informativeText = error.localizedDescription + " " + String(localized: "Choose where to keep the new vault instead.")
            failure.runModal()
            return .anywhere
        }
    }

    /// The folder made the first time, if it is still there, open to
    /// Agate until it quits: a vault made in it is remembered by a bookmark
    /// of its own, which macOS only makes while the folder is open.
    private static func restore() -> URL? {
        if let opened, FileManager.default.fileExists(atPath: opened.path) { return opened }
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
        else { return nil }
        let accessing = url.startAccessingSecurityScopedResource()
        guard FileManager.default.fileExists(atPath: url.path) else {
            if accessing { url.stopAccessingSecurityScopedResource() }
            return nil
        }
        opened = url
        return url
    }

    /// The folder once `restore` has opened it.
    private static var opened: URL?
}
