import SwiftUI
import VaultKit

/// Search the whole vault: titles, text and properties, on a page of its
/// own over the one it was opened from, as ⌘K on the Mac. One plain list:
/// the notes changed last until something is typed, with what to keep to
/// over them, then the bases and the tags named so and the notes, best
/// first. The field and its filters are in the bar's place (`Dock`).
struct SearchTab: View {
    let search: SearchQuery
    @Environment(MobileModel.self) private var model
    @State private var results: [BaseItem] = []
    @State private var searched: SearchQuery.Request?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if search.pills?.isEmpty != true {
                    SearchPills(search: search, height: Theme.pillHeight + 4)
                        .padding(.bottom, 12)
                }
                found
            }
            .padding(.horizontal, Theme.margin)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: search.filters) {
            await search.readContents { await model.searchContents(within: $0) }
        }
        .task(id: search.request) {
            let request = search.request
            if request.isEmpty {
                results = []
            } else {
                if !request.words.isEmpty { try? await Task.sleep(for: .milliseconds(120)) }
                guard !Task.isCancelled else { return }
                let found = await model.search(request.words, within: request.bounds)
                guard !Task.isCancelled else { return }
                results = found
            }
            searched = request
        }
    }

    @ViewBuilder
    private var found: some View {
        let words = search.terms
        let bases = matchingBases
        if search.scope == .pictures {
            // Pictures alone are seen better than read.
            if !results.isEmpty {
                MasonryLayout(columns: 3, spacing: 8) {
                    ForEach(results.prefix(120)) { item in
                        link(to: item) { SearchThumbnail(item: item) }
                    }
                }
            } else if searched == search.request {
                nothing
            }
        } else if search.scope == .bases {
            if bases.isEmpty { nothing } else { list(bases.map(Row.base)) }
        } else if search.text.isEmpty, search.filters.isEmpty || results.isEmpty && searched != search.request {
            // What was changed last, there until a first filter's are read.
            list(model.recentItems.prefix(20).map(Row.note))
        } else {
            let tags = search.matchingTags
            if !results.isEmpty || !bases.isEmpty || !tags.isEmpty {
                list(rows(bases: bases, tags: tags, words: words))
            } else if searched == search.request {
                nothing
            }
        }
    }

    /// In the Mac's order.
    private func rows(bases: [SidebarNode], tags: [TagCount], words: [String]) -> [Row] {
        var rows = bases.prefix(3).map(Row.base)
        rows += results.filter { $0.isNamed(words) }.map(Row.note)
        rows += tags.map(Row.tag)
        rows += results.filter { !$0.isNamed(words) }.map(Row.note)
        return rows
    }

    private var nothing: some View {
        EmptyState(
            systemImage: "magnifyingglass",
            message: search.words.isEmpty ? String(localized: "No Results") : String(localized: "No results for “\(search.words)”."))
            .padding(.top, 60)
    }

    private enum Row: Identifiable {
        case base(SidebarNode)
        case tag(TagCount)
        case note(BaseItem)

        var id: String {
            switch self {
            case .base(let node): "base:" + node.id
            case .tag(let tag): "tag:" + tag.name
            case .note(let item): "note:" + item.id
            }
        }
    }

    /// One `ForEach` for all: a note that went from one to another kept its
    /// line as it was.
    private func list(_ rows: [Row]) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                switch row {
                case .base(let node): line(node)
                case .tag(let tag): line(tag)
                case .note(let item):
                    link(to: item) {
                        SearchRow(item: item, words: search.terms, showsBase: search.baseName == nil)
                    }
                }
            }
        }
    }

    private func line(_ node: SidebarNode) -> some View {
        SearchPlaceRow(
            icon: model.baseIcon(node), name: node.name,
            detail: String(localized: "Base") + " · " + Counts.notes(model.noteCount(of: node)), words: search.terms,
            searchInside: model.canOpen(node) ? {
                search.keep(to: .base(id: node.id, name: node.name, icon: model.baseIcon(node)))
            } : nil
        ) {
            model.open(.base(node.id))
        }
    }

    /// A tag has no page: its notes are here.
    private func line(_ tag: TagCount) -> some View {
        let keep = { search.keep(to: .tag(tag.name)) }
        return SearchPlaceRow(
            icon: "number", name: tag.name,
            detail: String(localized: "Tag") + " · " + Counts.notes(tag.count), words: search.terms,
            searchInside: keep, open: keep)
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

    /// The bases whose name holds every word typed, as on the Mac: one is
    /// looked for by its name, not in another.
    private var matchingBases: [SidebarNode] {
        let words = search.terms
        guard search.scope == .bases || !words.isEmpty && search.baseName == nil else { return [] }
        return model.allBases.filter { node in
            node.isBase && words.allSatisfy { node.name.localizedStandardContains($0) }
        }
    }
}

// MARK: Results

/// A note found: its picture when it has one, its title, then its base and
/// its text.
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
            if let cover = model.homeCoverURL(item, loadsWeb: loadsWebImages) {
                CoverImage(url: cover, maxPixel: 200)
                    .frame(width: 44, height: 44)
                    .clipShape(.rect(cornerRadius: Theme.smallRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: Theme.lineWidth)
                    }
                    .accessibilityHidden(true)
            }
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
                Text(item.foundLine(in: showsBase ? model.baseName(ofItemAt: item.id) : nil, words: words))
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 60)
        .contentShape(.rect)
    }

}

/// A base or a tag found: its icon, its name and how many notes it holds,
/// then Search inside, which puts it in the field.
private struct SearchPlaceRow: View {
    let icon: String?
    let name: String
    let detail: String
    let words: [String]
    /// Nil on a locked base.
    let searchInside: (() -> Void)?
    let open: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 12) {
                    BaseIcon(icon: icon, size: 22)
                        .frame(width: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name.marking(words))
                            .font(.body.weight(.medium))
                            .nameLines()
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
                .frame(minHeight: 60)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            if let searchInside {
                Button(action: searchInside) {
                    Text("Search inside")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(minHeight: 60)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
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
            // A page of a PDF is as white as this one.
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: Theme.lineWidth)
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

// MARK: The field

/// The field, on the glass the bar leaves it: what is searched in, what is
/// typed, then ✕, which empties it, then closes it.
struct SearchField: View {
    @Bindable var search: SearchQuery
    /// A field of its own on the band; in the bar's place, the glass is it.
    let isFilled: Bool
    let close: () -> Void

    /// On the band.
    static let height: CGFloat = 48

    var body: some View {
        BarField(
            prompt: search.prompt, text: $search.text, isEmpty: search.isEmpty, isFilled: isFilled,
            clear: search.clear, close: close
        ) {
            if !search.filters.isEmpty {
                HStack(spacing: 6) {
                    ForEach(search.filters, id: \.self) { filter in
                        SearchToken(filter: filter) { search.remove(filter) }
                            .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
                    }
                }
                .font(Theme.bodyMedium)
                .frame(height: Theme.pillHeight)
                // A long name leaves room to type.
                .layoutPriority(1)
            }
        } after: {
            EmptyView()
        }
        .animation(Theme.quick, value: search.filters)
    }
}

/// A field on the bar's glass: what comes before the words, the words, what
/// comes after, and ✕, which empties it, then closes it.
struct BarField<Before: View, After: View>: View {
    let prompt: String
    @Binding var text: String
    let isEmpty: Bool
    /// A field of its own on the band; in the bar's place, the glass is it.
    let isFilled: Bool
    /// The keyboard comes with it, rather than at a tap.
    var isReady = true
    var onFocus: (Bool) -> Void = { _ in }
    let clear: () -> Void
    let close: () -> Void
    @ViewBuilder let before: Before
    @ViewBuilder let after: After
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            before
            TextField(prompt, text: $text)
                .focused($isFocused)
                .submitLabel(.search)
                // As Safari's: no empty row for the words it would suggest.
                .keyboardType(.webSearch)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .frame(minWidth: 70)
            HStack(spacing: 0) {
                after
                // Always there, it has nothing to close until it is used.
                if isReady || isFocused || !isEmpty {
                    BarCross(isEmpty: isEmpty, closes: Text("Close Search"), clear: clear, close: close)
                        .transition(.opacity)
                }
            }
        }
        .barField(isFilled: isFilled)
        .onTapGesture { isFocused = true }
        .onAppear { if isReady { isFocused = true } }
        .onChange(of: isFocused) { onFocus(isFocused) }
        .accessibilityAction(.escape, close)
        .animation(Theme.quick, value: isEmpty)
        .animation(Theme.quick, value: isFocused)
    }
}

/// ✕ at the end of a field of the bar: it empties it, then closes it.
struct BarCross: View {
    let isEmpty: Bool
    /// What it says for VoiceOver once it closes.
    let closes: Text
    let clear: () -> Void
    let close: () -> Void

    var body: some View {
        Button { isEmpty ? close() : clear() } label: {
            Image(systemName: isEmpty ? "xmark" : "xmark.circle.fill")
                .foregroundStyle(isEmpty ? Theme.secondaryText : Theme.tertiaryText)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: Theme.buttonSize, height: Theme.buttonSize)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isEmpty ? closes : Text("Clear"))
    }
}

extension View {
    /// What every field of the bar is drawn on.
    func barField(isFilled: Bool) -> some View {
        padding(.leading, 20)
            .padding(.trailing, 4)
            .frame(maxHeight: .infinity)
            .background(isFilled ? Theme.fill : .clear, in: .capsule)
            // It stops growing, as the system's search field does.
            .dynamicTypeSize(...Theme.controlTypeLimit)
            .contentShape(.capsule)
    }

    /// The band of glass set on the keyboard, under a field away from the
    /// bar, as the one the bar opens into. It goes on under the keyboard,
    /// behind its round corners. Off, the field's own capsule of glass.
    func keyboardBand(isOn: Bool = true) -> some View {
        padding(.horizontal, isOn ? Dock.bandMargin : 0)
            .padding(.vertical, isOn ? Dock.bandEdge : 0)
            .padding(.bottom, isOn ? Dock.bandUnder : 0)
            .glassEffect(.regular, in: .rect(cornerRadius: isOn ? Dock.bandRadius : SearchField.height / 2, style: .continuous))
            .padding(.bottom, isOn ? -Dock.bandUnder : 8)
            .padding(.horizontal, isOn ? 0 : Theme.margin)
    }
}
