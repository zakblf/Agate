import SwiftUI
import VaultKit

/// Search the whole vault: titles, text and properties, on a page of its
/// own over the one it was opened from. One plain list: the notes changed
/// last until something is typed, then the bases whose name matches and the
/// notes, best first. The field, its filters and what it suggests are in
/// the bar's place (`Dock`).
struct SearchTab: View {
    let search: SearchQuery
    @Environment(MobileModel.self) private var model
    @State private var results: [BaseItem] = []
    @State private var searched = ""

    var body: some View {
        ScrollView {
            found
                .padding(.horizontal, Theme.margin)
                .padding(.top, 12)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollDismissesKeyboard(.immediately)
        .task {
            let tags = await model.tagCounts()
            if tags != search.tags { search.tags = tags }
        }
        .task(id: search.query) {
            let query = search.query
            guard !query.isEmpty else {
                results = []
                return
            }
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let found = await model.search(query)
            guard !Task.isCancelled else { return }
            results = found
            searched = query
        }
    }

    @ViewBuilder
    private var found: some View {
        if search.scope == .bases {
            let bases = matchingBases
            if bases.isEmpty {
                nothing
            } else {
                list(title: search.words.isEmpty ? String(localized: "Bases") : nil, bases: bases)
            }
        } else if search.query.isEmpty {
            // What was changed last.
            let recent = model.recentItems.filter(search.holds)
            if !recent.isEmpty {
                list(title: String(localized: "Recent"), notes: Array(recent.prefix(20)))
            }
        } else {
            let notes = results.filter(search.holds)
            // A base is what one looks for by its name, not in another.
            let bases = search.scope == .all && search.filter == nil ? Array(matchingBases.prefix(3)) : []
            if !notes.isEmpty || !bases.isEmpty {
                list(title: search.words.isEmpty ? search.filter?.title : nil, bases: bases, notes: notes)
            } else if searched == search.query {
                nothing
            }
        }
    }

    private var nothing: some View {
        EmptyState(
            systemImage: "magnifyingglass",
            message: search.words.isEmpty ? String(localized: "No Results") : String(localized: "No results for “\(search.words)”."))
            .padding(.top, 60)
    }

    @ViewBuilder
    private func list(title: String?, bases: [SidebarNode] = [], notes: [BaseItem] = []) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if let title {
                SectionTitle(title)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(bases) { node in
                Button {
                    model.open(.base(node.id))
                } label: {
                    SearchBaseRow(node: node, words: search.terms)
                }
                .buttonStyle(.plain)
            }
            // Pictures alone are seen better than read.
            if search.scope == .pictures {
                MasonryLayout(columns: 3, spacing: 8) {
                    ForEach(notes) { item in
                        link(to: item) { SearchThumbnail(item: item) }
                    }
                }
                .padding(.top, 4)
            } else {
                ForEach(notes) { item in
                    link(to: item) {
                        SearchRow(item: item, words: search.terms, showsBase: !search.isInBase)
                    }
                }
            }
        }
    }

    private func link(to item: BaseItem, @ViewBuilder label: () -> some View) -> some View {
        Button {
            model.open(.note(item.id))
        } label: {
            label()
        }
        .buttonStyle(.pressable)
        .contextMenu { ItemActionButtons(item: item) }
    }

    /// The bases whose name holds every word typed, as on the Mac.
    private var matchingBases: [SidebarNode] {
        let words = search.terms
        return model.allBases.filter { node in
            let name = model.displayName(node)
            return node.isBase && (search.scope == .bases || !words.isEmpty)
                && words.allSatisfy { name.localizedStandardContains($0) }
        }
    }
}

// MARK: Results

/// A note found: its title, then its base and its text, and its picture on
/// the right when it has one.
private struct SearchRow: View {
    @Environment(MobileModel.self) private var model
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    let item: BaseItem
    /// What was typed, in bold where it is.
    let words: [String]
    /// False in one base alone, whose notes say when they changed.
    let showsBase: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(item.title.marking(words))
                        .font(.body.weight(.medium))
                        .foregroundStyle(item.kind == .locked ? Theme.secondaryText : Color.primary)
                        .nameLines()
                    KindMark(item: item)
                    if model.isPending(item) {
                        Image(systemName: "icloud.and.arrow.down")
                            .font(.caption)
                            .foregroundStyle(Theme.tertiaryText)
                            .accessibilityLabel("Downloading")
                    }
                }
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let cover {
                CoverImage(url: cover, maxPixel: 200)
                    .frame(width: 44, height: 44)
                    .clipShape(.rect(cornerRadius: Theme.smallRadius, style: .continuous))
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 60)
        .contentShape(.rect)
    }

    private var detail: AttributedString {
        let place = showsBase ? model.baseName(ofItemAt: item.id) : item.modified.compactLabel
        // The text helps to choose among results; the last notes are known.
        guard !words.isEmpty, !item.excerpt.isEmpty else { return AttributedString(place) }
        return AttributedString(place + " · ") + item.excerpt.replacingOccurrences(of: "\n", with: " ").marking(words)
    }

    /// The note's cover, as its base's first view with covers shows it.
    private var cover: URL? {
        guard let node = model.node(id: (item.id as NSString).deletingLastPathComponent) else { return nil }
        let field = model.config(of: node)?.views.first { $0.cover != nil }?.cover
        guard let url = CoverSource.url(for: item, field: field, base: node.url, model: model) else { return nil }
        return url.isFileURL || loadsWebImages ? url : nil
    }
}

/// A base found: its icon, its name and how many notes it holds.
private struct SearchBaseRow: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let words: [String]

    var body: some View {
        HStack(spacing: 10) {
            BaseIcon(icon: model.baseIcon(node), size: 19)
                .frame(width: 26)
            Text(model.displayName(node).marking(words))
                .font(.body.weight(.medium))
                .nameLines()
            Spacer(minLength: 8)
            Text("\(model.noteCount(of: node))")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.tertiaryText)
        }
        .frame(minHeight: 48)
        .contentShape(.rect)
    }
}

extension String {
    /// The text with the words searched in bold, where one of its own
    /// starts with them, as the search finds them.
    fileprivate func marking(_ words: [String]) -> AttributedString {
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

/// A picture of the results at its own shape, its name under it.
private struct SearchThumbnail: View {
    let item: BaseItem
    @State private var image: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if let image, image.size.width > 0, image.size.height > 0 {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(image.size.width / image.size.height, contentMode: .fit)
                } else {
                    Theme.fill.aspectRatio(1, contentMode: .fit)
                }
            }
            .frame(maxWidth: .infinity)
            .clipShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
            // A page of a PDF is as white as this one.
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            }
            Text(item.title)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
        }
        .contentShape(.rect)
        .task(id: item.url) {
            // A locked base's pictures are sealed.
            guard !item.isSealedWhole else { return }
            image = CoverCache.shared.cached(item.url, maxPixel: 400)
            if image == nil { image = await CoverCache.shared.load(item.url, maxPixel: 400) }
        }
    }
}

// MARK: What is searched

/// The one place or tag search is kept to.
enum SearchFilter: Hashable {
    case base(id: String, name: String, icon: String?)
    case tag(String)

    /// Over its notes, and on what suggests it.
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

/// What is searched, kept while search is closed: the results and the row
/// in the bar's place share it.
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
        return switch scope {
        case .all: true
        case .pictures: item.isPicture
        case .notes: !item.isPicture
        case .bases: false
        }
    }

    /// The bases and the tags whose name starts as the word being typed,
    /// to search in them alone: a "#" asks for tags, an "in:" for bases.
    func suggestions(among bases: [SidebarNode], icon: (SidebarNode) -> String?) -> [SearchFilter] {
        guard filter == nil, scope != .bases, var word = typed.map(String.init) else { return [] }
        let isTag = word.hasPrefix("#"), isBase = word.lowercased().hasPrefix("in:")
        if isTag { word.removeFirst() }
        if isBase { word.removeFirst(3) }
        func matches(_ name: String) -> Bool {
            word.isEmpty || name.range(of: word, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }
        let places = isTag ? [] : bases.filter { $0.isBase && matches($0.name) }
            .prefix(isBase ? 8 : 2).map { SearchFilter.base(id: $0.id, name: $0.name, icon: icon($0)) }
        let names = isBase ? [] : tags.filter { matches($0.name) }
            .prefix(isTag ? 8 : 4).map { SearchFilter.tag($0.name) }
        return places + names
    }

    /// Keeps to one of them, in place of the word that named it.
    func accept(_ suggestion: SearchFilter) {
        if let typed { text.removeLast(typed.count) }
        filter = suggestion
    }

    /// The word being typed.
    private var typed: Substring? {
        guard let last = text.last, !last.isWhitespace else { return nil }
        return text.split(whereSeparator: \.isWhitespace).last
    }

    func clear() {
        text = ""
        filter = nil
    }
}

// MARK: The field

/// The field, on the glass the bar leaves it: the base or the tag searched,
/// what is typed, then the filters and ✕, which empties it, then closes it.
struct SearchField: View {
    @Environment(MobileModel.self) private var model
    @Bindable var search: SearchQuery
    /// A field of its own on the band; in the bar's place, the glass is it.
    let isFilled: Bool
    let close: () -> Void
    @FocusState private var isFocused: Bool

    static let height: CGFloat = 52

    var body: some View {
        HStack(spacing: 8) {
            if let filter = search.filter {
                token(filter)
                    .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
            }
            TextField("Search", text: $search.text)
                .focused($isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .frame(minWidth: 70)
            HStack(spacing: 0) {
                filters
                Button { search.isEmpty ? close() : search.clear() } label: {
                    Image(systemName: search.isEmpty ? "xmark" : "xmark.circle.fill")
                        .foregroundStyle(search.isEmpty ? Theme.secondaryText : Theme.tertiaryText)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: Theme.buttonSize, height: Theme.buttonSize)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(search.isEmpty ? Text("Close Search") : Text("Clear"))
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 4)
        .frame(maxHeight: .infinity)
        .background(isFilled ? Theme.fill : .clear, in: .capsule)
        // It stops growing, as the system's search field does.
        .dynamicTypeSize(...Theme.controlTypeLimit)
        .contentShape(.capsule)
        .onTapGesture { isFocused = true }
        .onAppear { isFocused = true }
        .accessibilityAction(.escape, close)
        .animation(Theme.quick, value: search.filter)
        .animation(Theme.quick, value: search.isEmpty)
    }

    /// The base or the tag searched: a tap takes it out.
    private func token(_ filter: SearchFilter) -> some View {
        Button { search.filter = nil } label: {
            HStack(spacing: 4) {
                if case .base(_, _, let icon) = filter {
                    IconGlyph(icon: IconChoice(icon) ?? .baseDefault)
                }
                Text(filter.name)
                    .lineLimit(1)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 10)
            .frame(height: Theme.pillHeight)
            .background(Theme.accent.opacity(0.15), in: .capsule)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // A long name leaves room to type.
        .layoutPriority(1)
        .accessibilityLabel(filter.title)
        .accessibilityHint("Removes this filter")
    }

    /// Every filter in one menu.
    private var filters: some View {
        Menu {
            Picker("Kind", selection: $search.scope) {
                ForEach(SearchScope.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Menu("In a Base", systemImage: "square.stack") {
                ForEach(model.allBases.filter(\.isBase)) { node in
                    choice(.base(id: node.id, name: model.displayName(node), icon: model.baseIcon(node))) {
                        BaseMenuLabel(node: node)
                    }
                }
            }
            if !search.tags.isEmpty {
                Menu("With a Tag", systemImage: "number") {
                    ForEach(search.tags, id: \.self) { tag in
                        choice(.tag(tag.name)) { Text(verbatim: "#" + tag.name) }
                    }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .foregroundStyle(search.isFiltered ? Theme.accent : Color.primary)
                .frame(width: Theme.buttonSize, height: Theme.buttonSize)
                .contentShape(.rect)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel("Filters")
        .accessibilityValue(search.isFiltered ? [search.scope.title, search.filter?.title].compactMap(\.self).joined(separator: ", ") : "")
    }

    /// One of a filter's, checked when it is on, and let go picked again.
    private func choice(_ filter: SearchFilter, @ViewBuilder label: () -> some View) -> some View {
        Toggle(isOn: Binding { search.filter == filter } set: { search.filter = $0 ? filter : nil }, label: label)
            // The app's own is not one a menu can draw.
            .toggleStyle(.automatic)
    }
}

extension SearchScope {
    /// The recent notes' symbols, for the same kinds.
    fileprivate var symbol: String {
        switch self {
        case .all: WallKind.all.symbol
        case .pictures: WallKind.pictures.symbol
        case .notes: WallKind.notes.symbol
        case .bases: "square.stack"
        }
    }
}

/// Over the field as a word is typed: the bases and the tags it could name,
/// each a capsule that keeps the search to it.
struct SearchSuggestions: View {
    let suggestions: [SearchFilter]
    /// At both ends of the row, which scrolls to the screen's edges.
    let margin: CGFloat
    let accept: (SearchFilter) -> Void

    static let height: CGFloat = Theme.buttonSize

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button { accept(suggestion) } label: {
                        HStack(spacing: 6) {
                            if case .base(_, _, let icon) = suggestion {
                                IconGlyph(icon: IconChoice(icon) ?? .baseDefault)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            Text(suggestion.title)
                                .lineLimit(1)
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Theme.fill, in: .capsule)
                        .frame(height: Self.height)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .contentMargins(.horizontal, margin, for: .scrollContent)
        .frame(height: Self.height)
        .dynamicTypeSize(...Theme.controlTypeLimit)
    }
}
