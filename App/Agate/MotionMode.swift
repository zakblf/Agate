import AppKit
import SwiftUI
import VaultKit

// Built into debug builds only, as `SnapshotMode` is.
#if DEBUG

/// Films the views' motion so it can be checked frame by frame without a
/// screen recording: when `AGATE_MOTION_DIR` is set, the app opens
/// `AGATE_DEMO_VAULT`, plays each motion of the Cards, Board and List views
/// (the cards arriving, the card under the pointer rising, a sort, a note
/// opening) and writes what the window shows every 1/30 s as PNGs, from
/// the layers as they are on screen at that moment, then quits. With
/// `AGATE_MOTION_CHAT`, only the chat's, then `AGATE_MOTION_LOOPS` times
/// between its card and the page.
@MainActor
enum MotionMode {
    static let isActive = ProcessInfo.processInfo.environment["AGATE_MOTION_DIR"] != nil

    static func run(_ model: AppModel) async {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["AGATE_MOTION_DIR"], let vault = env["AGATE_DEMO_VAULT"] else { return }
        let output = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        CardMotion.slowdown = Double(env["AGATE_MOTION_SLOWDOWN"] ?? "") ?? 1
        NSApp.appearance = NSAppearance(named: .aqua)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .unifiedTitleAndToolbar],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let windowModel = WindowModel(app: model)
        let hosting = NSHostingView(rootView: MainWindowRoot(window: windowModel).environment(model))
        hosting.sceneBridgingOptions = [.toolbars]
        window.contentView = hosting
        window.toolbarStyle = .unified
        window.setFrame(NSRect(x: 0, y: 0, width: 1280, height: 800), display: true)
        window.orderFront(nil)
        for other in NSApp.windows where other !== window { other.orderOut(nil) }
        windowModel.window = window
        model.register(windowModel)
        model.activate(windowModel)
        model.open(URL(fileURLWithPath: vault), saveBookmark: false)
        try? await Task.sleep(for: .seconds(2))
        model.selectedBaseID = env["AGATE_MOTION_BASE"] ?? "Reads"
        model.selectView("table")
        try? await Task.sleep(for: .seconds(2))

        // The chat alone: its card opening, growing into the page and back.
        if env["AGATE_MOTION_CHAT"] != nil {
            let (conversation, changes) = SnapshotMode.sampleChat(model: SnapshotMode.previewModels())
            windowModel.chat.preview(conversation, pending: changes)
            windowModel.isChatVisible = true
            await film(window, "15-chat-open", seconds: 0.6, to: output)
            windowModel.isChatWide = true
            await film(window, "16-chat-page", seconds: 0.8, to: output)
            windowModel.isChatWide = false
            await film(window, "17-chat-back", seconds: 0.8, to: output)
            windowModel.chat.startNew()
            try? await Task.sleep(for: .milliseconds(500))
            windowModel.isChatWide = true
            await film(window, "19-chat-empty-page", seconds: 0.8, to: output)
            windowModel.isChatWide = false
            try? await Task.sleep(for: .milliseconds(500))
            windowModel.isChatVisible = false
            await film(window, "18-chat-close", seconds: 0.6, to: output)
            windowModel.chat.preview(conversation, pending: changes)
            // The same without the filming, which slows them.
            for (name, change) in [("open", { windowModel.isChatVisible = true }),
                                   ("page", { windowModel.isChatWide = true }),
                                   ("back", { windowModel.isChatWide = false })] as [(String, () -> Void)] {
                change()
                await pace(name)
            }
            // Again and again, while a profiler looks.
            for _ in 0..<(Int(env["AGATE_MOTION_LOOPS"] ?? "") ?? 0) {
                windowModel.isChatWide.toggle()
                await pace("again")
            }
            print("motion: done")
            NSApp.terminate(nil)
            return
        }

        // The cards arriving as the Cards view shows.
        model.selectView("cards")
        await film(window, "01-cards-enter", seconds: 1.2, to: output)
        try? await Task.sleep(for: .seconds(0.5))

        // The card under the pointer rising, then settling back.
        if let table = pageTable(in: window), let cards = table.dataSource as? CardsController {
            cards.hover(at: NSPoint(x: Theme.wellPadding + 60, y: table.rect(ofRow: 0).minY + 80))
            await film(window, "02-cards-hover", seconds: 0.7, to: output)
            cards.hover(at: nil)
            await film(window, "03-cards-unhover", seconds: 0.5, to: output)
        } else {
            print("motion: no Cards table")
        }

        // A sort: the cards glide to their places.
        if var view = model.currentView {
            let original = view.sort
            view.sort = [SortRule(field: "title", dir: .desc)]
            model.updateView(view)
            await film(window, "04-cards-sort", seconds: 0.8, to: output)
            view.sort = original
            model.updateView(view)
            try? await Task.sleep(for: .seconds(1))
        }

        // The List view: its cards arriving, one rising.
        model.selectView("list")
        await film(window, "05-list-enter", seconds: 1.2, to: output)
        if let table = pageTable(in: window), let list = table.dataSource as? ChecklistController, table.numberOfRows > 2 {
            let row = table.rect(ofRow: 2)
            list.hover(at: NSPoint(x: row.midX, y: row.minY + ChecklistController.rowHeight / 2))
            await film(window, "06-list-hover", seconds: 0.6, to: output)
            list.hover(at: nil)
            try? await Task.sleep(for: .seconds(0.5))
        }

        // The Board: its cards arriving, one rising.
        model.selectView("kanban")
        await film(window, "07-board-enter", seconds: 1.2, to: output)
        if let column = boardColumnTable(in: window) {
            column.column?.hover(at: NSPoint(x: 60, y: column.rect(ofRow: 0).minY + 40))
            await film(window, "08-board-hover", seconds: 0.6, to: output)
            column.column?.hover(at: nil)
            try? await Task.sleep(for: .seconds(0.5))
        }

        // Back from Home.
        model.selectView("cards")
        try? await Task.sleep(for: .seconds(1.5))
        model.selectedBaseID = nil
        try? await Task.sleep(for: .seconds(1.5))
        model.selectedBaseID = env["AGATE_MOTION_BASE"] ?? "Reads"
        await film(window, "09-back-from-home", seconds: 1.2, to: output)

        // A note opening beside the view, then closing.
        if let item = model.activeWindow?.visibleItems.first {
            model.open(item)
            await film(window, "10-note-open", seconds: 0.8, to: output)
            model.activeWindow?.selectedItemID = nil
            await film(window, "11-note-close", seconds: 0.7, to: output)
        }

        // A full-page note opening and returning to each layout or Home.
        for origin in ["list", "table", "cards", "kanban", "home"] {
            let fromHome = origin == "home"
            let id = fromHome ? "cards" : origin
            model.selectView(id)
            guard let original = model.currentView, original.id == id,
                  let item = windowModel.visibleItems.first(where: { $0.kind == .note })
            else {
                print("motion: no note to open in \(id)")
                continue
            }
            var full = original
            full.open = .full
            model.updateView(full)
            try? await Task.sleep(for: .milliseconds(500))
            let baseID = windowModel.selectedBaseID
            if fromHome {
                windowModel.selectedBaseID = nil
                try? await Task.sleep(for: .milliseconds(500))
                windowModel.openNoteFromHome(item)
            } else {
                model.open(item, inNewTab: false)
            }
            if windowModel.isNoteExpanded {
                await film(window, "13-note-full-\(origin)-open", seconds: 0.6, to: output)
                windowModel.closeNote()
                await film(window, "14-note-full-\(origin)-close", seconds: 0.6, to: output)
            } else {
                print("motion: note did not open full-page in \(origin)")
                windowModel.closeNote()
            }
            if fromHome {
                if windowModel.selectedBaseID != nil { print("motion: note did not close back to Home") }
                windowModel.selectedBaseID = baseID
            }
            model.updateView(original)
        }

        // Dark mode, the cards arriving.
        NSApp.appearance = NSAppearance(named: .darkAqua)
        model.selectView("list")
        try? await Task.sleep(for: .seconds(1))
        model.selectView("cards")
        await film(window, "12-cards-enter-dark", seconds: 1.2, to: output)

        print("motion: done")
        NSApp.terminate(nil)
    }

    /// The window every 1/30 s for `seconds`, as numbered PNGs.
    private static func film(_ window: NSWindow, _ name: String, seconds: Double, to output: URL) async {
        let count = Int(seconds * 30)
        let start = ContinuousClock.now
        var slowest = Duration.zero
        var total = Duration.zero
        for index in 0..<count {
            let before = ContinuousClock.now
            frame(window, to: output.appendingPathComponent(String(format: "%@-%02d.png", name, index)))
            let took = ContinuousClock.now - before
            slowest = max(slowest, took)
            total += took
            let next = start + .milliseconds(Int(Double(index + 1) * 1000 / 30))
            try? await Task.sleep(until: next, clock: .continuous)
        }
        // How long taking a frame took: past 33 ms, frames repeat because
        // of the filming itself.
        print("motion: filmed \(name), frames took \(total / max(count, 1)) on average, \(slowest) at most")
    }

    /// How long the main thread kept a motion waiting, at worst: past
    /// 16 ms, a frame was late.
    private static func pace(_ name: String) async {
        var longest = Duration.zero
        var late = 0
        var last = ContinuousClock.now
        let end = last + .milliseconds(700)
        while last < end {
            try? await Task.sleep(for: .milliseconds(2))
            let now = ContinuousClock.now
            longest = max(longest, now - last)
            if now - last > .milliseconds(16) { late += 1 }
            last = now
        }
        print("motion: chat \(name), \(late) waits past 16 ms, \(longest) at most")
    }

    /// What the window shows now: its layers as they are on screen, in
    /// the middle of their animations.
    private static func frame(_ window: NSWindow, to url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView, let layer = view.layer else { return }
        let size = view.bounds.size
        guard size.width > 0, size.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        (layer.presentation() ?? layer).render(in: context)
        guard let image = context.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// The open view's table: the Cards view's or the List view's.
    private static func pageTable(in window: NSWindow) -> NSTableView? {
        var found: [NSTableView] = []
        func walk(_ view: NSView) {
            guard !view.isHidden else { return }
            if let table = view as? NSTableView, table.dataSource is CardsController || table.dataSource is ChecklistController {
                found.append(table)
            }
            view.subviews.forEach(walk)
        }
        if let root = window.contentView { walk(root) }
        return found.first
    }

    /// The first column of the open Board.
    private static func boardColumnTable(in window: NSWindow) -> BoardColumnTable? {
        var found: BoardColumnTable?
        func walk(_ view: NSView) {
            guard found == nil, !view.isHidden else { return }
            if let table = view as? BoardColumnTable { found = table }
            view.subviews.forEach(walk)
        }
        if let root = window.contentView { walk(root) }
        return found
    }
}

#endif
