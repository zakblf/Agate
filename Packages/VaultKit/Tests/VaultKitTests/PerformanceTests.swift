import Foundation
import Testing
@testable import VaultKit

/// Times what a click costs on a vault of 2,000 notes in 10 bases: opening
/// a base, showing a view, grouping a board. Each step prints its time as
/// `PERF <step>: <ms> ms` in the test log (the CI job summary lists them),
/// and fails above a limit set a few times over what the step costs today,
/// so a slow machine does not turn CI red but a regression does.
@Suite(.serialized) struct PerformanceTests {
    static let bases = 10
    static let notesPerBase = 200

    static let config = BaseConfig(fields: [
        FieldDefinition(id: "status", name: "Status", type: .select, options: ["Idea", "Doing", "Done"]),
        FieldDefinition(id: "due", name: "Due", type: .date),
        FieldDefinition(id: "score", name: "Score", type: .number),
        FieldDefinition(id: "done", name: "Done", type: .checkbox),
    ])

    /// Writes the notes straight to disk, as another app or iCloud would.
    static func makeVault(in folder: TemporaryFolder) throws -> (VaultStore, [URL]) {
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Bench"))
        var bases: [URL] = []
        let statuses = ["Idea", "Doing", "Done"]
        for b in 0..<Self.bases {
            let base = try store.createBase(named: "Base \(b)", config: Self.config)
            bases.append(base)
            for n in 0..<Self.notesPerBase {
                let i = b * Self.notesPerBase + n
                let text = """
                    ---
                    created: 2026-0\(1 + i % 9)-1\(i % 9)T10:00:00+00:00
                    status: \(statuses[i % 3])
                    due: 2026-1\(i % 3)-0\(1 + i % 9)
                    score: \(i % 97)
                    done: \(i % 2 == 0)
                    ---
                    # Note \(i)

                    Some text for note \(i), long enough to make an excerpt and to be searched.
                    - [ ] a task
                    """
                try text.write(to: base.appendingPathComponent("Note \(i).md"), atomically: false, encoding: .utf8)
            }
        }
        return (store, bases)
    }

    /// Runs `work` a few times and returns the best time in milliseconds.
    @discardableResult
    static func measure(_ name: String, runs: Int = 5, limit: Double, _ work: () throws -> Void) rethrows -> Double {
        var best = Double.infinity
        let clock = ContinuousClock()
        for _ in 0..<runs {
            let elapsed = try clock.measure(work)
            let ms = Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000
            best = min(best, ms)
        }
        print("PERF \(name): \(String(format: "%.2f", best)) ms")
        #expect(best < limit, "\(name) took \(best) ms")
        return best
    }

    static func oldFormat(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    static func oldParse(_ text: String) -> Date? {
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime]
        if let date = full.date(from: text) { return date }
        let dateOnly = ISO8601DateFormatter()
        dateOnly.formatOptions = [.withFullDate]
        return dateOnly.date(from: text)
    }

    @MainActor
    @Test func openingABaseFromMemory() async throws {
        let folder = try TemporaryFolder()
        defer { withExtendedLifetime(folder) {} }
        let (store, bases) = try Self.makeVault(in: folder)
        let session = VaultSession(store: store, index: try SearchIndex(url: nil))
        let nodes = try store.sidebar().flatMap(\.allBases)
        await session.start(bases: nodes)
        let id = store.relativePath(of: bases[3])
        let board = ViewConfig(id: "b", name: "B", type: .cards, groupBy: "status")
        Self.measure("open a base from memory and show its board", limit: 20) {
            let content = session.content(of: id)
            _ = content.groups(board, by: "status", config: Self.config)
        }
        Self.measure("switch to its table, sorted by Due", limit: 20) {
            let table = ViewConfig(id: "t", name: "T", type: .table, sort: [SortRule(field: "due", dir: .asc)])
            _ = session.content(of: id).visibleItems(table, config: Self.config)
        }
        #expect(session.content(of: id).items.count == Self.notesPerBase)
        // What each key typed after "[[" costs: the titles to link to.
        Self.measure("titles to link to after [[, 2,000 notes", limit: 40) {
            _ = session.titles(matching: "")
        }
        Self.measure("titles to link to after [[No, 2,000 notes", limit: 40) {
            _ = session.titles(matching: "No")
        }
    }

    @Test func vaultOfTwoThousandNotes() throws {
        let folder = try TemporaryFolder()
        defer { withExtendedLifetime(folder) {} }
        let (store, bases) = try Self.makeVault(in: folder)
        let index = try SearchIndex(url: folder.url.appendingPathComponent("index.sqlite"))

        try Self.measure("index the whole vault, first time", runs: 1, limit: 8_000) {
            try index.refreshAll(in: store)
        }
        try Self.measure("check one base against the disk", limit: 150) {
            _ = try index.refresh(base: bases[0], in: store)
        }
        // What every save costs: the one note's rows, not the whole index.
        let saved = bases[0].appendingPathComponent("Note 0.md")
        try Self.measure("index one saved note, 2,000 notes indexed", limit: 20) {
            try index.refresh(file: saved, in: store)
        }
        try Self.measure("read one base from the index", limit: 150) {
            _ = try index.items(inBase: bases[0], store: store)
        }
        var all: [BaseItem] = []
        try Self.measure("read the whole vault from the index", limit: 400) {
            all = try index.allItems(in: store)
        }
        #expect(all.count == Self.bases * Self.notesPerBase)

        // The old way, for comparison: every note's date written out and
        // parsed back with formatters made for each call.
        Self.measure("old default view (newest first), 2,000 notes", runs: 1, limit: 60_000) {
            _ = all.sorted { Self.oldParse(Self.oldFormat($0.modified))! > Self.oldParse(Self.oldFormat($1.modified))! }
        }
        let byModified = ViewConfig(id: "t", name: "T", type: .table)
        Self.measure("default view (newest first), 2,000 notes", limit: 60) {
            _ = ViewEngine.apply(byModified, to: all, config: Self.config)
        }
        let byCreated = ViewConfig(id: "c", name: "C", type: .table, sort: [SortRule(field: "created", dir: .asc)])
        Self.measure("sort by Created, 2,000 notes", limit: 150) {
            _ = ViewEngine.apply(byCreated, to: all, config: Self.config)
        }
        let byDue = ViewConfig(
            id: "d", name: "D", type: .table, sort: [SortRule(field: "due", dir: .asc)],
            filter: [FilterRule(field: "status", op: .isNot, value: "Done")])
        Self.measure("filter and sort by a date field, 2,000 notes", limit: 150) {
            _ = ViewEngine.apply(byDue, to: all, config: Self.config)
        }
        Self.measure("group a board by status, 2,000 notes", limit: 60) {
            _ = ViewEngine.groups(all, by: "status", config: Self.config)
        }
        Self.measure("group by a date field, 2,000 notes", limit: 60) {
            _ = ViewEngine.groups(all, by: "due", config: Self.config)
        }

        let note = bases[0].appendingPathComponent("Note 0.md")
        try Self.measure("reindex one saved note", limit: 40) {
            try "---\nstatus: Done\n---\nEdited".write(to: note, atomically: false, encoding: .utf8)
            _ = try index.refresh(file: note, in: store)
        }
    }
}
