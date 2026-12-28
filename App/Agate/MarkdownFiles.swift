import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Markdown files opened from the Finder, from Quick Look's "Open with
/// Agate" or by a double-click once Agate opens them: a note of a vault
/// Agate knows opens in that vault; another says where it is not.
@MainActor
enum MarkdownFiles {
    /// Markdown, as the system and Obsidian name it.
    static let type = UTType("net.daringfireball.markdown") ?? .plainText

    static func isMarkdown(_ url: URL) -> Bool {
        ["md", "markdown"].contains(url.pathExtension.lowercased())
    }

    /// Opens a Markdown file: its note, in its vault.
    static func open(_ url: URL) {
        Vaults.shared.fileOrPageArrived()
        Task {
            for _ in 0..<100 where !Vaults.shared.isRestored {
                try? await Task.sleep(for: .milliseconds(100))
            }
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            // The deepest vault holding the file, for a vault inside a folder of another.
            let found = Vaults.shared.spaces
                .map { (space: $0, root: URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().path + "/") }
                .filter { path.hasPrefix($0.root) }
                .max { $0.root.count < $1.root.count }
            guard let found else { return notInAVault(url) }
            WebSaveHandler.shared.open(path: String(path.dropFirst(found.root.count)), vault: found.space.id.uuidString)
        }
    }

    private static func notInAVault(_ url: URL) {
        let alert = NSAlert()
        alert.messageText = String(localized: "“\(url.deletingPathExtension().lastPathComponent)” is not in a vault")
        alert.informativeText = String(localized: "Agate opens the notes of its vaults. To bring this one in, use Import Notes… with its folder.")
        alert.addButton(withTitle: String(localized: "OK"))
        NSApp.activate()
        alert.runModal()
    }

    /// Whether Markdown files open in Agate by default.
    static var isDefault: Bool {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: type) else { return false }
        return Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    /// Makes Agate the app for Markdown files; macOS asks to confirm.
    static func makeDefault() async -> Bool {
        do {
            try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type)
        } catch {
            return false
        }
        return isDefault
    }
}

/// Settings' row for Markdown files: whether they open in Agate, and a
/// button that makes it so.
struct MarkdownDefaultRow: View {
    @State private var isDefault = MarkdownFiles.isDefault

    var body: some View {
        LabeledContent {
            if isDefault {
                Text("Default App")
                    .foregroundStyle(Theme.secondaryText)
            } else {
                Button("Make Default") {
                    Task { isDefault = await MarkdownFiles.makeDefault() }
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Open Markdown Files in Agate")
                Text("A note of one of your vaults opens in it, from the Finder or Quick Look.")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isDefault = MarkdownFiles.isDefault
        }
    }
}
