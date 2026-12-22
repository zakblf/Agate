import SwiftUI
import VaultKit

/// The menu bar. Each menu's items are views of their own that read the
/// model themselves: a click on a base or a view updates the menus that
/// show it, never the app's scenes, whose every window and toolbar would
/// be refreshed with them. The Base and Note menus are AppKit's, made as
/// they open (`MenuBarMenus`).
struct AppCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // Reaches the main windows before any is open: Agate launched for
        // a folder from the Dock has none until it opens one.
        let _ = Vaults.shared.openFirstWindow = { [openWindow] in openWindow(id: "main") }
        CommandGroup(replacing: .newItem) {
            FileCommands()
        }
        CommandGroup(after: .textEditing) {
            SearchCommand()
        }
        CommandGroup(before: .sidebar) {
            ViewCommands()
        }
        CommandGroup(replacing: .sidebar) {
            SidebarCommand()
            ChatCommand()
        }
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { openWindow(id: ShortcutsView.windowID) }
                .keyboardShortcut("/")
        }
        CommandMenu("Go") {
            GoCommands()
        }
        CommandMenu("Vault") {
            FrontVault {
                VaultMenu()
            }
        }
    }
}

/// Shows or hides the sidebar of the window in front, which Agate lays out
/// itself rather than in the system's split view.
private struct SidebarCommand: View {
    /// The vault of the window in front.
    private var model: AppModel { Vaults.shared.front }

    var body: some View {
        Button(model.isSidebarVisible ? String(localized: "Hide Sidebar") : String(localized: "Show Sidebar")) {
            withAnimation(Theme.motion) { model.isSidebarVisible.toggle() }
        }
        .keyboardShortcut("s", modifiers: [.control, .command])
        .disabled(!model.isVaultOpen)
    }
}

/// Shows or hides the chat of the window in front, in its column on the
/// right. Not there while AI is off in Settings.
private struct ChatCommand: View {
    private var model: AppModel { Vaults.shared.front }

    var body: some View {
        if AISettings.shared.isOn {
            let isVisible = model.activeWindow?.isChatVisible ?? false
            Button(isVisible ? String(localized: "Hide Chat") : String(localized: "Show Chat")) {
                model.activeWindow?.isChatVisible.toggle()
            }
            .keyboardShortcut("j")
            .disabled(!model.isVaultOpen || model.activeWindow == nil)
        }
    }
}

/// New Note, New Tab, New Base and Category, and the vaults.
private struct FileCommands: View {
    /// The vault of the window in front.
    private var model: AppModel { Vaults.shared.front }

    var body: some View {
        Button("New Note") { model.createNote() }
            .keyboardShortcut("n")
            .disabled(!(model.activeWindow?.canCreateNote ?? !model.openBases.isEmpty))
        if let base = model.selectedBase, base.isOpen, let templates = base.config?.templates, templates.count > 1 {
            Menu("New Note from Template") {
                ForEach(templates) { template in
                    Button(template.name) { model.createNote(in: base, templateID: template.id) }
                }
            }
        }
        Button("New Tab") { model.newTab() }
            .keyboardShortcut("t")
            .disabled(!model.isVaultOpen)
        // ⌘W closes the tab, through the key monitor, before the window.
        Button("Close Tab") { model.closeActiveTab() }
            .disabled(!model.canCloseTab)
        Divider()
        Button("New Base…") { model.sheet = .name(.newBase(in: nil)) }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(!model.isVaultOpen)
        Button("New Collection…") { model.sheet = .name(.newCategory) }
            .disabled(!model.isVaultOpen)
        Divider()
        Button("Open Vault…") { VaultPanels.open(model) }
            .keyboardShortcut("o")
        Button("New Vault…") { VaultPanels.create(model) }
            .keyboardShortcut("n", modifiers: [.command, .option])
        Button("Import Notes…") { model.showImportAssistant() }
            .disabled(!model.isVaultOpen)
    }
}

private struct SearchCommand: View {
    /// The vault of the window in front.
    private var model: AppModel { Vaults.shared.front }

    var body: some View {
        Divider()
        Button("Search…") { model.isSearchPresented = true }
            .keyboardShortcut("k")
            .disabled(!model.isVaultOpen)
    }
}

/// The top of the View menu: the open view's filters, and each view of
/// the base with ⌃⌘1 to ⌃⌘9. The rest of the view is set in the
/// toolbar's Options panel.
private struct ViewCommands: View {
    /// The vault of the window in front.
    private var model: AppModel { Vaults.shared.front }

    var body: some View {
        let window = model.activeWindow
        let isBaseOpen = window?.showsViews == true
        Button("Add Filter…") { model.isFilterPanelOpen = true }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(!isBaseOpen)
        if let window, isBaseOpen, !window.viewNames.isEmpty {
            Divider()
            ForEach(Array(window.viewNames.prefix(9).enumerated()), id: \.element.id) { index, view in
                Toggle(view.name, isOn: Binding(get: { window.openViewID == view.id }, set: { _ in model.selectView(view.id) }))
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .control])
            }
        }
        Divider()
        TextSizeCommands()
        Divider()
    }
}

/// The size of the notes' text, as in Safari or Mail.
private struct TextSizeCommands: View {
    private var textSize: EditorTextSize { .shared }

    var body: some View {
        Button("Bigger Text") { textSize.grow() }
            .keyboardShortcut("+")
            .disabled(!textSize.canGrow)
        Button("Smaller Text") { textSize.shrink() }
            .keyboardShortcut("-")
            .disabled(!textSize.canShrink)
        Button("Actual Size") { textSize.reset() }
            .keyboardShortcut("0")
            .disabled(textSize.size == EditorTextSize.standard)
        Divider()
        Toggle("Show Markdown Source", isOn: Binding(get: { MarkdownSource.shared.isShown }, set: { MarkdownSource.shared.isShown = $0 }))
            .keyboardShortcut("u", modifiers: [.command, .option])
        // To the note being edited, whichever window it is in.
        Button("Go to Heading…") { NSApp.sendAction(#selector(MarkdownTextView.showOutline(_:)), to: nil, from: nil) }
            .keyboardShortcut("o", modifiers: [.command, .shift])
        Button("Fold Section") { NSApp.sendAction(#selector(MarkdownTextView.foldSection(_:)), to: nil, from: nil) }
            .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
        Button("Unfold Section") { NSApp.sendAction(#selector(MarkdownTextView.unfoldSection(_:)), to: nil, from: nil) }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
        Button("Unfold All") { NSApp.sendAction(#selector(MarkdownTextView.unfoldAll(_:)), to: nil, from: nil) }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .option, .shift])
    }
}

private struct GoCommands: View {
    /// The vault of the window in front.
    private var model: AppModel { Vaults.shared.front }

    var body: some View {
        Button("Back") { model.goBack() }
            .keyboardShortcut("[")
            .disabled(!model.canGoBack)
        Button("Forward") { model.goForward() }
            .keyboardShortcut("]")
            .disabled(!model.canGoForward)
        Divider()
        Button("Home") { model.openHome(inNewTab: false) }
            .keyboardShortcut("h", modifiers: [.command, .shift])
            .disabled(!model.isVaultOpen)
        Divider()
        Button("Next Tab") { model.selectAdjacentTab(1) }
            .keyboardShortcut("]", modifiers: [.command, .shift])
            .disabled(model.windows.count < 2)
        Button("Previous Tab") { model.selectAdjacentTab(-1) }
            .keyboardShortcut("[", modifiers: [.command, .shift])
            .disabled(model.windows.count < 2)
    }
}
