import AppKit
import SwiftUI
import VaultKit

/// True while CI drives the app, for screenshots or to time it: nothing is
/// saved to the user's tabs or preferences then.
@MainActor
enum ScriptedRun {
    static var isActive: Bool {
        #if DEBUG
        SnapshotMode.isActive || BenchmarkMode.isActive || MotionMode.isActive
        #elseif SCRIPTED_RUNS
        SnapshotMode.isActive || BenchmarkMode.isActive
        #else
        false
        #endif
    }

    #if DEBUG || SCRIPTED_RUNS
    /// The scroll view of the page shown: the largest one right of the
    /// sidebar, out of those not hidden.
    @MainActor
    static func pageScrollView(in window: NSWindow) -> NSScrollView? {
        var found: [NSScrollView] = []
        func walk(_ view: NSView) {
            guard !view.isHidden else { return }
            if let scrollView = view as? NSScrollView, scrollView.documentView != nil { found.append(scrollView) }
            view.subviews.forEach(walk)
        }
        if let root = window.contentView { walk(root) }
        return found
            .filter { $0.convert($0.bounds, to: nil).minX > 120 }
            .max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }
    #endif

    /// At launch: a scripted run starts without the windows an earlier run
    /// left, since one left hidden would come back hidden and never start
    /// the run, and its lines reach the log as they are printed.
    static func prepare() {
        guard isActive else { return }
        UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
        setvbuf(stdout, nil, _IOLBF, 0)
        #if DEBUG || SCRIPTED_RUNS
        if BenchmarkMode.isActive {
            print("BENCH-LOG launched")
            BenchmarkMode.printLaunchMarks()
            Perf.mark("App: started")
        }
        #endif
    }

    /// Runs the scripted run asked for at launch; false in a normal launch.
    static func run(_ model: AppModel) async -> Bool {
        #if DEBUG || SCRIPTED_RUNS
        if SnapshotMode.isActive {
            await SnapshotMode.run(model)
            return true
        }
        if BenchmarkMode.isActive {
            await BenchmarkMode.run(model)
            return true
        }
        #endif
        #if DEBUG
        if MotionMode.isActive {
            await MotionMode.run(model)
            return true
        }
        #endif
        return false
    }
}

// Built into debug builds and into release builds made to be timed, as
// `BenchmarkMode` is; never into the app people get.
#if DEBUG || SCRIPTED_RUNS

/// Lets CI take screenshots of the real app: when `AGATE_SNAPSHOT_DIR` is
/// set, the app opens `AGATE_DEMO_VAULT`, selects a base and a note, writes
/// PNGs of a 1440×900 window in light and dark mode (the note, the home
/// page and each kind of view), then quits.
@MainActor
enum SnapshotMode {
    private static var env: [String: String] { ProcessInfo.processInfo.environment }

    /// Read once: the environment is copied each time it is asked for.
    static let isActive = ProcessInfo.processInfo.environment["AGATE_SNAPSHOT_DIR"] != nil

    static func run(_ model: AppModel) async {
        guard let dir = env["AGATE_SNAPSHOT_DIR"], let vault = env["AGATE_DEMO_VAULT"] else { return }
        let output = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        NSApp.appearance = NSAppearance(named: .aqua)

        // CI screens are small; this window keeps the size we ask for.
        let window = UnconstrainedWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView, .unifiedTitleAndToolbar],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let windowModel = WindowModel(app: model)
        let hosting = NSHostingView(rootView: MainWindowRoot(window: windowModel).environment(model))
        // The toolbar, as a SwiftUI window would show it. The window
        // model sets the title itself.
        hosting.sceneBridgingOptions = [.toolbars]
        window.contentView = hosting
        window.toolbarStyle = .unified
        window.setFrame(NSRect(x: 0, y: 0, width: 1440, height: 900), display: true)
        window.orderFront(nil)
        for other in NSApp.windows where other !== window {
            other.orderOut(nil)
        }
        // The menus and the actions below act on this window.
        windowModel.window = window
        model.register(windowModel)
        model.activate(windowModel)

        model.open(URL(fileURLWithPath: vault), saveBookmark: false)
        // Two more vaults in the Vault menu's list, only drawn.
        model.spaces += [
            Space(bookmark: Data(), path: "/Snapshot/Work"),
            Space(bookmark: Data(), path: "/Snapshot/Archive"),
        ]
        if let base = env["AGATE_SNAPSHOT_BASE"] {
            // Bases were once named by their path through group folders.
            model.selectedBaseID = (base as NSString).lastPathComponent
        }
        try? await Task.sleep(for: .seconds(2))
        if let prefix = env["AGATE_SNAPSHOT_ITEM"], let item = model.items.first(where: { $0.title.hasPrefix(prefix) }) {
            model.selectedItemID = item.id
        }
        try? await Task.sleep(for: .seconds(2))
        #if DEBUG
        // The CSV import page, in light and dark mode, when asked.
        if let csvPath = env["AGATE_CSV"], !csvPath.isEmpty {
            await captureCSV(csvPath, window, model: model, output: output)
            exit(0)
        }
        #endif
        // Real questions to the apps named, when asked.
        if let apps = env["AGATE_TRY_CHAT"] {
            await tryChat(apps, window, windowModel: windowModel, model: model, output: output)
            exit(0)
        }
        // The chat's set alone, when asked.
        if env["AGATE_SNAPSHOT_CHAT"] != nil {
            await captureChat(window, windowModel: windowModel, model: model, output: output)
            exit(0)
        }
        capture(window, to: output.appendingPathComponent("1-note-light.png"))

        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("2-note-dark.png"))

        NSApp.appearance = NSAppearance(named: .aqua)
        model.openHome(inNewTab: false)
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("3-home-light.png"))
        // Home scrolled down, under the toolbar.
        if let scrollView = ScriptedRun.pageScrollView(in: window) {
            let clip = scrollView.contentView
            let origin = clip.bounds.origin
            clip.scroll(to: NSPoint(x: origin.x, y: origin.y + (clip.isFlipped ? 240 : -240)))
            scrollView.reflectScrolledClipView(clip)
            try? await Task.sleep(for: .seconds(1))
            capture(window, to: output.appendingPathComponent("3-home-scrolled-light.png"))
            clip.scroll(to: origin)
            scrollView.reflectScrolledClipView(clip)
        }
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("3-home-dark.png"))
        await captureScrolled(window, to: output.appendingPathComponent("3-home-scrolled-dark.png"))
        NSApp.appearance = NSAppearance(named: .aqua)
        // Home in a narrower window, as the toolbar lays its items out again.
        window.setFrame(NSRect(x: 0, y: 0, width: 1100, height: 900), display: true)
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("3-home-narrow-light.png"))
        // The sidebar hidden, the toolbar's items following it.
        withAnimation(Theme.motion) { windowModel.isSidebarVisible = false }
        try? await Task.sleep(for: .seconds(1))
        capture(window, to: output.appendingPathComponent("3-home-no-sidebar-light.png"))
        withAnimation(Theme.motion) { windowModel.isSidebarVisible = true }
        try? await Task.sleep(for: .seconds(1))
        window.setFrame(NSRect(x: 0, y: 0, width: 1440, height: 900), display: true)
        try? await Task.sleep(for: .seconds(1))

        let views: [(base: String, view: String, file: String)] = [
            ("Reads", "table", "5-table-light.png"),
            ("Reads", "cards", "6-cards-light.png"),
            ("Reads", "kanban", "7-kanban-light.png"),
            ("Reminders", "checklist", "8-checklist-light.png"),
        ]
        for shot in views where model.sidebar.flatMap(\.allBases).contains(where: { $0.id == shot.base }) {
            model.selectedBaseID = shot.base
            model.selectView(shot.view)
            try? await Task.sleep(for: .seconds(2))
            capture(window, to: output.appendingPathComponent(shot.file))
            // Scrolled, what the view shows under the toolbar.
            await captureScrolled(window, to: output.appendingPathComponent(shot.file.replacingOccurrences(of: "-light", with: "-scrolled-light")))
        }

        // A note open beside the table, then closed again.
        model.selectedBaseID = "Reads"
        model.selectView("table")
        try? await Task.sleep(for: .seconds(1))
        if let dune = model.items.first(where: { $0.title == "Dune" }) {
            model.selectedItemID = dune.id
            try? await Task.sleep(for: .seconds(2))
            capture(window, to: output.appendingPathComponent("22-table-note-light.png"))
            NSApp.appearance = NSAppearance(named: .darkAqua)
            try? await Task.sleep(for: .seconds(2))
            capture(window, to: output.appendingPathComponent("22-table-note-dark.png"))
            NSApp.appearance = NSAppearance(named: .aqua)
            model.selectedItemID = nil
            try? await Task.sleep(for: .seconds(2))
            capture(window, to: output.appendingPathComponent("22-table-closed-light.png"))
        }

        model.selectedBaseID = "Reads"
        model.selectView("cards")
        try? await Task.sleep(for: .seconds(1))
        if let dune = model.items.first(where: { $0.title == "Dune" }) {
            model.selectedItemID = dune.id
            try? await Task.sleep(for: .seconds(2))
            capture(window, to: output.appendingPathComponent("9-cards-note-light.png"))
            model.isNoteExpanded = true
            try? await Task.sleep(for: .seconds(1))
            capture(window, to: output.appendingPathComponent("11-note-full-light.png"))
        }
        NSApp.appearance = NSAppearance(named: .darkAqua)
        model.selectedItemID = nil
        model.selectView("kanban")
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("10-kanban-dark.png"))
        NSApp.appearance = NSAppearance(named: .aqua)
        model.selectView("list")
        await captureViewsOfNotes(window, model: model, output: output)

        // Encryption: a key kept in memory only (CI has no keychain to use).
        if let store = model.store, let key = try? Locker.setUp(in: store) {
            model.reloadSidebar()
            model.sheet = .recoveryWords(key.recoveryWords)
            try? await Task.sleep(for: .seconds(2))
            captureSheet(of: window, to: output.appendingPathComponent("12-recovery-key-light.png"))
            model.sheet = nil
            try? await Task.sleep(for: .seconds(1))
            if let base = model.sidebar.flatMap(\.allBases).first(where: { $0.id == "Reminders" }) {
                model.selectedBaseID = base.id
                try? await Task.sleep(for: .seconds(1))
                if let locked = try? Locker(store: store, key: key).lockBase(at: base.url) {
                    model.keyring.insert(locked.key, for: locked.id)
                    model.reloadSidebar()
                    model.selectedBaseID = store.relativePath(of: locked.url)
                    await model.refreshAll()
                }
                try? await Task.sleep(for: .seconds(2))
                capture(window, to: output.appendingPathComponent("13-locked-base-open-light.png"))
                model.lockNow()
                try? await Task.sleep(for: .seconds(2))
                capture(window, to: output.appendingPathComponent("14-locked-base-closed-light.png"))
            }
        }

        // The ⌘K palette.
        model.selectedBaseID = "Reads"
        model.isSearchPresented = true
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("19-palette-light.png"))
        // Something typed: the best note first, then the rest.
        (window.firstResponder as? NSTextView)?.insertText("Dun", replacementRange: NSRange(location: NSNotFound, length: 0))
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("19-palette-query-light.png"))
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("19-palette-query-dark.png"))
        NSApp.appearance = NSAppearance(named: .aqua)
        model.isSearchPresented = false
        try? await Task.sleep(for: .seconds(1))

        // The filters of a view in the Options panel, in light and dark mode.
        model.selectedBaseID = "Reads"
        model.selectView("table")
        try? await Task.sleep(for: .seconds(1))
        for (appearance, file) in [(NSAppearance.Name.aqua, "17-popover-light.png"), (.darkAqua, "18-popover-dark.png")] {
            NSApp.appearance = NSAppearance(named: appearance)
            model.isFilterPanelOpen = true
            try? await Task.sleep(for: .seconds(2))
            capture(shownPopover(besides: window) ?? window, to: output.appendingPathComponent(file))
            model.isFilterPanelOpen = false
            try? await Task.sleep(for: .seconds(1))
        }
        NSApp.appearance = NSAppearance(named: .aqua)

        // The fields of a base, in the Options panel.
        model.activeWindow?.optionsPath = OptionsPage.fields.path
        try? await Task.sleep(for: .seconds(2))
        capture(shownPopover(besides: window) ?? window, to: output.appendingPathComponent("21-fields-light.png"))
        model.activeWindow?.optionsPath = []
        try? await Task.sleep(for: .seconds(1))

        // The panel's first page, on covers, and a template drawn as its note.
        model.selectView("cards")
        var pages: [([OptionsPage], String)] = [([.root], "20-options-light.png")]
        if let template = model.selectedBase?.config?.templates.first {
            pages.append((OptionsPage.template.path, "23-templates-light.png"))
            pages.append((OptionsPage.templateEditor(template.id).path, "24-template-light.png"))
        }
        for (path, file) in pages {
            model.activeWindow?.optionsPath = path
            try? await Task.sleep(for: .seconds(2))
            if let popover = shownPopover(besides: window) {
                capture(popover, to: output.appendingPathComponent(file))
            }
            model.activeWindow?.optionsPath = []
            try? await Task.sleep(for: .seconds(1))
        }

        // More of the panel, in light and dark mode: the first page on
        // covers and on a table, the base's icon, the open view's page, the
        // sort.
        let morePages: [(view: String, path: [OptionsPage], file: String)] = [
            ("cards", [.root], "20-options-cards"),
            ("table", [.root], "20-options-table"),
            ("table", OptionsPage.icon.path, "25-icon"),
            ("cards", OptionsPage.view.path, "26-view-cards"),
            ("table", OptionsPage.view.path, "26-view-table"),
            ("table", OptionsPage.sort.path, "27-sort"),
        ]
        for page in morePages {
            model.selectView(page.view)
            for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
                NSApp.appearance = NSAppearance(named: appearance)
                model.activeWindow?.optionsPath = page.path
                try? await Task.sleep(for: .seconds(2))
                if let popover = shownPopover(besides: window) {
                    capture(popover, to: output.appendingPathComponent("\(page.file)-\(suffix).png"))
                }
                model.activeWindow?.optionsPath = []
                try? await Task.sleep(for: .seconds(1))
            }
        }
        NSApp.appearance = NSAppearance(named: .aqua)

        // The app's floating windows, in light and dark mode.
        var sheets: [(sheet: AppSheet, file: String)] = [
            (.name(.newCategory()), "30-name-sheet"),
            (.encryptionSetUp, "31-encryption-sheet"),
            (.recoveryEntry, "32-recovery-entry-sheet"),
            (.importAssistant(nil), "33-import-sheet"),
        ]
        if let base = model.sidebar.flatMap(\.allBases).first(where: { $0.isBase }) {
            sheets.append((.name(.renameFolder(base)), "34-rename-base"))
        }
        for shot in sheets {
            for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
                NSApp.appearance = NSAppearance(named: appearance)
                model.sheet = shot.sheet
                try? await Task.sleep(for: .seconds(2))
                captureSheet(of: window, to: output.appendingPathComponent("\(shot.file)-\(suffix).png"))
                model.sheet = nil
                try? await Task.sleep(for: .seconds(1))
            }
        }
        NSApp.appearance = NSAppearance(named: .aqua)

        let settings = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 420),
            styleMask: [.titled], backing: .buffered, defer: false)
        settings.contentView = NSHostingView(rootView: SettingsView().environment(model))
        settings.setContentSize(settings.contentView?.fittingSize ?? NSSize(width: 480, height: 420))
        settings.orderFront(nil)
        try? await Task.sleep(for: .seconds(1))
        capture(settings, to: output.appendingPathComponent("16-settings-light.png"))
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? await Task.sleep(for: .seconds(1))
        capture(settings, to: output.appendingPathComponent("16-settings-dark.png"))
        NSApp.appearance = NSAppearance(named: .aqua)
        settings.orderOut(nil)

        model.closeVault()
        try? await Task.sleep(for: .seconds(1))
        capture(window, to: output.appendingPathComponent("4-welcome-light.png"))
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? await Task.sleep(for: .seconds(1))
        capture(window, to: output.appendingPathComponent("4-welcome-dark.png"))

        print("snapshot: done")
        exit(0)
    }

    /// Each view of notes with a note open, its checkboxes and stars, and
    /// their empty states, in light and dark mode.
    private static func captureViewsOfNotes(_ window: NSWindow, model: AppModel, output: URL) async {
        func shoot(_ name: String) async {
            for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
                NSApp.appearance = NSAppearance(named: appearance)
                try? await Task.sleep(for: .seconds(1.5))
                capture(window, to: output.appendingPathComponent("\(name)-\(suffix).png"))
            }
            NSApp.appearance = NSAppearance(named: .aqua)
        }
        let bases = Set(model.sidebar.flatMap(\.allBases).map(\.id))
        if bases.contains("Reads") {
            model.selectedBaseID = "Reads"
            for (view, name) in [("list", "40-list"), ("table", "41-table"), ("cards", "42-cards"), ("kanban", "43-kanban")] {
                model.selectView(view)
                try? await Task.sleep(for: .seconds(1))
                model.selectedItemID = model.items.first { $0.title == "Dune" }?.id
                await shoot(name)
            }
            model.selectedItemID = nil
            model.selectView("list")
            await shoot("45-list-no-note")
            // A filter that hides every note.
            model.selectView("table")
            try? await Task.sleep(for: .seconds(1))
            if let view = model.currentView {
                var hiding = view
                hiding.filter = [FilterRule(field: "author", op: .is, value: "Nobody")]
                model.updateView(hiding)
                await shoot("46-table-no-match")
                model.updateView(view)
            }
            // Files held over the cards: the view lights.
            model.selectView("cards")
            try? await Task.sleep(for: .seconds(1))
            if let table = ScriptedRun.pageScrollView(in: window)?.documentView as? DropTableView {
                table.showDropHighlight()
                await shoot("49-cards-drop")
                table.hideDropHighlight()
            }
        }
        if bases.contains("Reminders") {
            model.selectedBaseID = "Reminders"
            model.selectView("checklist")
            try? await Task.sleep(for: .seconds(1))
            model.selectedItemID = model.visibleItems.first?.id
            await shoot("44-checklist")
            model.selectedItemID = nil
            // Its checkboxes in a table, grouped by the box.
            model.selectView("list")
            try? await Task.sleep(for: .seconds(1))
            if let view = model.currentView {
                var table = view
                table.type = .table
                table.show = ["done", "due"]
                table.groupBy = "done"
                model.updateView(table)
                await shoot("47-table-checkboxes")
                model.updateView(view)
            }
            model.selectView("checklist")
        }
        // A base without notes, in a table and a checklist.
        model.createBase(named: "Empty", in: nil)
        try? await Task.sleep(for: .seconds(1))
        model.addView(.table, named: "Table")
        await shoot("48-empty-table")
        model.addView(.list, named: "To Do")
        if var list = model.currentView {
            list.checkbox = "done"
            model.updateView(list)
        }
        await shoot("48-empty-checklist")
    }

    /// The page scrolled down a little, captured, then scrolled back.
    private static func captureScrolled(_ window: NSWindow, to url: URL) async {
        guard let scrollView = ScriptedRun.pageScrollView(in: window) else { return }
        let clip = scrollView.contentView
        let origin = clip.bounds.origin
        clip.scroll(to: NSPoint(x: origin.x, y: origin.y + (clip.isFlipped ? 160 : -160)))
        scrollView.reflectScrolledClipView(clip)
        try? await Task.sleep(for: .seconds(1))
        capture(window, to: url)
        clip.scroll(to: origin)
        scrollView.reflectScrolledClipView(clip)
    }

    /// The sheet shown over the window, captured alone.
    /// The panel or the popover shown over the window, if any.
    private static func shownPopover(besides window: NSWindow) -> NSWindow? {
        NSApp.windows.first {
            $0 !== window && $0.isVisible && String(describing: type(of: $0)).contains("Popover")
        }
    }

    private static func captureSheet(of window: NSWindow, to url: URL) {
        if let sheet = window.attachedSheet ?? window.sheets.first {
            capture(sheet, to: url)
        } else {
            capture(window, to: url)
        }
    }

    #if DEBUG
    /// Captures the CSV import page for a new base and an existing base, in
    /// light and dark mode, without activating the app.
    private static func captureCSV(
        _ path: String, _ window: NSWindow, model: AppModel, output: URL
    ) async {
        guard let draft = try? await CSVImportDraft.load(from: URL(fileURLWithPath: path)) else {
            print("snapshot: couldn't read CSV at \(path)")
            return
        }
        await draft.waitForAnalysis()
        model.sheet = .csvImport(draft)
        for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            NSApp.appearance = NSAppearance(named: appearance)
            try? await Task.sleep(for: .seconds(1.5))
            captureSheet(of: window, to: output.appendingPathComponent("csv-\(suffix).png"))
        }
        let bases = CSVImportDraft.unlockedBases(from: model.sidebar)
        let wanted = env["AGATE_CSV_BASE"] ?? "Reads"
        if let base = bases.first(where: { $0.id == wanted || $0.name == wanted }) ?? bases.first {
            draft.setDestination(.base(base))
            await draft.waitForAnalysis()
            for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
                NSApp.appearance = NSAppearance(named: appearance)
                try? await Task.sleep(for: .seconds(1.5))
                captureSheet(of: window, to: output.appendingPathComponent("csv-existing-\(suffix).png"))
            }
        }
        NSApp.appearance = NSAppearance(named: .aqua)
        model.sheet = nil
    }
    #endif

    /// Asks the window server for the window as it is on screen, Liquid
    /// Glass included; falls back to drawing the views when that fails.
    static func capture(_ window: NSWindow, to url: URL) {
        try? FileManager.default.removeItem(at: url)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l\(window.windowNumber)", url.path]
        if (try? process.run()) != nil {
            process.waitUntilExit()
            if FileManager.default.fileExists(atPath: url.path) {
                print("snapshot: captured \(url.path)")
                return
            }
        }
        draw(window, to: url)
    }

    private static func draw(_ window: NSWindow, to url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("snapshot: wrote \(url.path)")
    }
}

private final class UnconstrainedWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

#endif
