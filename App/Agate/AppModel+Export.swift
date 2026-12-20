import AppKit
import UniformTypeIdentifiers
import VaultKit
import WebKit

/// Exporting a note, and finding the conflict a note is part of.
extension AppModel {
    /// The note to resolve a conflict for: the note itself when copies
    /// were kept next to it, or the note a copy was kept of.
    func conflictedNote(_ url: URL) -> URL? {
        guard let store else { return nil }
        if let original = NoteConflict.original(of: url, store: store) { return original }
        return NoteConflict.copies(of: url, store: store).isEmpty ? nil : url
    }

    func exportMenu(for item: BaseItem) -> MenuEntry {
        .submenu(String(localized: "Export"), "square.and.arrow.up", NoteExport.Format.allCases.map { format in
            MenuEntry.action(format.title) { [weak self] in self?.export(item, as: format) }
        })
    }

    /// Asks where to save the note, then writes it as PDF, HTML or
    /// Markdown. A locked note is written in clear, as it is shown.
    func export(_ item: BaseItem, as format: NoteExport.Format) {
        guard let session else { return }
        Task {
            do {
                let document = try await session.openDocument(at: item.url)
                guard !document.isSealed else { throw LockError.locked }
                let note = document.current
                let title = document.title
                let panel = NSSavePanel()
                panel.nameFieldStringValue = title + "." + format.fileExtension
                panel.allowedContentTypes = [UTType(filenameExtension: format.fileExtension) ?? .data]
                panel.canCreateDirectories = true
                guard panel.runModal() == .OK, let url = panel.url else { return }
                let base = item.url.deletingLastPathComponent()
                let html = { NoteExport.html(note, title: title) { self.imageURL(for: $0, in: base) } }
                switch format {
                case .markdown:
                    try Data(NoteExport.markdown(note).utf8).write(to: url, options: .atomic)
                case .html:
                    try Data(html().utf8).write(to: url, options: .atomic)
                case .pdf:
                    try await NotePDF.write(html: html(), to: url)
                }
                showToast(String(localized: "Exported “\(url.lastPathComponent)”."))
            } catch {
                show(error)
            }
        }
    }
}

/// A web page laid out on A4 pages by WebKit, as Safari prints it.
@MainActor
enum NotePDF {
    static func write(html: String, to url: URL) async throws {
        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 595, height: 842)
        info.topMargin = 48
        info.bottomMargin = 48
        info.leftMargin = 54
        info.rightMargin = 54
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url

        let webView = try await PrintablePage.load(html)
        // WebKit prints only from a window, and only through a modal run;
        // this one is never shown, nor is any panel.
        let window = NSWindow(contentRect: webView.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        defer { window.contentView = nil }
        let operation = webView.printOperation(with: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.view?.frame = webView.bounds
        let done = PrintDone()
        let success = await withCheckedContinuation { continuation in
            done.wait(continuation)
            operation.runModal(
                for: window, delegate: done,
                didRun: #selector(PrintDone.printOperationDidRun(_:success:contextInfo:)), contextInfo: nil)
        }
        withExtendedLifetime(done) {}
        guard success, FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileWriteUnknown) }
    }
}

/// Hears when a print run ends. AppKit calls it from the print
/// operation's own thread, not the main one, so it is not isolated to the
/// main actor: it only resumes the continuation, which any thread may do.
private final class PrintDone: NSObject, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?

    func wait(_ continuation: CheckedContinuation<Bool, Never>) {
        lock.withLock { self.continuation = continuation }
    }

    @objc nonisolated func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        let continuation = lock.withLock {
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(returning: success)
    }
}
