import SwiftUI
import UIKit
import VaultKit
import WebKit

/// A note's history, or its conflict, shown over the app: from the note's
/// page, from its menu in a list, or from the word that says a copy was kept.
struct NoteSheet: Identifiable {
    enum Kind { case history, conflict }

    let kind: Kind
    let document: NoteDocument
    var id: String { "\(kind) \(ObjectIdentifier(document))" }
}

extension MobileModel {
    /// Opens a note's history or its conflict, reading the note first when it
    /// is not open.
    func present(_ kind: NoteSheet.Kind, at url: URL) async {
        do {
            guard let document = try await session?.openDocument(at: url) else { return }
            noteSheet = NoteSheet(kind: kind, document: document)
        } catch {
            show(error)
        }
    }

    /// Writes a note as PDF, HTML or Markdown, then asks where to save it.
    func export(_ item: BaseItem, as format: NoteExport.Format) async {
        do {
            guard let document = try await session?.openDocument(at: item.url) else { return }
            NoteScreens.export(document, as: format, model: self)
        } catch {
            show(error)
        }
    }
}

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
                        .listRowBackground(Theme.card)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .pageBackground()
            .navigationTitle("Version History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    CloseButton { dismiss() }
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
    /// Compared once, not at each scroll.
    @State private var conflict: NoteConflict?
    @State private var isLoaded = false

    var body: some View {
        ScrollView {
            if let conflict {
                ConflictMergeView(
                    conflict: conflict,
                    mineTitle: String(localized: "Now"),
                    theirsTitle: version.date.formatted(date: .abbreviated, time: .shortened))
                    .padding(Theme.margin)
            } else if isLoaded {
                EmptyState(systemImage: "lock", message: String(localized: "This version can’t be read: its key is locked."))
                    .padding(Theme.margin)
            }
        }
        .background(Theme.page)
        .navigationTitle(version.date.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Restore This Version") {
                    guard model.session?.restore(version, into: document) == true else { return }
                    restored()
                    model.say(String(localized: "Version restored. The note as it was is kept in its history."))
                }
                .disabled(conflict == nil)
            }
        }
        .task {
            conflict = model.session?.readable(version).map { NoteConflict(mine: document.current, theirs: $0) }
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
    /// Whether they were looked for.
    @State private var isLoaded = false
    @State private var copy: URL?
    @State private var theirs: Note?
    /// Compared once, not at each choice.
    @State private var conflict: NoteConflict?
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
                    if let conflict {
                        ConflictMergeView(
                            conflict: conflict,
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
            .overlay {
                if isLoaded, copies.isEmpty {
                    EmptyState(systemImage: "checkmark.circle", message: String(localized: "This note has no other version."))
                }
            }
            .background(Theme.page)
            .navigationTitle("Resolve Conflict")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    CloseButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Merge") {
                        if let conflict { resolve(with: conflict.note(choosing: choices)) }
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
            isLoaded = true
        }
        .onChange(of: copy) { _, other in
            choices = [:]
            theirs = other.flatMap { model.session?.readableCopy($0) }
            conflict = theirs.map { NoteConflict(mine: document.current, theirs: $0) }
        }
    }

    private func resolve(with merged: Note) {
        guard let session = model.session, let copy else { return }
        do {
            try session.resolveConflict(of: document, copy: copy, with: merged)
            dismiss()
            model.say(String(localized: "Conflict resolved."))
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
            AppAppearance.windows.first(where: \.isKeyWindow)?.front?.present(picker, animated: true)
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
