import Foundation

/// Joins two versions of a note made from the same one: the edits typed in
/// Agate and the ones that came from elsewhere (iCloud, another app). Edits
/// to different lines or properties are both kept; when both sides changed
/// the same line or property differently there is no merge and the caller
/// keeps the other version as a copy.
public enum NoteMerge {
    public static func merge(base: Note, mine: Note, theirs: Note) -> Note? {
        guard let frontmatter = merge(base: base.frontmatter, mine: mine.frontmatter, theirs: theirs.frontmatter),
              let body = merge(base: base.body, mine: mine.body, theirs: theirs.body)
        else { return nil }
        var merged = theirs
        merged.frontmatter = frontmatter
        merged.body = body
        return merged
    }

    /// Theirs, with each property mine changed put on top.
    static func merge(base: Frontmatter, mine: Frontmatter, theirs: Frontmatter) -> Frontmatter? {
        var merged = theirs
        for key in Set(base.keys).union(mine.keys) where mine[key] != base[key] {
            guard theirs[key] == base[key] || theirs[key] == mine[key] else { return nil }
            merged[key] = mine[key]
        }
        return merged
    }

    /// A three-way merge of lines.
    static func merge(base: String, mine: String, theirs: String) -> String? {
        if mine == theirs || theirs == base { return mine }
        if mine == base { return theirs }
        let original = lines(base)
        let a = hunks(from: original, to: lines(mine))
        let b = hunks(from: original, to: lines(theirs))
        var all = a
        for hunk in b where !a.contains(hunk) {
            guard !a.contains(where: { $0.conflicts(with: hunk) }) else { return nil }
            all.append(hunk)
        }
        // An insertion goes before a change starting at the same line.
        all.sort { ($0.start, $0.end) < ($1.start, $1.end) }
        var result: [Substring] = []
        var position = 0
        for hunk in all {
            result += original[position..<hunk.start]
            result += hunk.lines
            position = hunk.end
        }
        result += original[position...]
        return result.joined(separator: "\n")
    }

    /// Lines `base[start..<end]` replaced by `lines`.
    struct Hunk: Equatable {
        var start: Int
        var end: Int
        var lines: [Substring]

        func conflicts(with other: Hunk) -> Bool {
            let overlaps = start < other.end && other.start < end
            let sameInsertion = start == end && other.start == other.end && start == other.start
            return overlaps || sameInsertion
        }
    }

    static func lines(_ text: String) -> [Substring] {
        text.split(separator: "\n", omittingEmptySubsequences: false)
    }

    static func hunks(from base: [Substring], to other: [Substring]) -> [Hunk] {
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in other.difference(from: base) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var hunks: [Hunk] = []
        var (i, j) = (0, 0)
        while i < base.count || j < other.count {
            guard removed.contains(i) || inserted.contains(j) else {
                i += 1
                j += 1
                continue
            }
            let (start, from) = (i, j)
            while removed.contains(i) || inserted.contains(j) {
                if removed.contains(i) { i += 1 }
                if inserted.contains(j) { j += 1 }
            }
            hunks.append(Hunk(start: start, end: i, lines: Array(other[from..<j])))
        }
        return hunks
    }
}
