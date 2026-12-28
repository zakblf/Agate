import SwiftUI
import VaultKit

/// A note's past versions: the list on the left, newest first, and on the
/// right what the one picked changes against the note now, with Restore.
struct VersionHistorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let url: URL
    private var title: String { url.deletingPathExtension().lastPathComponent }
    @State private var document: NoteDocument?
    @State private var versions: [NoteVersion] = []
    @State private var picked: NoteVersion?
    /// What it changes; nil while it is read, or if it can’t be.
    @State private var conflict: NoteConflict?

    var body: some View {
        FloatingWindow(title: String(localized: "Version History of \(title)"), closing: String(localized: "to close")) {
            VStack(spacing: 12) {
                if versions.isEmpty {
                    EmptyState(
                        systemImage: "clock.arrow.circlepath",
                        message: String(localized: "No earlier version yet. Agate keeps one every five minutes while a note changes, for seven days, on this Mac only."))
                        .frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        List(versions, selection: $picked) { version in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(version.date, format: .relative(presentation: .named))
                                    .font(Theme.bodyMedium)
                                Text(version.date, format: .dateTime.weekday().day().month().hour().minute())
                                    .font(Theme.small)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            .tag(version)
                        }
                        .listStyle(.sidebar)
                        .scrollContentBackground(.hidden)
                        .frame(width: 200)
                        ScrollView {
                            if let conflict {
                                ConflictMergeView(
                                    conflict: conflict,
                                    mineTitle: String(localized: "Now"),
                                    theirsTitle: picked.map { $0.date.formatted(date: .abbreviated, time: .shortened) } ?? "")
                                    .padding(4)
                            } else if picked != nil {
                                Text("This version can’t be read: its key is locked.")
                                    .font(Theme.body)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .frame(height: 420)
                    HStack {
                        Spacer()
                        Button("Restore This Version", action: restore)
                            .keyboardShortcut(.defaultAction)
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .accentTint()
                            .disabled(conflict == nil)
                    }
                }
            }
            .frame(width: 760)
            .floatingPanel(padding: 18)
        }
        .task { await load() }
        .onChange(of: picked) { _, version in
            let theirs = version.flatMap { model.session?.readable($0) }
            conflict = document.flatMap { document in theirs.map { NoteConflict(mine: document.current, theirs: $0) } }
        }
    }

    private func load() async {
        guard let session = model.session,
              let opened = try? await session.openDocument(at: url) else { return }
        document = opened
        versions = session.versions(of: opened)
        picked = versions.first
    }

    private func restore() {
        guard let session = model.session, let document, let picked else { return }
        if session.restore(picked, into: document) {
            window.sheet = nil
            model.showToast(String(localized: "Version restored. The note as it was is kept in its history."))
        }
    }
}

/// A note and a copy kept from a conflict, one difference after the
/// other: keep this version, the other, or merge them by picking a side
/// at each difference. The copy then goes to the Trash.
struct ConflictSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let url: URL
    private var title: String { url.deletingPathExtension().lastPathComponent }
    @State private var document: NoteDocument?
    @State private var copies: [URL] = []
    @State private var copy: URL?
    @State private var theirs: Note?
    /// Compared once, not at each choice.
    @State private var conflict: NoteConflict?
    @State private var choices: [Int: NoteConflict.Choice] = [:]

    var body: some View {
        FloatingWindow(title: String(localized: "Resolve the Conflict of \(title)")) {
            VStack(alignment: .leading, spacing: 12) {
                if copies.count > 1 {
                    Picker("Other Version", selection: $copy) {
                        ForEach(copies, id: \.self) { other in
                            Text(other.deletingPathExtension().lastPathComponent).tag(Optional(other))
                        }
                    }
                }
                if let document, let theirs, let conflict {
                    ScrollView {
                        ConflictMergeView(
                            conflict: conflict,
                            mineTitle: String(localized: "This Version"),
                            theirsTitle: copy?.deletingPathExtension().lastPathComponent ?? String(localized: "The Other"),
                            choices: $choices)
                            .padding(4)
                    }
                    .frame(height: 420)
                    HStack(spacing: 8) {
                        Button("Keep This Version") { resolve(with: document.current) }
                            .buttonBorderShape(.capsule)
                        Button("Keep the Other") { resolve(with: theirs) }
                            .buttonBorderShape(.capsule)
                        Spacer()
                        Button("Merge") { resolve(with: conflict.note(choosing: choices)) }
                            .keyboardShortcut(.defaultAction)
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .accentTint()
                    }
                    Text("The version left out goes to the Trash. The note as it was stays in its history.")
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                } else if copies.isEmpty, document != nil {
                    EmptyState(systemImage: "checkmark.circle", message: String(localized: "This note has no other version."))
                        .frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .frame(width: 760)
            .floatingPanel(padding: 18)
        }
        .task { await load() }
        .onChange(of: copy) { _, other in
            choices = [:]
            theirs = other.flatMap { model.session?.readableCopy($0) }
            conflict = document.flatMap { document in theirs.map { NoteConflict(mine: document.current, theirs: $0) } }
        }
    }

    private func load() async {
        guard let session = model.session,
              let opened = try? await session.openDocument(at: url) else { return }
        document = opened
        copies = session.conflictCopies(of: opened)
        copy = copies.first
    }

    private func resolve(with merged: Note) {
        guard let session = model.session, let document, let copy else { return }
        do {
            try session.resolveConflict(of: document, copy: copy, with: merged)
            window.sheet = nil
            model.showToast(String(localized: "Conflict resolved."))
        } catch {
            model.show(error)
        }
    }
}
