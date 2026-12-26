import SwiftUI
import VaultKit

/// What search finds, on both devices: the kinds of Recent, then the bases.
enum SearchScope: CaseIterable {
    case all, pictures, notes, files, bases

    var title: String { kind?.title ?? String(localized: "Bases") }
    var symbol: String { kind?.symbol ?? "square.stack" }

    /// Whether a note is found in it.
    func holds(_ item: BaseItem) -> Bool { kind?.holds(item) ?? false }

    /// Recent's own, but for the bases.
    private var kind: RecentKind? {
        switch self {
        case .all: .all
        case .pictures: .pictures
        case .notes: .notes
        case .files: .files
        case .bases: nil
        }
    }
}

extension BaseItem {
    /// Shown by its picture, an image or a PDF's first page.
    var isPicture: Bool { kind == .image || kind == .pdf }
}

/// The one place or tag search is kept to.
enum SearchFilter: Hashable {
    case base(id: String, name: String, icon: String?)
    case tag(String)

    /// Over its notes.
    var title: String {
        switch self {
        case .base(_, let name, _): String(localized: "In \(name)")
        case .tag(let name): "#" + name
        }
    }

    /// In the field.
    var name: String {
        switch self {
        case .base(_, let name, _): name
        case .tag(let name): "#" + name
        }
    }

    /// As the index reads it.
    fileprivate var query: String {
        switch self {
        case .base(let id, _, _): "in:\"\(id)\""
        case .tag(let name): "#\"\(name)\""
        }
    }
}

/// What is searched, in the iPhone's page and in ⌘K. On the iPhone it is
/// kept while search is closed: the results and the row in the bar's place
/// share it.
@MainActor
@Observable
final class SearchQuery {
    var text = ""
    var scope = SearchScope.all {
        didSet { if scope == .bases { filter = nil } }
    }
    var filter: SearchFilter? {
        didSet { if filter != nil, scope == .bases { scope = .all } }
    }
    /// The vault's, the most used first.
    var tags: [TagCount] = []

    /// The text without a "#" or "in:" still waiting for its name.
    var words: String {
        text.split(separator: " ")
            .filter { !["#", "in:", "in:\""].contains($0.lowercased()) }
            .joined(separator: " ")
    }

    /// The words looked for in names and texts: a "#tag" or an "in:"
    /// filter typed is not one.
    var terms: [String] {
        words.split(separator: " ").map(String.init)
            .filter { !$0.hasPrefix("#") && !$0.lowercased().hasPrefix("in:") }
    }

    /// What the index is asked.
    var query: String {
        [filter?.query, words].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " ")
    }

    var isEmpty: Bool { text.isEmpty && filter == nil }
    /// Whether not everything is searched, which lights the filters' button.
    var isFiltered: Bool { scope != .all || filter != nil }

    var isInBase: Bool {
        if case .base = filter { true } else { false }
    }

    /// Whether a result is of the kind picked, and in the very base: the
    /// index also finds those whose name only starts as its own.
    func holds(_ item: BaseItem) -> Bool {
        if case .base(let id, _, _) = filter, (item.id as NSString).deletingLastPathComponent != id { return false }
        return scope.holds(item)
    }

    func clear() {
        text = ""
        filter = nil
    }
}

extension String {
    /// The text with the words searched in bold, where one of its own
    /// starts with them, as the search finds them.
    func marking(_ words: [String]) -> AttributedString {
        var text = AttributedString(self)
        for word in words {
            var start = text.startIndex
            while start < text.endIndex,
                  let found = text[start...].range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) {
                let startsWord = found.lowerBound == text.startIndex
                    || !text.characters[text.characters.index(before: found.lowerBound)].isLetter
                if startsWord {
                    text[found].inlinePresentationIntent = .stronglyEmphasized
                    break
                }
                start = found.upperBound
            }
        }
        return text
    }
}
