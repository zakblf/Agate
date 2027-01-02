import SwiftUI
import VaultKit

// Importing a folder of notes or an Obsidian vault, as on the Mac: the
// folder picked in Files is read, its folders of notes are shown as the
// bases they become, then they are copied, into the open vault or into a
// new one. The folder itself is never changed.

extension MobileModel {
    /// What importing a folder would make, once iCloud has brought its
    /// files to this iPhone. The page it starts from shows how far that is;
    /// nil once cancelled.
    func planImport(from source: URL) async -> VaultConverter.Plan? {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        do {
            try await ImportProgress.shared.run(.downloading) { progress in
                try await FolderDownload.ensure(source, progress: progress)
            }
            return try await ImportProgress.shared.run(.reading) { progress in
                try VaultConverter.plan(for: source, progress: progress)
            }
        } catch is CancellationError {
            return nil
        } catch {
            show(error)
            return nil
        }
    }

    /// The same notes read again for other bases, behind their preview.
    func planImport(from source: URL, structure: VaultConverter.Structure) async -> VaultConverter.Plan? {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        do {
            return try await runInBackground { try VaultConverter.plan(for: source, structure: structure) }
        } catch {
            show(error)
            return nil
        }
    }

    /// Copies the chosen folders into the open vault, as bases. Returns
    /// false once cancelled.
    func importNotes(from source: URL, bases: Set<String>, structure: VaultConverter.Structure = .everyFolder) async -> Bool {
        guard let store else { return true }
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        do {
            let report = try await ImportProgress.shared.run(.copying) { progress in
                try VaultConverter.convert(source, into: store, bases: bases, structure: structure, progress: progress)
            }
            await reloadSidebar()
            await refreshAll()
            announceImport(report, from: source)
        } catch is CancellationError {
            return false
        } catch {
            show(error)
        }
        return true
    }

    /// Reads a CSV file picked in Files, waiting on iCloud first when needed.
    /// Returns nil once cancelled or on error.
    func loadCSV(from source: URL) async -> CSVImportDraft? {
        do {
            return try await CSVImportDraft.load(from: source)
        } catch is CancellationError {
            return nil
        } catch {
            show(error)
            return nil
        }
    }

    /// Imports a CSV file's rows into the open vault, as a new base or into
    /// an existing one. Returns false once cancelled or on error.
    func importCSV(_ draft: CSVImportDraft) async -> Bool {
        guard let store else { return true }
        let file = draft.file
        let columns = draft.columns
        let destination = draft.importerDestination
        let skipsExisting = draft.skipsExisting
        let isNewBase = draft.isNewBase
        do {
            let report = try await ImportProgress.shared.run(.copying) { progress in
                try CSVImporter.importFile(
                    file, columns: columns, into: store, destination: destination,
                    skipsExisting: skipsExisting, progress: progress)
            }
            await reloadSidebar()
            await refreshAll()
            let notes = Counts.notes(report.notes)
            if isNewBase {
                say(String(localized: "\(report.base) imported: \(notes)."))
            } else {
                say(String(localized: "\(notes) added to \(report.base)."))
            }
            return true
        } catch is CancellationError {
            return false
        } catch {
            show(error)
            return false
        }
    }

    /// Makes a vault named `name` in the picked folder, inside a "Agate"
    /// folder unless it is one, from the chosen folders of `source`, then
    /// opens it. Returns false once cancelled.
    func createVault(
        named name: String, in parent: URL, from source: URL, bases: Set<String>,
        structure: VaultConverter.Structure = .everyFolder
    ) async -> Bool {
        let clean: String
        do {
            clean = try VaultStore.sanitize(name)
        } catch {
            show(error)
            return true
        }
        let subpath = parent.lastPathComponent == "Agate" ? clean : "Agate/" + clean
        let root = parent.appendingPathComponent(subpath, isDirectory: true)
        let parentAccess = parent.startAccessingSecurityScopedResource()
        let sourceAccess = source.startAccessingSecurityScopedResource()
        defer {
            if parentAccess { parent.stopAccessingSecurityScopedResource() }
            if sourceAccess { source.stopAccessingSecurityScopedResource() }
        }
        do {
            let report = try await ImportProgress.shared.run(.copying) { progress in
                try VaultConverter.createVault(at: root, from: source, bases: bases, structure: structure, progress: progress)
            }
            await open(scope: parent, subpath: subpath, creating: false)
            if isVaultOpen { announceImport(report, from: source) }
        } catch is CancellationError {
            return false
        } catch {
            show(error)
        }
        return true
    }
}

/// Brings the files of a folder from iCloud before they are read.
enum FolderDownload {
    /// Asks iCloud for every file of the folder not on this iPhone yet,
    /// and waits while they keep coming: a minute without one is the end
    /// of the wait. Cancelling the task stops it.
    static func ensure(_ folder: URL, progress: @Sendable (_ done: Int, _ total: Int) -> Void) async throws {
        var missing = try notDownloaded(in: folder)
        guard !missing.isEmpty else { return }
        let total = missing.count
        progress(0, total)
        for url in missing {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        }
        var lastArrival = Date()
        while !missing.isEmpty, Date().timeIntervalSince(lastArrival) < 60 {
            try await Task.sleep(for: .milliseconds(500))
            // Only the files still missing are asked about, not the folder.
            let left = missing.filter { !isDownloaded($0) }
            if left.count < missing.count {
                lastArrival = Date()
                progress(total - left.count, total)
            }
            missing = left
        }
    }

    private static func isDownloaded(_ url: URL) -> Bool {
        // Asked again each time: a URL keeps the values it read.
        let fresh = URL(fileURLWithPath: url.path)
        guard FileManager.default.fileExists(atPath: fresh.path) else { return false }
        let status = try? fresh.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
        return status != .notDownloaded
    }

    /// The files iCloud keeps only a stand-in of, by their real name.
    private static func notDownloaded(in folder: URL) throws -> [URL] {
        let keys: [URLResourceKey] = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return [] }
        var missing: [URL] = []
        for case let url as URL in enumerator {
            try Task.checkCancellation()
            let name = url.lastPathComponent
            if name == ".git" || name == ".trash" {
                enumerator.skipDescendants()
                continue
            }
            if name.hasPrefix("."), url.pathExtension == "icloud" {
                let real = String(name.dropFirst().dropLast(".icloud".count))
                missing.append(url.deletingLastPathComponent().appendingPathComponent(real))
            } else if let values = try? url.resourceValues(forKeys: Set(keys)), values.isUbiquitousItem == true,
                      values.ubiquitousItemDownloadingStatus == .notDownloaded {
                missing.append(url)
            }
        }
        return missing
    }
}

/// The bases a folder becomes, each to keep or leave out, then importing
/// them: into the open vault, or into a new one named here. A new vault
/// goes next to the vaults made before; the first one asks where, once the
/// sheet is gone.
struct ImportPreviewSheet: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let plan: VaultConverter.Plan
    /// Into a new vault; else into the open one.
    let makesVault: Bool
    /// Asks where the new vault goes, when no vault was made before.
    let pickParent: (_ name: String, _ bases: Set<String>, _ structure: VaultConverter.Structure) -> Void
    /// The plan read again for other bases, once they are changed.
    @State private var replanned: VaultConverter.Plan?
    @State private var chosen: Set<String> = []
    @State private var name = ""
    @State private var isWorking = false
    /// The structure as chosen, shown at once while a large folder is read
    /// again; nil once its plan lands.
    @State private var picked: VaultConverter.Structure?
    /// The plan being read again; the newest choice only lands.
    @State private var replanning: Task<Void, Never>?
    /// Whether the folders' tree shows in place of the bases.
    @State private var showsFolders = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(shown.source.lastPathComponent)
                        .font(Theme.pageTitle)
                        .lineLimit(2)
                    Text(summary)
                        .font(Theme.body)
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.top, 4)
                    if shown.depth >= 2 {
                        structureSentence
                            .padding(.top, 14)
                    }
                    if makesVault {
                        CardHeader(String(localized: "Vault Name"))
                        TextField("Name", text: $name)
                            .font(.body)
                            .submitLabel(.done)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 50)
                            .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
                    }
                    if shown.depth >= 2 {
                        TabStrip([
                            TabItem(id: false, title: String(localized: "Bases"), icon: .symbol("square.stack")),
                            TabItem(id: true, title: String(localized: "Folders"), icon: .symbol("folder")),
                        ], selection: $showsFolders, inset: 0)
                            .padding(.top, 16)
                    }
                    if showsFolders, shown.depth >= 2 {
                        folderTree
                            .padding(.top, 14)
                    } else {
                        ForEach(groups, id: \.title) { group in
                            CardHeader(group.title)
                            VStack(spacing: 0) {
                                ForEach(Array(group.bases.enumerated()), id: \.element.id) { index, base in
                                    if index > 0 {
                                        Divider()
                                            .padding(.leading, 52)
                                    }
                                    row(base)
                                }
                            }
                            .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
                        }
                    }
                    if !shown.skipped.isEmpty {
                        Text(Counts.filesStayingBehind(shown.skipped.count))
                            .font(Theme.small)
                            .foregroundStyle(Theme.tertiaryText)
                            .padding(.horizontal, 4)
                            .padding(.top, 10)
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
            // The one action, pinned within the thumb's reach.
            .safeAreaInset(edge: .bottom) {
                Button(action: confirm) {
                    if isWorking {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text(makesVault ? "Create Vault" : chosen.count == 1 ? "Import 1 Base" : "Import \(chosen.count) Bases")
                    }
                }
                .buttonStyle(PrimaryCapsuleButtonStyle())
                .disabled(chosen.isEmpty || isWorking || replanning != nil || (makesVault && name.trimmingCharacters(in: .whitespaces).isEmpty))
                .opacity(chosen.isEmpty ? 0.5 : 1)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 8)
                // The page's color behind it, so the rows don't show through.
                .background(Theme.page)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
        .showsImportProgress()
        .background(Theme.page)
        // Switches in the accent, as everywhere in the app: a sheet does not
        // take the style from the app's root.
        .toggleStyle(.accentSwitch)
        .interactiveDismissDisabled(isWorking)
        .onAppear {
            chosen = Set(shown.bases.map(\.id))
            name = shown.source.lastPathComponent
        }
    }

    private var shown: VaultConverter.Plan { replanned ?? plan }

    /// The bases at the top, then those of each collection under its name.
    private var groups: [(title: String, bases: [VaultConverter.PlannedBase])] {
        var groups: [(title: String, bases: [VaultConverter.PlannedBase])] = []
        let top = shown.bases.filter { $0.category == nil }
        if !top.isEmpty { groups.append((Counts.basesTitle(top.count), top)) }
        for base in shown.bases {
            guard let category = base.category else { continue }
            if let index = groups.firstIndex(where: { $0.title == category }) {
                groups[index].bases.append(base)
            } else {
                groups.append((category, [base]))
            }
        }
        return groups
    }

    /// Which folders become bases, said as one sentence that wraps: "Make
    /// a base of each second-level folder, with the folders above as an
    /// Area property." The words that can change are tokens in the accent,
    /// each a menu of its choices.
    private var structureSentence: some View {
        SentenceLayout(spacing: 5, lineSpacing: 6) {
            words(structure.baseLevel == nil ? "Make a base of" : "Make a base of each")
            Menu {
                Picker("Bases", selection: structure(\.baseLevel)) {
                    Text("Every Folder").tag(Int?.none)
                    ForEach(1...min(shown.depth, 3), id: \.self) { level in
                        Text(Self.levelTitle(level)).tag(Int?.some(level))
                    }
                }
            } label: {
                token(Self.sentenceTitle(structure.baseLevel))
            }
            if (structure.baseLevel ?? 0) >= 2 {
                words(String(localized: "with the folders above as"))
                Menu {
                    Picker("Folders Above", selection: structure(\.mergesAbove)) {
                        Text("Collections").tag(false)
                        Text("A Property").tag(true)
                    }
                } label: {
                    token(structure.mergesAbove ? String(localized: "an Area property") : String(localized: "collections"))
                }
            }
            if replanning != nil {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .font(.body)
        .foregroundStyle(Theme.secondaryText)
    }

    /// The words of the sentence, one view each, so the line wraps between
    /// them.
    @ViewBuilder
    private func words(_ text: String) -> some View {
        ForEach(Array(text.split(separator: " ").enumerated()), id: \.offset) { _, word in
            Text(word)
        }
    }

    /// A word to change, in the accent on a quiet gray capsule, so it reads
    /// as one to tap.
    private func token(_ title: String) -> some View {
        HStack(spacing: 3) {
            Text(title)
                .font(.body.weight(.medium))
            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(Theme.fill, in: .capsule)
    }

    /// The level as the sentence says it.
    private static func sentenceTitle(_ level: Int?) -> String {
        switch level {
        case nil: String(localized: "every folder")
        case 1: String(localized: "top folder")
        case 2: String(localized: "second-level folder")
        default: String(localized: "third-level folder")
        }
    }

    /// The folders picked, as a tree: a folder that becomes a base takes
    /// a base's icon, as in the list of bases; the others say in gray
    /// whether they are a Folder or an Area property, or a collection.
    private var folderTree: some View {
        VStack(spacing: 0) {
            ForEach(shown.folders) { folder in
                let base: String? = switch folder.role {
                case .base(let id), .folder(let id): id
                default: nil
                }
                HStack(spacing: 10) {
                    if case .base = folder.role {
                        BaseIcon(size: 16)
                            .frame(width: 20)
                    } else {
                        Image(systemName: "folder")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 20)
                    }
                    Text(folder.name)
                        .font(.body)
                        .foregroundStyle(folder.role == .none ? Theme.secondaryText : Color.primary)
                        .lineLimit(1)
                    if folder.noteCount > 0 {
                        Text("\(folder.noteCount)")
                            .font(Theme.small.monospacedDigit())
                            .foregroundStyle(Theme.tertiaryText)
                    }
                    Spacer(minLength: 8)
                    if let label = Self.label(of: folder.role) {
                        Text(label)
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .padding(.leading, 14 + CGFloat(folder.level) * 16)
                .padding(.trailing, 14)
                .frame(minHeight: 40)
                .opacity(base.map(chosen.contains) ?? true ? 1 : 0.4)
            }
        }
        .padding(.vertical, 4)
        .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    /// What a folder that is not a base becomes, in a word.
    private static func label(of role: VaultConverter.PlannedFolder.Role) -> String? {
        switch role {
        case .folder: String(localized: "Folder")
        case .area: String(localized: "Area")
        case .collection: String(localized: "Collection")
        case .base, .none: nil
        }
    }

    private static func levelTitle(_ level: Int) -> String {
        switch level {
        case 1: String(localized: "Top Folders")
        case 2: String(localized: "Second-Level Folders")
        default: String(localized: "Third-Level Folders")
        }
    }

    /// A part of the structure that reads the folder again once changed.
    private func structure<Value>(_ path: WritableKeyPath<VaultConverter.Structure, Value>) -> Binding<Value> {
        Binding(get: { structure[keyPath: path] }, set: { value in
            var next = structure
            next[keyPath: path] = value
            picked = next
            let source = shown.source
            replanning?.cancel()
            replanning = Task {
                let plan = await model.planImport(from: source, structure: next)
                guard !Task.isCancelled else { return }
                replanning = nil
                picked = nil
                guard let plan else { return }
                chosen = Set(plan.bases.map(\.id))
                replanned = plan
            }
        })
    }

    /// The structure as chosen, before its plan lands.
    private var structure: VaultConverter.Structure { picked ?? shown.structure }

    private func row(_ base: VaultConverter.PlannedBase) -> some View {
        Toggle(isOn: Binding(
            get: { chosen.contains(base.id) },
            set: { isOn in if isOn { chosen.insert(base.id) } else { chosen.remove(base.id) } })) {
            HStack(spacing: 12) {
                BaseIcon(size: 20)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(base.name)
                        .font(.body)
                        .foregroundStyle(Color.primary)
                    Text(details(base))
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
    }

    private var summary: String {
        let notes = shown.bases.filter { chosen.contains($0.id) }.reduce(0) { $0 + $1.noteCount }
        var parts = [Counts.notes(notes)]
        if shown.attachmentCount > 0 { parts.append(Counts.attachments(shown.attachmentCount)) }
        if !shown.templates.isEmpty { parts.append(Counts.templates(shown.templates.count)) }
        return (shown.isObsidian ? String(localized: "Obsidian vault") : String(localized: "Folder of notes")) + " · " + parts.joined(separator: ", ") + String(localized: ". The original folder is not changed.")
    }

    private func details(_ base: VaultConverter.PlannedBase) -> String {
        var parts = [Counts.notes(base.noteCount)]
        if base.isJournal {
            parts.append(String(localized: "date from the file names"))
        } else if !base.fields.isEmpty {
            parts.append(base.fields.prefix(4).map(\.name).joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }

    private func confirm() {
        isWorking = true
        Task {
            // Cancelled, the preview is there again.
            if !makesVault {
                if await model.importNotes(from: shown.source, bases: chosen, structure: shown.structure) {
                    dismiss()
                    // Back in the vault, where the toast says what was imported.
                    model.showsSettings = false
                }
            } else if let parent = model.knownVaultsParent {
                if await model.createVault(named: name, in: parent, from: shown.source, bases: chosen, structure: shown.structure) {
                    dismiss()
                }
            } else {
                dismiss()
                pickParent(name, chosen, shown.structure)
            }
            isWorking = false
        }
    }
}

/// A group's title above its card, as a form's section header.
private struct CardHeader: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        SectionTitle(title)
            .padding(.horizontal, 16)
            .padding(.top, 24)
            .padding(.bottom, 8)
    }
}

/// What an import did, and what it left behind.
struct ImportReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let report: VaultConverter.Report

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.largeTitle)
                            .imageScale(.large)
                            .foregroundStyle(BaseColor.green.color)
                        Text(report.bases.count == 1 ? "1 Base Created" : "\(report.bases.count) Bases Created")
                            .font(.title3.weight(.semibold))
                        Text(report.bases.joined(separator: ", "))
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .listRowBackground(Theme.card)
                Section {
                    line(String(localized: "Notes copied"), report.notes)
                    line(String(localized: "Attachments"), report.attachments)
                    line(String(localized: "Images and PDFs kept as items"), report.files)
                    line(String(localized: "Links rewritten"), report.linksRewritten)
                    line(String(localized: "Notes given their #tags"), report.notesTagged)
                    line(String(localized: "Templates"), report.templates)
                    line(String(localized: "Views from Obsidian"), report.views)
                }
                .listRowBackground(Theme.card)
                if !report.duplicateTitles.isEmpty || !report.unusedTemplates.isEmpty || !report.skipped.isEmpty {
                    Section {
                        if !report.duplicateTitles.isEmpty {
                            Text("Same title in several bases: \(report.duplicateTitles.prefix(5).joined(separator: ", ")). Their links may open either one.")
                        }
                        if !report.unusedTemplates.isEmpty {
                            Text("Templates no base was found for: \(report.unusedTemplates.joined(separator: ", ")).")
                        }
                        if !report.skipped.isEmpty {
                            Text(report.skipped.count == 1 ? "1 file stayed behind in the original folder." : "\(report.skipped.count) files stayed behind in the original folder.")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Theme.card)
                }
            }
            .pageBackground()
            .navigationTitle("Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    CloseButton { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func line(_ title: String, _ value: Int) -> some View {
        if value > 0 {
            LabeledContent(title) {
                Text("\(value)").monospacedDigit()
            }
        }
    }
}

/// Lays its views out as words in a sentence: left to right, onto the next
/// line when one no longer fits, each line on its first text baseline.
private struct SentenceLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(for: proposal.width ?? .infinity, subviews: subviews)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(for: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in line.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                let baseline = subviews[index].dimensions(in: .unspecified)[.firstTextBaseline]
                subviews[index].place(at: CGPoint(x: x, y: y + line.baseline - baseline), proposal: .unspecified)
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    /// A line of the sentence: its views, width, height and baseline.
    private struct Line {
        var indices: [Int] = []
        var width: CGFloat = 0
        var baseline: CGFloat = 0
        var descent: CGFloat = 0
        var height: CGFloat { baseline + descent }
    }

    private func lines(for maxWidth: CGFloat, subviews: Subviews) -> [Line] {
        var lines: [Line] = [Line()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let baseline = subviews[index].dimensions(in: .unspecified)[.firstTextBaseline]
            let needed = lines[lines.count - 1].indices.isEmpty ? size.width : lines[lines.count - 1].width + spacing + size.width
            if needed > maxWidth, !lines[lines.count - 1].indices.isEmpty {
                lines.append(Line())
            }
            var line = lines[lines.count - 1]
            line.width = line.indices.isEmpty ? size.width : line.width + spacing + size.width
            line.indices.append(index)
            line.baseline = max(line.baseline, baseline)
            line.descent = max(line.descent, size.height - baseline)
            lines[lines.count - 1] = line
        }
        return lines
    }
}
