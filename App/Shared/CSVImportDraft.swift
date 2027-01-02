import Foundation
import Observation
import VaultKit

/// State of the CSV import page, shared by the Mac and iPhone apps: the
/// parsed file, how each column is mapped, where the notes go, and the
/// background checks (unreadable values and titles already in the base).
@MainActor @Observable
final class CSVImportDraft: Identifiable {
    /// Where the imported notes will go.
    enum Destination: Hashable {
        case newBase
        case base(SidebarNode)
    }

    /// An ambiguous date found in a column, e.g. `"03/04"` with `"3 April"`
    /// (day first) and `"March 4"` (month first).
    struct DateExample: Sendable, Equatable {
        let raw: String
        let dayFirstLabel: String
        let monthFirstLabel: String
    }

    /// One property of the preview note, paired with the field that draws it.
    struct PreviewProperty: Identifiable {
        let id: String
        let field: FieldDefinition
        let value: PropertyValue
    }

    nonisolated let id = UUID()
    let file: CSVFile
    let fileName: String
    /// File name without its extension, used as the initial base name.
    let stem: String

    /// Editable name for a new base.
    var baseName: String
    private(set) var destination: Destination = .newBase
    private(set) var columns: [CSVColumn]
    /// Whether rows whose title already exists in the base are skipped.
    var skipsExisting = true

    /// Zero-based index of the row shown in the preview.
    var previewIndex = 0 {
        didSet {
            let clamped = max(0, min(previewIndex, max(0, file.rows.count - 1)))
            if previewIndex != clamped {
                previewIndex = clamped
                return
            }
            if previewIndex != oldValue {
                refreshPreview()
            }
        }
    }

    private(set) var previewTitle = ""
    private(set) var previewNote = Note(frontmatter: Frontmatter([]), body: "")
    private(set) var previewProperties: [PreviewProperty] = []

    /// Non-empty values per column that cannot be parsed as the chosen type.
    private(set) var unreadableCounts: [Int: Int] = [:]
    /// First ambiguous date per column, for columns with `isDayFirstUnsure`.
    private(set) var dateExamples: [Int: DateExample] = [:]
    /// Rows whose title already exists in the target base.
    private(set) var duplicateCount = 0
    /// Up to three distinct duplicate titles for the summary card.
    private(set) var duplicateSamples: [String] = []
    /// Whether more distinct duplicate titles exist beyond `duplicateSamples`.
    private(set) var hasMoreDuplicates = false

    @ObservationIgnored private var analysisTask: Task<Void, Never>?
    @ObservationIgnored private var analysisGeneration = 0
    @ObservationIgnored private var hasCheckedDateExamples: Bool
    /// Existing note title keys cached per base folder so remapping columns
    /// does not list the folder again.
    @ObservationIgnored private var existingTitlesCache: [URL: Set<String>] = [:]

    init(
        file: CSVFile, fileName: String, columns: [CSVColumn]? = nil,
        dateExamples: [Int: DateExample]? = nil
    ) {
        self.file = file
        self.fileName = fileName
        let rawStem = (fileName as NSString).deletingPathExtension
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = rawStem.isEmpty ? String(localized: "Imported") : rawStem
        self.stem = stem
        self.baseName = stem
        self.columns = columns ?? CSVColumn.columns(of: file)
        self.dateExamples = dateExamples ?? [:]
        self.hasCheckedDateExamples = dateExamples != nil
        refreshPreview()
        scheduleAnalysis()
    }

    // MARK: Derived state

    var rowCount: Int { file.rows.count }
    var columnCount: Int { file.columns.count }

    var isNewBase: Bool {
        if case .newBase = destination { true } else { false }
    }

    var targetBase: SidebarNode? {
        if case .base(let base) = destination { base } else { nil }
    }

    var importerDestination: CSVImporter.Destination {
        switch destination {
        case .newBase: .newBase(name: baseName.trimmingCharacters(in: .whitespacesAndNewlines))
        case .base(let base): .base(base.url)
        }
    }

    var notesToAdd: Int {
        switch destination {
        case .newBase: rowCount
        case .base: skipsExisting ? max(0, rowCount - duplicateCount) : rowCount
        }
    }

    var canImport: Bool {
        switch destination {
        case .newBase: !baseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && rowCount > 0
        case .base: notesToAdd > 0
        }
    }

    var duplicateSampleText: String {
        duplicateSamples.joined(separator: ", ") + (hasMoreDuplicates ? "…" : "")
    }

    /// Unlocked bases that can receive CSV rows, sorted by name.
    static func unlockedBases(from nodes: [SidebarNode]) -> [SidebarNode] {
        nodes.flatMap(\.allBases)
            .filter { $0.kind == .base && $0.config?.encrypted != true }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Whether `field` will be added as a new field on the chosen existing base.
    func isNewField(_ field: FieldDefinition) -> Bool {
        guard case .base(let base) = destination else { return false }
        return base.config?.field(field.id) == nil
    }

    func targetSymbol(for column: CSVColumn) -> String {
        switch column.target {
        case .title: "textformat"
        case .content: "doc.text"
        case .created: "calendar"
        case .field(let field): isNewField(field) ? "plus" : field.symbol
        case .skipped: "nosign"
        }
    }

    func targetTitle(for column: CSVColumn) -> String {
        switch column.target {
        case .title: String(localized: "Title")
        case .content: String(localized: "Content")
        case .created: String(localized: "Created")
        case .field(let field):
            isNewField(field) ? String(localized: "New Field: \(field.name)") : field.name
        case .skipped: String(localized: "Don't Import")
        }
    }

    /// The target's name alone, where a pill is narrow: its "+" says a field
    /// is new.
    func shortTargetTitle(for column: CSVColumn) -> String {
        if case .field(let field) = column.target { return field.name }
        return targetTitle(for: column)
    }

    func targetTypeLabel(for column: CSVColumn) -> String? {
        if case .field(let field) = column.target { return field.type.label }
        return nil
    }

    func isSkipped(_ column: CSVColumn) -> Bool {
        if case .skipped = column.target { true } else { false }
    }

    func accessibilityChoice(for column: CSVColumn, includesType: Bool) -> String {
        let title = targetTitle(for: column)
        if includesType, let type = targetTypeLabel(for: column) {
            return "\(title), \(type)"
        }
        return title
    }

    func showsDateOrder(for column: CSVColumn) -> Bool {
        guard column.writing.isDayFirstUnsure, dateExamples[column.id] != nil else { return false }
        switch column.target {
        case .created: return true
        case .field(let field): return field.type == .date
        case .title, .content, .skipped: return false
        }
    }

    // MARK: Editing

    func setDestination(_ next: Destination) {
        guard next != destination else { return }
        destination = next
        columns = CSVColumn.columns(of: file, for: targetBase?.config)
        duplicateCount = 0
        duplicateSamples = []
        hasMoreDuplicates = false
        refreshPreview()
        scheduleAnalysis()
    }

    func chooseTitle(for columnID: Int) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }) else { return }
        if case .title = columns[index].target { return }
        demoteToText(except: index) { if case .title = $0 { true } else { false } }
        columns[index].target = .title
        refreshPreview()
        scheduleAnalysis()
    }

    func chooseContent(for columnID: Int) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }) else { return }
        if case .content = columns[index].target { return }
        demoteToText(except: index) { if case .content = $0 { true } else { false } }
        columns[index].target = .content
        refreshPreview()
        scheduleAnalysis()
    }

    func chooseCreated(for columnID: Int) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }) else { return }
        if case .created = columns[index].target { return }
        for other in columns.indices where other != index {
            if case .created = columns[other].target { columns[other].target = .skipped }
        }
        columns[index].target = .created
        refreshPreview()
        scheduleAnalysis()
    }

    func chooseExistingField(_ field: FieldDefinition, for columnID: Int) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }) else { return }
        if case .field(let current) = columns[index].target, current.id == field.id { return }
        // Each field of an existing base can be filled by one column at most.
        for other in columns.indices where other != index {
            if case .field(let otherField) = columns[other].target, otherField.id == field.id {
                columns[other].target = .skipped
            }
        }
        columns[index].target = .field(field)
        refreshPreview()
        scheduleAnalysis()
    }

    func chooseNewField(type: FieldType, for columnID: Int) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }) else { return }
        if case .field(let current) = columns[index].target,
           (isNewBase || isNewField(current)), current.type == type {
            return
        }
        let column = columns[index]
        let config = takenConfig(excluding: [columnID])
        if let field = CSVColumn.newField(
            named: column.name, values: file.values(of: columnID),
            writing: column.writing, type: type, in: config
        ) {
            columns[index].target = .field(field)
        } else {
            columns[index].target = .skipped
        }
        refreshPreview()
        scheduleAnalysis()
    }

    func chooseSkip(for columnID: Int) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }) else { return }
        if case .skipped = columns[index].target { return }
        columns[index].target = .skipped
        refreshPreview()
        scheduleAnalysis()
    }

    func setDayFirst(_ isDayFirst: Bool, for columnID: Int) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }),
              columns[index].writing.isDayFirst != isDayFirst
        else { return }
        columns[index].writing.isDayFirst = isDayFirst
        refreshPreview()
        scheduleAnalysis()
    }

    func previousNote() {
        if previewIndex > 0 { previewIndex -= 1 }
    }

    func nextNote() {
        if previewIndex + 1 < rowCount { previewIndex += 1 }
    }

    /// Stops any background analysis still running when the page closes.
    func stop() {
        analysisTask?.cancel()
        analysisTask = nil
    }

    #if DEBUG
    /// Waits for the current background analysis to finish, for snapshots.
    func waitForAnalysis() async {
        await analysisTask?.value
    }
    #endif

    // MARK: Preview and background analysis

    private func demoteToText(except index: Int, matching predicate: (CSVColumn.Target) -> Bool) {
        let excluded = columns[index].id
        for other in columns.indices where other != index && predicate(columns[other].target) {
            let col = columns[other]
            let config = takenConfig(excluding: [col.id, excluded])
            if let field = CSVColumn.newField(
                named: col.name, values: file.values(of: col.id),
                writing: col.writing, type: .text, in: config
            ) {
                columns[other].target = .field(field)
            } else {
                columns[other].target = .skipped
            }
        }
    }

    private func takenConfig(excluding excluded: Set<Int>) -> BaseConfig {
        var config = targetBase?.config ?? BaseConfig(fields: [], views: [])
        var seen = Set(config.fields.map(\.id))
        for column in columns where !excluded.contains(column.id) {
            if case .field(let field) = column.target, seen.insert(field.id).inserted {
                config.fields.append(field)
            }
        }
        return config
    }

    private func refreshPreview() {
        guard file.rows.indices.contains(previewIndex) else {
            previewTitle = ""
            previewNote = Note(frontmatter: Frontmatter([]), body: "")
            previewProperties = []
            return
        }
        let built = CSVImporter.note(for: file.rows[previewIndex], columns: columns)
        previewTitle = built.title
        previewNote = built.note
        var seen: Set<String> = []
        var items: [PreviewProperty] = []
        for column in columns {
            let field: FieldDefinition
            switch column.target {
            case .created:
                field = FieldDefinition(id: "created", name: String(localized: "Created"), type: .date)
            case .field(let def):
                field = def
            case .title, .content, .skipped:
                continue
            }
            guard seen.insert(field.id).inserted,
                  let value = built.note.frontmatter[field.id]
            else { continue }
            items.append(PreviewProperty(id: field.id, field: field, value: value))
        }
        previewProperties = items
    }

    private struct LoadedTitles: Sendable {
        let url: URL
        let titles: Set<String>
    }

    private struct AnalysisResult: Sendable {
        let unreadableCounts: [Int: Int]
        let dateExamples: [Int: DateExample]?
        let duplicateCount: Int
        let duplicateSamples: [String]
        let hasMoreDuplicates: Bool
        let loadedTitles: LoadedTitles?
    }

    private func scheduleAnalysis() {
        analysisTask?.cancel()
        analysisGeneration += 1
        let generation = analysisGeneration
        let file = self.file
        let columns = self.columns
        let baseURL = targetBase?.url
        let cachedTitles = baseURL.flatMap { existingTitlesCache[$0] }
        let needsExamples = !hasCheckedDateExamples

        analysisTask = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                Self.analyze(
                    file: file, columns: columns, baseURL: baseURL,
                    cachedTitles: cachedTitles, needsExamples: needsExamples)
            }
            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, let self, generation == self.analysisGeneration else { return }
            if let loaded = result.loadedTitles {
                self.existingTitlesCache[loaded.url] = loaded.titles
            }
            if let examples = result.dateExamples {
                self.dateExamples = examples
                self.hasCheckedDateExamples = true
            }
            self.unreadableCounts = result.unreadableCounts
            self.duplicateCount = result.duplicateCount
            self.duplicateSamples = result.duplicateSamples
            self.hasMoreDuplicates = result.hasMoreDuplicates
        }
    }

    private nonisolated static func analyze(
        file: CSVFile, columns: [CSVColumn], baseURL: URL?,
        cachedTitles: Set<String>?, needsExamples: Bool
    ) -> AnalysisResult {
        var unreadable: [Int: Int] = [:]
        for column in columns {
            if Task.isCancelled { break }
            let bad = unreadableCount(for: column, in: file)
            if bad > 0 { unreadable[column.id] = bad }
        }
        let examples = needsExamples && !Task.isCancelled ? findDateExamples(in: file) : nil

        var loaded: LoadedTitles?
        var duplicateCount = 0
        var samples: [String] = []
        var hasMore = false
        if let baseURL, !Task.isCancelled {
            let existing: Set<String>
            if let cachedTitles {
                existing = cachedTitles
            } else {
                existing = existingNoteTitles(in: baseURL)
                if !Task.isCancelled { loaded = LoadedTitles(url: baseURL, titles: existing) }
            }
            let titleIDs = columns.compactMap { column -> Int? in
                if case .title = column.target { column.id } else { nil }
            }
            if !existing.isEmpty, !titleIDs.isEmpty {
                var seenSamples: Set<String> = []
                for (rowIndex, row) in file.rows.enumerated() {
                    if rowIndex.isMultiple(of: 1000), Task.isCancelled { break }
                    var title: String?
                    for columnID in titleIDs {
                        let raw = row.indices.contains(columnID) ? row[columnID] : ""
                        if let clean = try? VaultStore.sanitize(raw) {
                            title = clean
                            break
                        }
                    }
                    guard let title else { continue }
                    let key = nameKey(title)
                    guard existing.contains(key) else { continue }
                    duplicateCount += 1
                    if seenSamples.insert(key).inserted {
                        if samples.count < 3 {
                            samples.append(title)
                        } else {
                            hasMore = true
                        }
                    }
                }
            }
        }

        return AnalysisResult(
            unreadableCounts: unreadable, dateExamples: examples,
            duplicateCount: duplicateCount, duplicateSamples: samples,
            hasMoreDuplicates: hasMore, loadedTitles: loaded)
    }

    private nonisolated static func unreadableCount(for column: CSVColumn, in file: CSVFile) -> Int {
        let type: FieldType
        switch column.target {
        case .created: type = .date
        case .field(let field): type = field.type
        case .title, .content, .skipped: return 0
        }
        switch type {
        case .number, .rating, .date, .checkbox: break
        case .text, .select, .multiSelect, .url, .image, .link: return 0
        }
        var bad = 0
        for rowIndex in file.rows.indices {
            if rowIndex.isMultiple(of: 1000), Task.isCancelled { return 0 }
            let row = file.rows[rowIndex]
            let raw = row.indices.contains(column.id) ? row[column.id] : ""
            guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            if column.writing.value(of: raw, as: type) == nil { bad += 1 }
        }
        return bad
    }

    private nonisolated static func existingNoteTitles(in folder: URL) -> Set<String> {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [])
        else { return [] }
        var titles: Set<String> = []
        for entry in entries {
            if Task.isCancelled { return [] }
            let effective: URL
            if entry.lastPathComponent.hasPrefix(".") {
                guard let real = VaultSync.realURL(forPlaceholder: entry) else { continue }
                effective = real
            } else {
                effective = entry
            }
            let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if !isDirectory, ItemKind(fileExtension: effective.pathExtension) == .note {
                titles.insert(nameKey(effective.deletingPathExtension().lastPathComponent))
            }
        }
        return titles
    }

    private nonisolated static func nameKey(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    private nonisolated static func findDateExamples(in file: CSVFile) -> [Int: DateExample] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        let months = calendar.standaloneMonthSymbols
        func monthName(_ month: Int) -> String {
            months.indices.contains(month - 1) ? months[month - 1] : "\(month)"
        }
        var result: [Int: DateExample] = [:]
        for columnIndex in file.columns.indices {
            for row in file.rows {
                let raw = row.indices.contains(columnIndex) ? row[columnIndex] : ""
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let example = ambiguousDate(in: trimmed, monthName: monthName) else { continue }
                result[columnIndex] = example
                break
            }
        }
        return result
    }

    private nonisolated static func ambiguousDate(
        in text: String, monthName: (Int) -> String
    ) -> DateExample? {
        let token = text.prefix { !$0.isWhitespace }
        let parts = token.split(omittingEmptySubsequences: false) { "/.-".contains($0) }
        guard parts.count == 3, parts[0].count <= 2,
              let first = Int(parts[0]), let second = Int(parts[1]),
              Int(parts[2]) != nil,
              (1...12).contains(first), (1...12).contains(second),
              first != second
        else { return nil }
        let sepIndex = parts[0].endIndex
        let sep = sepIndex < token.endIndex ? token[sepIndex] : "/"
        let raw = "\(parts[0])\(sep)\(parts[1])"
        return DateExample(
            raw: raw,
            dayFirstLabel: "\(first) \(monthName(second))",
            monthFirstLabel: "\(monthName(first)) \(second)")
    }

    // MARK: Loading

    /// Reads and parses a CSV file off the main thread. On iOS, waits for
    /// iCloud to download the file first when needed.
    static func load(from url: URL) async throws -> CSVImportDraft {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let real = VaultSync.realURL(forPlaceholder: url) ?? url
        #if os(iOS)
        try await ensureDownloaded(url, real: real)
        #endif
        let (file, columns, examples) = try await parse(real)
        return CSVImportDraft(file: file, fileName: real.lastPathComponent, columns: columns, dateExamples: examples)
    }

    private nonisolated static func parse(
        _ url: URL
    ) async throws -> (CSVFile, [CSVColumn], [Int: DateExample]) {
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let data = try Data(contentsOf: url)
            try Task.checkCancellation()
            let file = try CSVFile(data)
            guard !file.rows.isEmpty else { throw VaultError.emptyCSV }
            try Task.checkCancellation()
            let columns = CSVColumn.columns(of: file)
            let examples = findDateExamples(in: file)
            return (file, columns, examples)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    #if os(iOS)
    /// Waits for iCloud to bring the file to this iPhone, as `FolderDownload`
    /// does for folders.
    private static func ensureDownloaded(_ url: URL, real: URL) async throws {
        let needsDownload = await Task.detached(priority: .userInitiated) {
            !isDownloaded(real)
        }.value
        guard needsDownload else { return }
        try await ImportProgress.shared.run(.downloading) { progress in
            progress(0, 1)
            try? FileManager.default.startDownloadingUbiquitousItem(at: real)
            if url != real {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            }
            let started = Date()
            while !isDownloaded(real), Date().timeIntervalSince(started) < 60 {
                try await Task.sleep(for: .milliseconds(500))
            }
            progress(1, 1)
        }
    }

    private nonisolated static func isDownloaded(_ url: URL) -> Bool {
        let fresh = URL(fileURLWithPath: url.path)
        guard FileManager.default.fileExists(atPath: fresh.path) else { return false }
        let status = try? fresh.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
        return status != .notDownloaded
    }
    #endif
}
