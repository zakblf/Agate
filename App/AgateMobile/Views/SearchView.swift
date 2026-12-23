import SwiftUI
import VaultKit

/// Search the whole vault: titles, text and properties, with `#tag` and
/// `in:Base` filters, and All, Pictures, Notes or Bases above the results,
/// as ⌘K on the Mac: pictures as a grid of thumbnails at their own shape.
/// The results float on glass over the page search was opened from, which
/// `MainTabs` blurs. The field and its keys are in the bar's place (`Dock`).
struct SearchTab: View {
    @Bindable var search: SearchQuery
    @Bindable var router: Router
    @Environment(MobileModel.self) private var model
    @State private var results: [BaseItem] = []
    @State private var searched = ""

    var body: some View {
        NavigationStack(path: $router.path) {
            ScrollView {
                content
                    .padding(.horizontal, Theme.margin)
                    .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.immediately)
            // The page behind shows through.
            .containerBackground(.clear, for: .navigation)
            .toolbar(.hidden, for: .navigationBar)
            .agateDestinations()
        }
        .task {
            let tags = await model.tagCounts()
            if tags != search.tags { search.tags = tags }
        }
        .task(id: search.words) {
            let text = search.words
            guard !text.isEmpty else {
                results = []
                return
            }
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let found = await model.search(text)
            guard !Task.isCancelled else { return }
            results = found
            searched = text
        }
        .environment(router)
    }

    private var scope: SearchScope { search.scope }
    private var showsPictures: Bool { scope == .all || scope == .pictures }
    private var showsNotes: Bool { scope == .all || scope == .notes }

    private static func isPicture(_ item: BaseItem) -> Bool {
        item.kind == .image || item.kind == .pdf
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            CapsulePicker(SearchScope.allCases, selection: $search.scope) { $0.title }
                .frame(maxWidth: .infinity)
            found
        }
    }

    @ViewBuilder
    private var found: some View {
        let trimmed = search.words
        if trimmed.isEmpty {
            // What was opened last, in the scope picked.
            let recent = model.recentItems
            let pictures = showsPictures ? Array(recent.filter(Self.isPicture).prefix(9)) : []
            let notes = showsNotes ? Array(recent.filter { !Self.isPicture($0) }.prefix(6)) : []
            let bases = scope == .bases ? Array(model.allBases.filter { $0.kind == .base }.prefix(20)) : []
            VStack(alignment: .leading, spacing: 16) {
                if !pictures.isEmpty { pictureGrid(pictures) }
                if !notes.isEmpty { section(String(localized: "Recent"), notes) }
                if !bases.isEmpty { basesSection(bases) }
            }
        } else {
            let pictures = showsPictures ? Array(results.filter(Self.isPicture).prefix(15)) : []
            let notes = showsNotes ? results.filter { !Self.isPicture($0) } : []
            let bases = matchingBases
            if pictures.isEmpty && notes.isEmpty && bases.isEmpty {
                if searched == trimmed {
                    EmptyState(systemImage: "magnifyingglass", message: String(localized: "No results for “\(trimmed)”."))
                        .padding(.top, 40)
                }
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    if !pictures.isEmpty { pictureGrid(pictures) }
                    if let first = notes.first {
                        // The best match first, with its cover, as on the Mac.
                        section(String(localized: "Top Hit"), [first], showsCover: true)
                        if notes.count > 1 {
                            section(String(localized: "Notes"), Array(notes.dropFirst()))
                        }
                    }
                    // Then the bases whose name matches, as ⌘K lists them.
                    if !bases.isEmpty { basesSection(bases) }
                }
            }
        }
    }

    /// Pictures as thumbnails at their own shape, three to a row.
    private func pictureGrid(_ items: [BaseItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(String(localized: "Pictures"))
                .padding(.horizontal, 4)
            MasonryLayout(columns: 3, spacing: 8) {
                ForEach(items) { item in
                    Button {
                        router.open(.note(item.id))
                    } label: {
                        SearchThumbnail(item: item)
                    }
                    .buttonStyle(.pressable)
                    .contextMenu { ItemActionButtons(item: item) }
                }
            }
            .padding(8)
            .glassEffect(.regular, in: .rect(cornerRadius: Theme.groupRadius, style: .continuous))
        }
    }

    /// The bases whose name holds every word typed, as on the Mac: four at
    /// most among the rest, twenty with Bases picked. A "#tag" or an "in:"
    /// filter is not a word of a name.
    private var matchingBases: [SidebarNode] {
        guard scope == .all || scope == .bases else { return [] }
        let words = search.words.split(separator: " ").map(String.init)
            .filter { !$0.hasPrefix("#") && !$0.lowercased().hasPrefix("in:") }
        guard !words.isEmpty else { return [] }
        return Array(model.allBases.filter { node in
            guard node.kind == .base else { return false }
            let name = model.displayName(node)
            return words.allSatisfy { name.localizedStandardContains($0) }
        }.prefix(scope == .bases ? 20 : 4))
    }

    private func basesSection(_ bases: [SidebarNode]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(String(localized: "Bases"))
                .padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(bases) { node in
                    Button {
                        router.open(.base(node.id))
                    } label: {
                        HStack(spacing: 12) {
                            if model.canOpen(node) {
                                BaseIcon(color: model.baseColor(node), icon: model.baseIcon(node), size: 17)
                                    .frame(width: 22)
                            } else {
                                Image(systemName: "lock.fill")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                                    .frame(width: 22)
                            }
                            Text(model.displayName(node))
                                .font(.subheadline.weight(.semibold))
                                .nameLines()
                            Spacer(minLength: 8)
                            if model.canOpen(node) {
                                Text("\(model.noteCount(of: node))")
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(Theme.tertiaryText)
                            }
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .top) {
                        if node.id != bases.first?.id {
                            Rectangle()
                                .fill(Theme.border)
                                .frame(height: Theme.hairline)
                                .padding(.horizontal, 12)
                        }
                    }
                }
            }
            .glassEffect(.regular, in: .rect(cornerRadius: Theme.groupRadius, style: .continuous))
        }
    }

    private func section(_ title: String, _ items: [BaseItem], showsCover: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title)
                .padding(.horizontal, 4)
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    Button {
                        router.open(.note(item.id))
                    } label: {
                        ItemRow(item: item, showsBase: true, cover: showsCover ? cover(of: item) : nil, isOnGlass: true)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { ItemActionButtons(item: item) }
                    .overlay(alignment: .top) {
                        if item.id != items.first?.id {
                            Rectangle()
                                .fill(Theme.border)
                                .frame(height: Theme.hairline)
                                .padding(.horizontal, 12)
                        }
                    }
                }
            }
            .glassEffect(.regular, in: .rect(cornerRadius: Theme.groupRadius, style: .continuous))
        }
    }

    /// The note's cover, as its base's first view with covers shows it.
    private func cover(of item: BaseItem) -> URL? {
        guard let node = model.node(id: (item.id as NSString).deletingLastPathComponent) else { return nil }
        return CoverSource.url(
            for: item, field: model.config(of: node)?.views.first { $0.cover != nil }?.cover,
            base: node.url, model: model)
    }
}

/// What is searched, kept while search is closed: the results and the row
/// in the bar's place share it.
@MainActor
@Observable
final class SearchQuery {
    var text = "" {
        didSet { if text != oldValue { opened = nil } }
    }
    var scope = SearchScope.all
    var tags: [TagCount] = []
    /// The keyboard comes up with the field: when search opens, not when a
    /// note goes back to its results.
    var opensKeyboard = true
    /// The list opened with a key, as opposed to by typing.
    private var opened: SearchList?

    /// The text without a "#" or "in:" still waiting for its name.
    var words: String {
        text.split(separator: " ")
            .filter { !["#", "in:", "in:\""].contains($0.lowercased()) }
            .joined(separator: " ")
    }

    /// The list shown over the row, and what was typed to narrow it.
    var shown: SearchList? { opened ?? typing?.list }
    var prefix: String {
        guard let typing, typing.list == shown else { return "" }
        return typing.prefix
    }

    /// The word being typed, when it starts a tag or a base: its list
    /// opens, narrowed to what follows "#" or "in:".
    private var typing: (list: SearchList, prefix: String, range: Range<String.Index>)? {
        guard let last = text.last, !last.isWhitespace else { return nil }
        var start = text.lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex
        // A quoted base name holds spaces: `in:"Reading l`.
        if text.filter({ $0 == "\"" }).count % 2 == 1,
           let quote = text.range(of: "in:\"", options: [.backwards, .caseInsensitive]) {
            start = quote.lowerBound
        }
        let word = text[start...]
        if word.hasPrefix("#") {
            return (.tags, word.dropFirst().lowercased(), start..<text.endIndex)
        }
        if word.lowercased().hasPrefix("in:") {
            return (.bases, word.dropFirst(3).replacingOccurrences(of: "\"", with: "").lowercased(), start..<text.endIndex)
        }
        return nil
    }

    /// Puts a tag or a base in the text, in place of the one being typed.
    func add(_ token: String) {
        if let typing {
            text.replaceSubrange(typing.range, with: token + " ")
        } else {
            if let last = text.last, !last.isWhitespace { text += " " }
            text += token + " "
        }
        opened = nil
    }

    /// Opens a list, or closes it, with the "#" or "in:" typed for it.
    func toggle(_ list: SearchList) {
        if shown == list {
            if let typing, typing.list == list { text.removeSubrange(typing.range) }
            opened = nil
        } else {
            opened = list
        }
    }
}

/// The field, on the glass the bar leaves it.
struct SearchField: View {
    @Bindable var search: SearchQuery
    /// Where the bar's magnifier comes from.
    let shapes: Namespace.ID
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.secondaryText)
                .matchedGeometryEffect(id: "magnifyingglass", in: shapes, properties: .position)
                .accessibilityHidden(true)
            TextField("Search", text: $search.text)
                .focused($isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !search.text.isEmpty {
                Button { search.text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.tertiaryText)
                        .frame(width: Theme.buttonSize, height: Theme.buttonSize)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, search.text.isEmpty ? 14 : 0)
        .frame(maxHeight: .infinity)
        // Its width is what the keys leave: it stops growing, as the
        // system's search field does.
        .dynamicTypeSize(...Theme.controlTypeLimit)
        .contentShape(.capsule)
        .onTapGesture { isFocused = true }
        .onAppear {
            isFocused = search.opensKeyboard
            search.opensKeyboard = false
        }
    }
}

/// The # and Base keys, which list the tags and the bases to filter by,
/// and ✕, which goes back.
struct SearchKeys: View {
    let search: SearchQuery
    let close: () -> Void

    var body: some View {
        // Without a tag in the vault, there is nothing to list.
        if !search.tags.isEmpty {
            key(.tags, "number", String(localized: "Tags"))
        }
        key(.bases, "square.stack.3d.up", String(localized: "Bases"))
        RoundButton(systemImage: "xmark", label: String(localized: "Close Search"), action: close)
    }

    private func key(_ list: SearchList, _ symbol: String, _ label: String) -> some View {
        Button { search.toggle(list) } label: {
            RoundIcon(systemImage: symbol, isActive: search.shown == list)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(search.shown == list ? .isSelected : [])
    }
}

/// What the # and Base keys list.
enum SearchList {
    case tags, bases
}

/// What search finds, as ⌘K's scopes on the Mac.
enum SearchScope: CaseIterable {
    case all, pictures, notes, bases

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .pictures: String(localized: "Pictures")
        case .notes: String(localized: "Notes")
        case .bases: String(localized: "Bases")
        }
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

/// The glass panel over the search row, as the editor's "+": the tags,
/// of the tags property or written in the text, or the bases. Typing "#"
/// or "in:" opens it too, narrowed to what was typed. A choice completes
/// the query.
struct SearchListPanel: View {
    @Environment(MobileModel.self) private var model
    let search: SearchQuery

    var body: some View {
        let shown = search.shown, prefix = search.prefix
        Group {
            if shown == .tags {
                let rows = search.tags.filter { prefix.isEmpty || $0.name.lowercased().hasPrefix(prefix) }
                if !rows.isEmpty {
                    BarPanel(rows: rows.count) {
                        ForEach(rows, id: \.self) { tag in
                            row(count: tag.count) { search.add("#" + tag.name) } label: {
                                TagChip(tag: "#" + tag.name, color: model.tagColor(tag.name))
                            }
                        }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            } else if shown == .bases {
                let rows = model.sidebar.flatMap(\.allBases).filter { prefix.isEmpty || $0.name.lowercased().hasPrefix(prefix) }
                if !rows.isEmpty {
                    BarPanel(rows: rows.count) {
                        ForEach(rows) { node in
                            row(count: node.itemCount) { search.add(node.name.contains(" ") ? "in:\"\(node.name)\"" : "in:" + node.name) } label: {
                                HStack(spacing: 12) {
                                    BaseIcon(color: model.baseColor(node), icon: model.baseIcon(node), size: 17)
                                        .frame(width: 32, height: 32)
                                        .background(.quaternary, in: .rect(cornerRadius: 8, style: .continuous))
                                    Text(node.name)
                                        .font(.body)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    /// A row of the panel: what it adds, then how many notes it holds.
    private func row<Label: View>(
        count: Int, _ action: @escaping () -> Void, @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                label()
                Spacer(minLength: 8)
                Text("\(count)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .frame(height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
