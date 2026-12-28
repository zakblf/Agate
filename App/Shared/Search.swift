import SwiftUI
import VaultKit

/// What search finds, on both devices: the kinds of Recent, then the bases.
enum SearchScope: CaseIterable {
    case all, pictures, notes, files, bases

    var title: String { kind?.title ?? String(localized: "Bases") }
    var symbol: String { kind?.symbol ?? "square.stack" }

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

    /// As the index knows them.
    fileprivate var itemKinds: [ItemKind] {
        switch self {
        case .all, .bases: []
        case .pictures: [.image]
        case .notes: [.note, .locked]
        case .files: [.pdf]
        }
    }
}

extension BaseItem {
    /// Shown by its picture, an image or a PDF's first page.
    var isPicture: Bool { kind == .image || kind == .pdf }

    /// Under its name among results: where it is, unless one searches
    /// there, then when it changed, or the text found when its name is not
    /// what was.
    @MainActor
    func foundLine(in place: String?, words: [String]) -> AttributedString {
        let line = excerpt.isEmpty || isNamed(words)
            ? AttributedString(modified.compactLabel) : excerpt.around(words).marking(words)
        guard let place else { return line }
        return AttributedString(place + " · ") + line
    }

    /// Whether its name holds every word.
    func isNamed(_ words: [String]) -> Bool {
        words.allSatisfy { title.localizedStandardContains($0) }
    }
}

/// One thing search is kept to, a token in its field.
enum SearchFilter: Hashable {
    case base(id: String, name: String, icon: String?)
    case tag(String)
    case kind(SearchScope)
    /// Changed since the month began.
    case thisMonth

    /// In the field, and on the pill that puts it there.
    var name: String {
        switch self {
        case .base(_, let name, _): name
        case .tag(let name): "#" + name
        case .kind(let scope): scope.title
        case .thisMonth: String(localized: "This Month")
        }
    }

    /// Before its name in the field; a tag has its #.
    var icon: IconChoice? {
        switch self {
        case .base(_, _, let icon): IconChoice(icon) ?? .baseDefault
        case .tag: nil
        case .kind(let scope): .symbol(scope.symbol)
        case .thisMonth: .symbol("calendar")
        }
    }

    /// Whether the two cannot stand together: one base and one kind at a
    /// time, and among the bases, nothing else.
    fileprivate func excludes(_ other: SearchFilter) -> Bool {
        switch (self, other) {
        case (.base, .base), (.kind, .kind), (.kind(.bases), _), (_, .kind(.bases)): true
        default: self == other
        }
    }
}

/// A filter search offers, and how many notes it would leave.
struct SearchPill: Hashable {
    let filter: SearchFilter
    var count: Int?
}

/// What is searched, in the iPhone's page and in ⌘K: the words, and the
/// tokens before them. On the iPhone it is kept while search is closed: the
/// results and the row in the bar's place share it.
@MainActor
@Observable
final class SearchQuery {
    var text = ""
    private(set) var filters: [SearchFilter] = []
    /// What there is within the filters.
    private var contents = SearchContents()
    /// The filters `contents` were read for: they lag a new one a moment.
    private var contentsFilters: [SearchFilter]?

    /// All the index is asked: the words, and what they are kept to.
    struct Request: Hashable {
        var words: String
        var bounds: SearchBounds
        var isEmpty: Bool { words.isEmpty && bounds.isEmpty }
    }

    var request: Request { Request(words: words, bounds: bounds) }

    private var bounds: SearchBounds {
        var bounds = SearchBounds()
        for filter in filters {
            switch filter {
            case .base(let id, _, _): bounds.base = id
            case .tag(let name): bounds.tags.append(name)
            case .kind(let scope): bounds.kinds = scope.itemKinds
            case .thisMonth: bounds.changedSince = .monthStart
            }
        }
        return bounds
    }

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

    var isEmpty: Bool { text.isEmpty && filters.isEmpty }

    var scope: SearchScope {
        for case .kind(let scope) in filters { return scope }
        return .all
    }

    /// The name of the base searched.
    var baseName: String? {
        for case .base(_, let name, _) in filters { return name }
        return nil
    }

    /// Among other filters, a long one would be cut.
    var prompt: String {
        guard filters.count == 1 else { return String(localized: "Search") }
        return baseName.map { String(localized: "Search in \($0)") } ?? String(localized: "Search")
    }

    // MARK: Filters

    /// Puts a filter in the field, in the place of the one it excludes and
    /// of the words that found it.
    func keep(to filter: SearchFilter) {
        filters.removeAll { $0.excludes(filter) }
        filters.append(filter)
        text = ""
    }

    func remove(_ filter: SearchFilter) {
        filters.removeAll { $0 == filter }
    }

    /// Takes off the last filter, once nothing is typed.
    func removeLast() -> Bool {
        guard text.isEmpty, !filters.isEmpty else { return false }
        filters.removeLast()
        return true
    }

    func clear() {
        text = ""
        filters = []
    }

    /// Reads what the filters leave, for those offered next.
    func readContents(_ read: @MainActor (SearchBounds) async -> SearchContents) async {
        let filters = filters
        let found = await read(bounds)
        guard !Task.isCancelled else { return }
        contents = found
        contentsFilters = filters
    }

    /// The tags named as what is typed, which searching in would keep to:
    /// after a "#" alone, the most used.
    var matchingTags: [TagCount] {
        guard contentsFilters == filters, scope != .bases, !text.isEmpty else { return [] }
        let isTag = text.hasPrefix("#")
        let names = text.split(separator: " ").map { $0.hasPrefix("#") ? $0.dropFirst() : $0 }.filter { !$0.isEmpty }
        guard isTag || !names.isEmpty else { return [] }
        let found = otherTags.filter { tag in names.allSatisfy { tag.name.localizedStandardContains($0) } }
        return Array(found.prefix(isTag ? 6 : 2))
    }

    private var otherTags: [TagCount] {
        contents.tags.filter { tag in
            !filters.contains { if case .tag(let name) = $0 { name.lowercased() == tag.name.lowercased() } else { false } }
        }
    }

    /// Before anything is typed: the kinds, then, once kept to something,
    /// what it holds, each leaving some of it and not all. Nil while that is
    /// read.
    var pills: [SearchPill]? {
        guard text.isEmpty, scope != .bases else { return [] }
        guard !filters.isEmpty else {
            return SearchScope.allCases.filter { $0 != .all }.map { SearchPill(filter: .kind($0)) }
        }
        guard contentsFilters == filters else { return nil }
        var pills = otherTags.map { SearchPill(filter: .tag($0.name), count: $0.count) }
            .filter(narrows)
        pills = Array(pills.prefix(2))
        if !filters.contains(.thisMonth) { pills.append(SearchPill(filter: .thisMonth, count: contents.changed)) }
        if scope == .all {
            pills.append(SearchPill(filter: .kind(.pictures), count: contents.pictures))
            pills.append(SearchPill(filter: .kind(.files), count: contents.files))
        }
        return pills.filter(narrows)
    }

    private func narrows(_ pill: SearchPill) -> Bool {
        guard let count = pill.count else { return true }
        return count > 0 && count < contents.count
    }
}

extension Date {
    static var monthStart: Date {
        Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
    }
}

// MARK: Views

/// What search offers to keep to, over its results: the kinds, as wide as
/// them; then what is in what is searched, with how many.
struct SearchPills: View {
    let search: SearchQuery
    let height: CGFloat

    var body: some View {
        if search.filters.isEmpty {
            HStack(spacing: 8) {
                ForEach(search.pills ?? [], id: \.self) { pill($0, isWide: true) }
            }
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(search.pills ?? [], id: \.self) { pill($0, isWide: false) }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .frame(height: height)
        }
    }

    private func pill(_ pill: SearchPill, isWide: Bool) -> some View {
        Button { search.keep(to: pill.filter) } label: {
            HStack(spacing: 6) {
                Text(verbatim: pill.filter.name)
                if let count = pill.count {
                    Text(verbatim: "\(count)")
                        .monospacedDigit()
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
            .font(Theme.bodyMedium)
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(1)
            .padding(.horizontal, isWide ? 0 : 12)
            .frame(maxWidth: isWide ? .infinity : nil)
            .frame(height: height)
            .background(Theme.fill, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// A filter in the field: a click takes it out.
struct SearchToken: View {
    let filter: SearchFilter
    let remove: () -> Void

    var body: some View {
        Button(action: remove) {
            HStack(spacing: 5) {
                switch filter.icon {
                case .emoji(let emoji): Text(verbatim: emoji)
                case .symbol(let name): Image(systemName: name)
                case nil: EmptyView()
                }
                Text(verbatim: filter.name)
                    .lineLimit(1)
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(Theme.pressed, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(filter.name)
        .accessibilityHint("Removes this filter")
    }
}

extension String {
    /// The text on one line, from a little before the first of `words` when
    /// it comes far in it.
    func around(_ words: [String]) -> String {
        let line = replacingOccurrences(of: "\n", with: " ")
        let found = words.compactMap { line.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive])?.lowerBound }.min()
        guard let found, let start = line.index(found, offsetBy: -20, limitedBy: line.startIndex),
              start > line.startIndex else { return line }
        let word = line[start..<found].firstIndex(of: " ").map { line.index(after: $0) } ?? start
        return "…" + line[word...]
    }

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
