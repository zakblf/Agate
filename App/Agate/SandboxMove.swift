import Foundation

/// Agate on the Mac ran in the App Sandbox until it started Claude Code and
/// Codex for the chat, which a sandboxed app can't. Out of it, its settings
/// and its Application Support folder are no longer in its container: the
/// first launch outside brings them over once, so the vaults, the index and
/// the notes' history are found where they were.
enum SandboxMove {
    private static let doneKey = "sandboxMove.done"

    static func bringOverIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey), let bundleID = Bundle.main.bundleIdentifier else { return }
        defer { defaults.set(true, forKey: doneKey) }
        let fileManager = FileManager.default
        let home = fileManager.homeDirectoryForCurrentUser
        let container = home.appending(path: "Library/Containers/\(bundleID)/Data/Library")
        guard fileManager.fileExists(atPath: container.path) else { return }

        // The settings, but those set since.
        let preferences = container.appending(path: "Preferences/\(bundleID).plist")
        if let data = try? Data(contentsOf: preferences),
           let old = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }

        // What Agate's folder in Application Support holds and the one here
        // does not: agate-mcp may have made this one already, for its index.
        let oldSupport = container.appending(path: "Application Support/Agate")
        guard let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let newSupport = support.appending(path: "Agate")
        guard let folders = try? fileManager.contentsOfDirectory(atPath: oldSupport.path) else { return }
        try? fileManager.createDirectory(at: newSupport, withIntermediateDirectories: true)
        for name in folders where !fileManager.fileExists(atPath: newSupport.appending(path: name).path) {
            try? fileManager.copyItem(at: oldSupport.appending(path: name), to: newSupport.appending(path: name))
        }
    }
}
