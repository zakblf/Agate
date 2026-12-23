import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VaultKit

extension AppModel {
    /// Whether a file dropped from the Finder can join a base: a note, a
    /// PDF or an image, not a folder or a locked file.
    static func canAdd(_ file: URL) -> Bool {
        guard let kind = ItemKind(fileExtension: file.pathExtension), kind != .locked else { return false }
        return (try? file.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true
    }

    /// Copies notes, PDFs and images dropped from the Finder into a base,
    /// the originals staying where they were. A Markdown file becomes a
    /// note, a PDF or an image a file of the base; a locked base seals
    /// each one as it arrives, so nothing is written there in clear. Each
    /// copy gets `properties`, such as the value of the board's column it
    /// was dropped in. Returns whether there was anything to add.
    @discardableResult
    func addFiles(_ files: [URL], to base: SidebarNode, properties: [Property] = []) -> Bool {
        let files = files.filter(Self.canAdd)
        guard store != nil, !files.isEmpty, base.kind != .category else { return false }
        switch base.kind {
        case .base:
            guard let store else { return false }
            var added: [URL] = []
            do {
                for file in files {
                    guard let url = try Self.reading(file, { try store.copyItem(from: $0, toBase: base.url) }) else { continue }
                    added.append(url)
                    if !properties.isEmpty {
                        try store.updateProperties(at: url) { values in
                            for property in properties { values[property.key] = property.value }
                        }
                    }
                }
            } catch {
                show(error)
            }
            didAdd(added, to: base)
        case .lockedBase:
            withKey(of: base) { [weak self] key in
                guard let self, let store = self.store else { return }
                let locker = Locker(store: store, key: key)
                var added: [URL] = []
                defer { self.didAdd(added, to: base) }
                for file in files {
                    let data = try Self.reading(file) { try Data(contentsOf: $0) }
                    let kind = ItemKind(fileExtension: file.pathExtension)
                    let title = (try? VaultStore.sanitize(file.deletingPathExtension().lastPathComponent)) ?? String(localized: "Untitled")
                    let name = title + "." + (kind == .note ? "md" : file.pathExtension.lowercased())
                    let url = try locker.addItem(data, named: name, inFolder: base.url)
                    added.append(url)
                    if !properties.isEmpty {
                        try locker.updateProperties(at: url) { values in
                            for property in properties { values[property.key] = property.value }
                        }
                    }
                }
            }
        case .category:
            break
        }
        return true
    }

    /// Runs `read` on a dropped file with the access the drag gave to it.
    private static func reading<T>(_ file: URL, _ read: (URL) throws -> T) throws -> T {
        let accessing = file.startAccessingSecurityScopedResource()
        defer { if accessing { file.stopAccessingSecurityScopedResource() } }
        return try read(file)
    }

    /// Shows the copies, and offers to take them back out.
    private func didAdd(_ added: [URL], to base: SidebarNode) {
        guard let store, !added.isEmpty else { return }
        Task {
            for url in added { await session?.refresh(file: url) }
            reloadSidebar()
            await reloadItems()
        }
        let first = added[0].pathExtension == VaultLayout.lockedNoteExtension
            ? String(localized: "Locked Note") : store.title(of: added[0])
        let message = added.count == 1
            ? String(localized: "Added “\(first)” to \(base.name)")
            : String(localized: "Added \(added.count) files to \(base.name)")
        offerUndo(message, action: String(localized: "Add Files")) { model in
            guard let store = model.store else { return }
            for url in added {
                if let item = model.item(atPath: store.relativePath(of: url)) { model.closeEverywhere(item) }
                _ = try? store.setAside(url)
            }
            model.reloadSidebar()
            Task { await model.reloadItems() }
        }
    }
}

/// Reads the files of a drag from the Finder, from what SwiftUI hands a
/// drop, and answers the AppKit views' drags.
@MainActor
enum FileDrop {
    static let types: [UTType] = [.fileURL]

    /// The dropped files, once they are all read, in the drag's order.
    static func load(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !files.isEmpty else { return completion([]) }
        let read = Loads(count: files.count, completion: completion)
        for (index, provider) in files.enumerated() {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                Task { @MainActor in read.add(url, at: index) }
            }
        }
    }

    /// The files read so far, handed on once the last one is in.
    @MainActor
    private final class Loads {
        private var urls: [URL?]
        private var left: Int
        private let completion: @MainActor ([URL]) -> Void

        init(count: Int, completion: @escaping @MainActor ([URL]) -> Void) {
            urls = Array(repeating: nil, count: count)
            left = count
            self.completion = completion
        }

        func add(_ url: URL?, at index: Int) {
            urls[index] = url
            left -= 1
            if left == 0 { completion(urls.compactMap { $0 }) }
        }
    }

    /// The files of a drag that can join a base, for the AppKit views.
    static func files(in info: any NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        return (urls ?? []).filter(AppModel.canAdd)
    }

    /// What a view of a base answers a drag held over it: a copy when it
    /// carries files that can join the base.
    static func operation(for info: any NSDraggingInfo, base: SidebarNode?) -> NSDragOperation {
        guard let base, base.kind != .category, !files(in: info).isEmpty else { return [] }
        return .copy
    }

    /// The files of a drop on a view, copied into its base.
    static func accept(_ info: any NSDraggingInfo, model: AppModel, base: SidebarNode?, properties: [Property] = []) -> Bool {
        guard let base else { return false }
        return model.addFiles(files(in: info), to: base, properties: properties)
    }
}

// MARK: Drop highlight

/// The table of a view of notes, which lights where files from the Finder
/// will land (`showDropHighlight`) in place of the frame the system draws.
class DropTableView: NoteTable {
    override init(frame: NSRect) {
        super.init(frame: frame)
        draggingDestinationFeedbackStyle = .none
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        hideDropHighlight()
    }

    /// Files from the Finder held over the view: it lights whole, and they
    /// are copied into the base.
    func answerFiles(_ info: any NSDraggingInfo, base: SidebarNode?) -> NSDragOperation {
        let operation = FileDrop.operation(for: info, base: base)
        if operation.isEmpty {
            hideDropHighlight()
        } else {
            setDropRow(-1, dropOperation: .on)
            showDropHighlight()
        }
        return operation
    }

    /// Lights where a drop will land: the whole view on screen, or `cell`,
    /// a rect of the table.
    func showDropHighlight(cell: NSRect? = nil) {
        guard let scrollView = enclosingScrollView else { return }
        let highlight = scrollView.subviews.lazy.compactMap { $0 as? DropHighlight }.first ?? {
            let highlight = DropHighlight()
            scrollView.addSubview(highlight)
            return highlight
        }()
        let frame: NSRect
        if let cell {
            frame = scrollView.convert(cell, from: self).insetBy(dx: 2, dy: 2)
            highlight.radius = Theme.cellRadius
        } else {
            // What shows of the view, below the toolbar.
            let top = scrollView.contentInsets.top
            var area = scrollView.bounds
            area.size.height = max(0, area.height - top)
            if scrollView.isFlipped { area.origin.y += top }
            frame = area.insetBy(dx: 8, dy: 8)
            highlight.radius = Theme.blockRadius
        }
        if highlight.frame != frame {
            highlight.frame = frame
            highlight.needsDisplay = true
        }
    }

    func hideDropHighlight() {
        enclosingScrollView?.subviews.first { $0 is DropHighlight }?.removeFromSuperview()
    }
}

/// The light blue over a view while files are held over it, the same as
/// a board's column, a base in the sidebar or an Image field. Clicks and
/// drags go through it, to the view.
final class DropHighlight: NSView {
    var radius = Theme.blockRadius {
        didSet { if radius != oldValue { needsDisplay = true } }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        CellDrawing.accentFill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
}
