import Foundation

/// Two versions of a note shown side by side, as a code editor shows a
/// merge conflict: the lines both share, and each place where they differ,
/// for which the user keeps one side, the other, or both.
public struct NoteConflict: Sendable {
    /// A run of lines, the same in both versions or not.
    public enum Block: Sendable, Equatable, Identifiable {
        case same(id: Int, lines: [String])
        case change(id: Int, mine: [String], theirs: [String])

        public var id: Int {
            switch self {
            case .same(let id, _), .change(let id, _, _): id
            }
        }
    }

    /// What is kept where the two versions differ.
    public enum Choice: String, Sendable, CaseIterable {
        case mine, theirs, both
    }

    public let blocks: [Block]

    /// The ids of the blocks that differ.
    public var changeIDs: [Int] {
        blocks.compactMap { if case .change(let id, _, _) = $0 { id } else { nil } }
    }

    /// Compares two notes as they are written on disk, properties included,
    /// line by line.
    public init(mine: Note, theirs: Note) {
        let mineText = (try? NoteCodec.encode(mine)) ?? mine.body
        let theirsText = (try? NoteCodec.encode(theirs)) ?? theirs.body
        self.init(mine: mineText, theirs: theirsText)
    }

    public init(mine: String, theirs: String) {
        blocks = Self.blocks(Self.lines(mine), Self.lines(theirs))
    }

    /// The text made of the shared lines and, at each difference, the side
    /// chosen (`mine` where none is).
    public func text(choosing choices: [Int: Choice]) -> String {
        var lines: [String] = []
        for block in blocks {
            switch block {
            case .same(_, let same):
                lines += same
            case .change(let id, let mine, let theirs):
                switch choices[id] ?? .mine {
                case .mine: lines += mine
                case .theirs: lines += theirs
                case .both: lines += mine + theirs
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    /// The note the choices make.
    public func note(choosing choices: [Int: Choice]) -> Note {
        NoteCodec.decode(text(choosing: choices))
    }

    static func lines(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    /// Groups the difference between two lists of lines into blocks.
    static func blocks(_ a: [String], _ b: [String]) -> [Block] {
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in b.difference(from: a) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var blocks: [Block] = []
        var same: [String] = []
        var (i, j) = (0, 0)
        func flushSame() {
            if !same.isEmpty { blocks.append(.same(id: blocks.count, lines: same)) }
            same = []
        }
        while i < a.count || j < b.count {
            if !removed.contains(i), !inserted.contains(j), i < a.count, j < b.count {
                same.append(a[i])
                i += 1
                j += 1
                continue
            }
            flushSame()
            let (fromA, fromB) = (i, j)
            while (i < a.count && removed.contains(i)) || (j < b.count && inserted.contains(j)) {
                if i < a.count, removed.contains(i) { i += 1 }
                if j < b.count, inserted.contains(j) { j += 1 }
            }
            // Never stuck: lines past one side's end count as changed.
            if i == fromA, j == fromB {
                if i < a.count { i += 1 } else { j += 1 }
            }
            blocks.append(.change(id: blocks.count, mine: Array(a[fromA..<i]), theirs: Array(b[fromB..<j])))
        }
        flushSame()
        return blocks
    }

    // MARK: Finding the other versions

    /// The copies Agate or iCloud kept next to a note when two versions
    /// could not be joined: "Dune (conflict iPhone 2026-11-14).md" from
    /// iCloud, "Dune (Other Version).md" from a save that met a change made
    /// elsewhere. The newest first.
    public static func copies(of url: URL, store: VaultStore) -> [URL] {
        guard ItemKind.isNote(url) else { return [] }
        let folder = url.deletingLastPathComponent()
        let title = store.title(of: url)
        let otherVersion = L10n.string("\(title) (Other Version)").lowercased()
        let conflict = (title + " (conflict ").lowercased()
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)
        else { return [] }
        return files.filter { file in
            guard file != url, ItemKind.isNote(file) else { return false }
            let name = store.title(of: file).lowercased()
            return name.hasPrefix(conflict) || name == otherVersion || name.hasPrefix(otherVersion + " ")
        }
        .sorted { modified($0) > modified($1) }
    }

    /// Whether a note is a copy kept from a conflict, and of which note.
    public static func original(of copy: URL, store: VaultStore) -> URL? {
        let title = store.title(of: copy)
        let folder = copy.deletingLastPathComponent()
        var stem: Substring?
        if let range = title.range(of: " (conflict ", options: .caseInsensitive) {
            stem = title[..<range.lowerBound]
        } else {
            let suffix = L10n.string("\("") (Other Version)")
            if let range = title.range(of: suffix, options: [.caseInsensitive, .backwards]) {
                stem = title[..<range.lowerBound]
            }
        }
        guard let stem, !stem.isEmpty else { return nil }
        let original = folder.appendingPathComponent(String(stem)).appendingPathExtension(copy.pathExtension)
        return FileIO.exists(original) ? original : nil
    }

    private static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
    }
}
