import SwiftUI
import UIKit
import VaultKit
import WebKit

/// A note's past versions, newest first; one opens on what it changes
/// against the note now, with Restore.
struct VersionHistoryScreen: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let document: NoteDocument
    @State private var versions: [NoteVersion] = []

    var body: some View {
        NavigationStack {
            Group {
                if versions.isEmpty {
                    EmptyState(
                        systemImage: "clock.arrow.circlepath",
                        message: String(localized: "No earlier version yet. Agate keeps one every five minutes while a note changes, for seven days, on this iPhone only."))
                        .padding(Theme.margin)
                } else {
                    List(versions) { version in
                        NavigationLink {
                            VersionScreen(document: document, version: version) { dismiss() }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(version.date, format: .relative(presentation: .named))
                                    .font(Theme.bodyMedium)
                                Text(version.date, format: .dateTime.weekday().day().month().hour().minute())
                                    .font(Theme.small)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Version History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { versions = model.session?.versions(of: document) ?? [] }
    }
}

private struct VersionScreen: View {
    @Environment(MobileModel.self) private var model
    let document: NoteDocument
    let version: NoteVersion
    let restored: () -> Void
    @State private var note: Note?
    @State private var isLoaded = false

    var body: some View {
        ScrollView {
            if let note {
                ConflictMergeView(
                    conflict: NoteConflict(mine: document.current, theirs: note),
                    mineTitle: String(localized: "Now"),
                    theirsTitle: version.date.formatted(date: .abbreviated, time: .shortened))
                    .padding(Theme.margin)
            } else if isLoaded {
                EmptyState(systemImage: "lock", message: String(localized: "This version can’t be read: its key is locked."))
                    .padding(Theme.margin)
            }
        }
        .navigationTitle(version.date.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Restore") {
                    if model.session?.restore(version, into: document) == true { restored() }
                }
                .disabled(note == nil)
            }
        }
        .task {
            note = model.session?.readable(version)
            isLoaded = true
        }
    }
}

/// A note and a copy its conflict left, difference after difference:
/// keep this version, the other, or pick a side at each difference and
/// merge. The version left out goes to the Trash.
struct ConflictScreen: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let document: NoteDocument
    @State private var copies: [URL] = []
    @State private var copy: URL?
    @State private var theirs: Note?
    @State private var choices: [Int: NoteConflict.Choice] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if copies.count > 1 {
                        Picker("Other Version", selection: $copy) {
                            ForEach(copies, id: \.self) { other in
                                Text(other.deletingPathExtension().lastPathComponent).tag(Optional(other))
                            }
                        }
                    }
                    if let theirs {
                        ConflictMergeView(
                            conflict: conflict(theirs),
                            mineTitle: String(localized: "This Version"),
                            theirsTitle: copy?.deletingPathExtension().lastPathComponent ?? String(localized: "The Other"),
                            choices: $choices)
                        Text("The version left out goes to the Trash. The note as it was stays in its history.")
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .padding(Theme.margin)
            }
            .navigationTitle("Resolve Conflict")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Merge") {
                        if let theirs { resolve(with: conflict(theirs).note(choosing: choices)) }
                    }
                    .disabled(theirs == nil)
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Keep This Version") { resolve(with: document.current) }
                        .disabled(theirs == nil)
                    Spacer()
                    Button("Keep the Other") {
                        if let theirs { resolve(with: theirs) }
                    }
                    .disabled(theirs == nil)
                }
            }
        }
        .task {
            copies = model.session?.conflictCopies(of: document) ?? []
            copy = copies.first
        }
        .onChange(of: copy) { _, other in
            choices = [:]
            theirs = other.flatMap { model.session?.readableCopy($0) }
        }
    }

    private func conflict(_ theirs: Note) -> NoteConflict {
        NoteConflict(mine: document.current, theirs: theirs)
    }

    private func resolve(with merged: Note) {
        guard let session = model.session, let copy else { return }
        do {
            try session.resolveConflict(of: document, copy: copy, with: merged)
            dismiss()
        } catch {
            model.show(error)
        }
    }
}

enum NoteScreens {
    /// Writes the note as PDF, HTML or Markdown in a temporary file, then
    /// asks where to save it in Files.
    @MainActor static func export(_ document: NoteDocument, as format: NoteExport.Format, model: MobileModel) {
        guard !document.isSealed else { return model.show(LockError.locked) }
        let note = document.current
        let title = document.title
        let base = document.url.deletingLastPathComponent()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
        let url = folder.appendingPathComponent((try? VaultStore.sanitize(title)) ?? "Note").appendingPathExtension(format.fileExtension)
        Task {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let html = { NoteExport.html(note, title: title) { model.imageURL(for: $0, in: base) } }
                switch format {
                case .markdown: try Data(NoteExport.markdown(note).utf8).write(to: url, options: .atomic)
                case .html: try Data(html().utf8).write(to: url, options: .atomic)
                case .pdf: try await pdf(html: html()).write(to: url, options: .atomic)
                }
            } catch {
                return model.show(error)
            }
            let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
            var controller = UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
            while let presented = controller?.presentedViewController { controller = presented }
            controller?.present(picker, animated: true)
        }
    }

    /// A web page laid out on A4 pages by WebKit, as Safari prints it.
    @MainActor static func pdf(html: String) async throws -> Data {
        let webView = try await PrintablePage.load(html)
        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(webView.viewPrintFormatter(), startingAtPageAt: 0)
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        renderer.setValue(page, forKey: "paperRect")
        renderer.setValue(page.insetBy(dx: 54, dy: 48), forKey: "printableRect")
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, page, nil)
        renderer.prepare(forDrawingPages: NSRange(location: 0, length: renderer.numberOfPages))
        for index in 0..<renderer.numberOfPages {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: index, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()
        withExtendedLifetime(webView) {}
        return data as Data
    }
}
