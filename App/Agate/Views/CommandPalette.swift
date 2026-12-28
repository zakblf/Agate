import SwiftUI
import VaultKit

/// One thing the ⌘K palette can do.
struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    /// Under it.
    var detail: String?
    let systemImage: String
    var shortcut: String?
    /// Drawn in place of `systemImage`: a view's or a vault's own icon.
    var icon: IconChoice?
    let action: @MainActor () -> Void
}

/// The ⌘K palette, over the page blurred, in two bubbles of glass: the
/// field, then what it finds, each result its picture and two lines. Before
/// anything is typed, the last notes, and over them what to keep to: the
/// kinds, then, in a base, what it holds.
/// As one types, the bases and tags named so come up; Tab, or a click on
/// Search inside, puts one in the field, which searches only there. Arrows
/// move, Return opens, ⌘Return or ⌘-click opens in a new tab, ⌫ takes off
/// the last filter, Escape too, then closes.
struct CommandPalette: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @State private var search = SearchQuery()
    @State private var results: [BaseItem] = []
    /// What `results` were found for: they lag the field while a search
    /// runs.
    @State private var searched: SearchQuery.Request?
    /// Return was pressed before the results caught up with the field.
    @State private var submitsWhenFound = false
    @State private var selection = 0
    @FocusState private var focused: Bool

    private static let width: CGFloat = 600
    private static let fieldHeight: CGFloat = 54
    private static let gap: CGFloat = 10
    /// Its lines' corners, and the space around them.
    private static let radius = Theme.rowRadius + 8
    private static let gridColumns = 4
    /// The row the arrows are on: a quiet gray, not the accent.
    static let selection = Theme.pressed

    fileprivate enum Row: Identifiable {
        case command(PaletteCommand)
        case base(SidebarNode)
        case tag(TagCount)
        case item(BaseItem)

        var id: String {
            switch self {
            case .command(let command): "command:" + command.id
            case .base(let node): "base:" + node.id
            case .tag(let tag): "tag:" + tag.name
            case .item(let item): "item:" + item.id
            }
        }

        /// What Tab keeps the search to: the base or the tag it is.
        var filter: SearchFilter? {
            switch self {
            case .base(let node) where node.isOpen: .base(id: node.id, name: node.name, icon: node.config?.icon)
            case .tag(let tag): .tag(tag.name)
            default: nil
            }
        }
    }

    private var isGrid: Bool { search.scope == .pictures }

    private var rows: [Row] {
        // Its grid holds nothing else.
        if isGrid { return results.map(Row.item) }
        let words = search.terms
        // A base is what one looks for by its name, not in another.
        let bases = search.baseName != nil || search.scope != .bases && words.isEmpty ? [] : model.sidebar.flatMap(\.allBases)
            .filter { base in base.isBase && words.allSatisfy { base.name.localizedStandardContains($0) } }
            .map(Row.base)
        if search.scope == .bases { return bases }
        // The last notes stay until those of a first filter are read.
        if search.text.isEmpty, search.filters.isEmpty || results.isEmpty && searched != search.request {
            return model.recentItems.prefix(6).map(Row.item)
        }
        var all = Array(bases.prefix(3))
        all += results.filter { $0.isNamed(words) }.map(Row.item)
        all += search.matchingTags.map(Row.tag)
        all += results.filter { !$0.isNamed(words) }.map(Row.item)
        guard search.filters.isEmpty, !words.isEmpty else { return all }
        let commands = model.paletteCommands(openSettings: { openSettings() }).filter { command in
            words.allSatisfy { command.title.localizedStandardContains($0) }
        }
        all += commands.prefix(6).map(Row.command)
        all += newNote.map(Row.command)
        return all
    }

    /// A note named as what is typed, in the base a new note goes to.
    private var newNote: [PaletteCommand] {
        let title = search.words
        guard let base = model.newNoteBase, base.isOpen else { return [] }
        return [PaletteCommand(
            id: "new-named-note", title: String(localized: "New Note “\(title)”"), detail: String(localized: "In \(base.name)"),
            systemImage: "square.and.pencil"
        ) { [model] in
            model.createNote(in: base, title: title)
        }]
    }

    /// The row Tab searches in: the one the arrows are on, or the first that
    /// can be.
    private func inside(_ rows: [Row]) -> Int? {
        if rows.indices.contains(selection), rows[selection].filter != nil { return selection }
        return rows.firstIndex { $0.filter != nil }
    }

    /// The end of the name of the base or the tag the arrows are on, after
    /// what is typed of it.
    private func ending(_ rows: [Row]) -> String {
        guard !search.text.isEmpty, rows.indices.contains(selection), let filter = rows[selection].filter else { return "" }
        let name = if case .tag(let tag) = filter, !search.text.hasPrefix("#") { tag } else { filter.name }
        guard let typed = name.range(of: search.text, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) else { return "" }
        return String(name[typed.upperBound...])
    }

    var body: some View {
        let rows = self.rows
        // Two bubbles, never one glass between them.
        GlassEffectContainer(spacing: 0) {
            VStack(spacing: Self.gap) {
                field(rows: rows)
                    .glassEffect(.regular, in: .capsule)
                found(rows)
                    .clipShape(.rect(cornerRadius: Self.radius, style: .continuous))
                    .glassEffect(.regular, in: .rect(cornerRadius: Self.radius, style: .continuous))
            }
        }
        .frame(width: Self.width)
        .animation(Theme.quick, value: search.filters)
        .defaultFocus($focused, true)
        // The field takes the keys at once, from ⌘K or Search's button
        // alike: set on appearing, the focus was lost while the field was
        // not yet in the window, as the palette arrives, or to the page's
        // editor, which held the keys. Set again once it is in, until it
        // holds.
        .task {
            for delay in [0, 30, 120, 300] {
                try? await Task.sleep(for: .milliseconds(delay))
                if focused { return }
                focused = true
            }
        }
        .task(id: search.filters) {
            await search.readContents { await model.searchContents(within: $0) }
        }
        .onChange(of: search.request) { selection = 0 }
        .onChange(of: search.filters) { focused = true }
        // Off the main thread, once typing pauses, as on the iPhone.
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
            if submitsWhenFound {
                submitsWhenFound = false
                submit()
            }
        }
    }

    /// Opens the row the arrows are on.
    private func submit() {
        let rows = self.rows
        if rows.indices.contains(selection) { run(rows[selection], inNewTab: model.wantsNewTab) }
    }

    private func field(rows: [Row]) -> some View {
        @Bindable var search = search
        return HStack(spacing: 13) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 22)
            if !search.filters.isEmpty {
                HStack(spacing: 8) {
                    ForEach(search.filters, id: \.self) { filter in
                        SearchToken(filter: filter) { search.remove(filter) }
                            .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
                    }
                }
                .font(.system(size: 16, weight: .medium))
                .frame(height: 30)
                .layoutPriority(1)
            }
            TextField(search.filters.isEmpty ? String(localized: "Search notes, bases and commands") : search.prompt, text: $search.text)
                .textFieldStyle(.plain)
                .font(.system(size: 19))
                .frame(minWidth: 120)
                .background(alignment: .leading) { ghost(ending(rows)) }
                .focused($focused)
                .onSubmit {
                    if searched == search.request { submit() } else { submitsWhenFound = true }
                }
                .onKeyPress(.downArrow) { move(isGrid ? Self.gridColumns : 1, count: rows.count) }
                .onKeyPress(.upArrow) { move(isGrid ? -Self.gridColumns : -1, count: rows.count) }
                // Among the pictures, sideways too, unless there is text to
                // move in.
                .onKeyPress(.rightArrow) { isGrid && search.text.isEmpty ? move(1, count: rows.count) : .ignored }
                .onKeyPress(.leftArrow) { isGrid && search.text.isEmpty ? move(-1, count: rows.count) : .ignored }
                // Tab searches in the base or the tag that comes up; before
                // one does, it goes to the next kind.
                .onKeyPress(.tab) {
                    if let row = inside(rows) { keep(to: rows[row]) } else { nextKind() }
                    return .handled
                }
                .onKeyPress(.delete) { search.removeLast() ? .handled : .ignored }
                .onKeyPress(.escape) {
                    if !search.removeLast() { close() }
                    return .handled
                }
            Text("esc")
                .font(Theme.smallMedium)
                .foregroundStyle(Theme.tertiaryText)
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(Theme.fill, in: .capsule)
        }
        .padding(.horizontal, 20)
        .frame(height: Self.fieldHeight)
    }

    /// What Tab would complete, in gray after the words.
    private func ghost(_ ending: String) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: search.text)
                .hidden()
            Text(verbatim: ending)
                .foregroundStyle(Theme.tertiaryText)
        }
        .font(.system(size: 19))
        .lineLimit(1)
        .fixedSize()
        .opacity(ending.isEmpty ? 0 : 1)
        .accessibilityHidden(true)
    }

    private func keep(to row: Row) {
        if let filter = row.filter { search.keep(to: filter) }
    }

    /// Kept to nothing but a kind, the next one; from Bases, the last, Tab
    /// goes in the first base.
    private func nextKind() {
        let kinds = SearchScope.allCases
        guard search.text.isEmpty, search.filters.allSatisfy({ $0 == .kind(search.scope) }),
              let index = kinds.firstIndex(of: search.scope), index + 1 < kinds.count else { return }
        search.keep(to: .kind(kinds[index + 1]))
    }

    private func found(_ rows: [Row]) -> some View {
        VStack(spacing: 0) {
            if search.pills?.isEmpty != true {
                SearchPills(search: search, height: 26)
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
            }
            if !rows.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        Group {
                            if isGrid { grid(rows) } else { list(rows) }
                        }
                        .padding(8)
                    }
                    .scrollIndicators(.never)
                    .frame(maxHeight: 440)
                    .onChange(of: selection) { _, new in
                        if rows.indices.contains(new) { proxy.scrollTo(rows[new].id) }
                    }
                }
            } else if search.request.isEmpty || searched == search.request {
                Text(search.words.isEmpty ? String(localized: "Nothing to show yet.") : String(localized: "No results for “\(search.words)”."))
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(24)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func list(_ rows: [Row]) -> some View {
        let taken = inside(rows)
        return LazyVStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                PaletteRow(
                    row: row, words: search.terms, isInBase: search.baseName != nil, isSelected: index == selection,
                    searchInside: index == taken ? { keep(to: row) } : nil)
                    .onTapGesture { run(row, inNewTab: model.wantsNewTab) }
                    .onHover { if $0 { selection = index } }
            }
        }
    }

    /// The pictures at one size, their names under them.
    private func grid(_ rows: [Row]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: Self.gridColumns), spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if case .item(let item) = row {
                    VStack(alignment: .leading, spacing: 5) {
                        PaletteImage(url: item.isSealedWhole ? nil : item.url)
                            .overlay {
                                if item.isSealedWhole {
                                    Image(systemName: "lock")
                                        .font(.system(size: 20))
                                        .foregroundStyle(Theme.secondaryText)
                                }
                            }
                            .frame(height: 104)
                            .clipShape(.rect(cornerRadius: Theme.controlRadius, style: .continuous))
                            .choiceOutline(index == selection, cornerRadius: Theme.controlRadius)
                        Text(item.title)
                            .font(Theme.small)
                            .foregroundStyle(index == selection ? Color.primary : Theme.secondaryText)
                            .lineLimit(1)
                    }
                    .contentShape(.rect)
                    .onTapGesture { run(row, inNewTab: model.wantsNewTab) }
                    .onHover { if $0 { selection = index } }
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private func move(_ offset: Int, count: Int) -> KeyPress.Result {
        guard count > 0 else { return .ignored }
        selection = min(max(selection + offset, 0), count - 1)
        return .handled
    }

    private func close() {
        model.isSearchPresented = false
    }

    private func run(_ row: Row, inNewTab: Bool) {
        // A tag has no page: its notes are here.
        if case .tag(let tag) = row { return search.keep(to: .tag(tag.name)) }
        close()
        switch row {
        case .command(let command):
            command.action()
        case .tag:
            break
        case .base(let node):
            model.openBase(node.id, inNewTab: inNewTab)
        case .item(let item):
            model.open(item, inNewTab: inNewTab)
        }
    }
}

/// A result: its picture or its symbol, its name, and under it where it is
/// and when it changed, or the text that was found.
private struct PaletteRow: View {
    @Environment(AppModel.self) private var model
    let row: CommandPalette.Row
    /// What was typed, in bold where it is.
    let words: [String]
    /// Its base is already in the field.
    let isInBase: Bool
    let isSelected: Bool
    /// Keeps the search to it, on the base or the tag Tab would take.
    let searchInside: (() -> Void)?

    var body: some View {
        HStack(spacing: 13) {
            if hasIcon {
                icon
                    .frame(width: 36, height: 36)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title.marking(words))
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    if case .item(let item) = row { KindMark(item: item) }
                }
                if let detail {
                    Text(detail)
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let searchInside {
                Button(action: searchInside) {
                    HStack(spacing: 7) {
                        Text("Search inside")
                            .font(Theme.body)
                        Text("tab")
                            .font(Theme.smallMedium)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(Theme.pressed, in: .capsule)
                    }
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            if case .command(let command) = row, let shortcut = command.shortcut {
                Text(shortcut)
                    .font(Theme.body)
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(.leading, hasIcon ? 9 : 14)
        .padding(.trailing, 14)
        .frame(height: 54)
        .background(isSelected ? CommandPalette.selection : .clear, in: Theme.rowShape)
        .contentShape(.rect)
    }

    /// A note without a picture has no place for one.
    private var hasIcon: Bool {
        if case .item(let item) = row { cover(of: item) != nil } else { true }
    }

    @ViewBuilder
    private var icon: some View {
        switch row {
        case .command(let command):
            IconImage(icon: command.icon ?? .symbol(command.systemImage), style: AnyShapeStyle(Theme.secondaryText), size: 20)
        case .base(let node):
            BaseIcon(base: node, size: 24)
        case .tag:
            IconImage(icon: .symbol("number"), style: AnyShapeStyle(Theme.secondaryText), size: 20)
        case .item(let item):
            PaletteImage(url: cover(of: item))
                .clipShape(.rect(cornerRadius: Theme.coverRadius, style: .continuous))
        }
    }

    private var title: String {
        switch row {
        case .command(let command): command.title
        case .base(let node): node.name
        case .tag(let tag): tag.name
        case .item(let item): item.title
        }
    }

    private var detail: AttributedString? {
        switch row {
        case .command(let command): command.detail.map { AttributedString($0) }
        case .base(let node): AttributedString(String(localized: "Base") + " · " + Counts.notes(model.noteCount(of: node)))
        case .tag(let tag): AttributedString(String(localized: "Tag") + " · " + Counts.notes(tag.count))
        case .item(let item): item.foundLine(in: isInBase ? nil : model.baseName(of: item), words: words)
        }
    }

    /// The cover the note's base shows it with in a view, else the file
    /// itself when it is a picture.
    private func cover(of item: BaseItem) -> URL? {
        guard let base = model.base(of: item) else { return nil }
        let field = base.config?.views.first { $0.cover != nil }?.cover
        return CoverSource.shown(for: item, field: field, base: base, model: model)
    }
}

/// A result's picture, filling its frame.
private struct PaletteImage: View {
    let url: URL?
    @State private var image: NSImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .task(id: url) {
                guard let url else {
                    image = nil
                    return
                }
                image = CoverCache.shared.cached(url, maxPixel: 300)
                if image == nil { image = await CoverCache.shared.load(url, maxPixel: 300) }
            }
    }
}

extension AppModel {
    /// The commands the palette offers on the current page, most useful
    /// first, named as in the menus.
    func paletteCommands(openSettings: @escaping @MainActor () -> Void) -> [PaletteCommand] {
        var commands: [PaletteCommand] = []
        if let base = selectedBase, base.isOpen {
            commands.append(PaletteCommand(id: "new-note", title: String(localized: "New Note in \(base.name)"), systemImage: "square.and.pencil", shortcut: "⌘N") { [weak self] in
                self?.createNote(in: base)
            })
            for view in base.config?.views ?? [] where view.id != currentView?.id {
                commands.append(PaletteCommand(id: "view-" + view.id, title: String(localized: "Show \(view.name)"), systemImage: view.symbol, icon: view.iconChoice) { [weak self] in
                    self?.selectView(view.id)
                })
            }
            commands.append(PaletteCommand(id: "filter", title: String(localized: "Add Filter…"), systemImage: "line.3.horizontal.decrease", shortcut: "⇧⌘F") { [weak self] in
                self?.isFilterPanelOpen = true
            })
            if let view = currentView {
                if !(view.filter ?? []).isEmpty {
                    commands.append(PaletteCommand(id: "clear-filters", title: String(localized: "Clear Filters"), systemImage: "xmark") { [weak self] in
                        guard var current = self?.currentView else { return }
                        current.filter = nil
                        self?.updateView(current)
                    })
                }
                if view.hasCustomSort {
                    commands.append(PaletteCommand(id: "clear-sort", title: String(localized: "Clear Sort"), systemImage: "xmark") { [weak self] in
                        guard var current = self?.currentView else { return }
                        current.sort = nil
                        self?.updateView(current)
                    })
                }
                commands.append(PaletteCommand(id: "rename-view", title: String(localized: "Rename View…"), systemImage: "pencil") { [weak self] in
                    self?.sheet = .name(.renameView(view))
                })
            }
            commands.append(PaletteCommand(id: "fields", title: String(localized: "Edit Fields…"), systemImage: "list.bullet.rectangle", shortcut: "⌥⌘,") { [weak self] in
                self?.showOptions(.baseFields, of: base)
            })
            commands.append(PaletteCommand(id: "template", title: String(localized: "Edit Note Templates…"), systemImage: "doc.text") { [weak self] in
                self?.showOptions(.template, of: base)
            })
            for template in (base.config?.templates ?? []).dropFirst() {
                commands.append(PaletteCommand(
                    id: "new-from-\(template.id)", title: String(localized: "New \(template.name) in \(base.name)"), systemImage: "doc.badge.plus"
                ) { [weak self] in
                    self?.createNote(in: base, templateID: template.id)
                })
            }
            commands.append(PaletteCommand(
                id: "favorite", title: isFavorite(base) ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"),
                systemImage: isFavorite(base) ? "star.slash" : "star"
            ) { [weak self] in
                self?.toggleFavorite(base)
            })
        } else if selectedBaseID == nil, let base = newNoteBase {
            commands.append(PaletteCommand(id: "new-note", title: String(localized: "New Note in \(base.name)"), systemImage: "square.and.pencil", shortcut: "⌘N") { [weak self] in
                self?.createNote(in: base)
            })
        }
        if let item = selectedItem, !item.isLegacyLocked {
            commands.append(PaletteCommand(id: "rename-note", title: String(localized: "Rename Note…"), systemImage: "pencil") { [weak self] in
                self?.sheet = .name(.renameNote(item))
            })
            if item.isInLockedBase {
                // Locked with its base.
            } else if item.isLocked {
                if item.isUnlocked {
                    commands.append(PaletteCommand(id: "relock-note", title: String(localized: "Lock Note Now"), systemImage: "lock") { [weak self] in
                        self?.relock(item)
                    })
                } else {
                    commands.append(PaletteCommand(id: "open-locked-note", title: String(localized: "Unlock Note"), systemImage: "lock.open") { [weak self] in
                        self?.unlock(item)
                    })
                }
                commands.append(PaletteCommand(id: "unlock-note", title: String(localized: "Remove Lock"), systemImage: "lock.open") { [weak self] in
                    self?.removeLock(item)
                })
            } else {
                commands.append(PaletteCommand(id: "lock-note", title: String(localized: "Lock Note"), systemImage: "lock") { [weak self] in
                    self?.lock(item)
                })
            }
            commands.append(PaletteCommand(id: "trash-note", title: String(localized: "Move Note to Trash"), systemImage: "trash") { [weak self] in
                self?.trash(item)
            })
        }
        commands.append(PaletteCommand(id: "new-tab", title: String(localized: "New Tab"), systemImage: "plus.square.on.square", shortcut: "⌘T") { [weak self] in
            self?.newTab()
        })
        if canCloseTab {
            commands.append(PaletteCommand(id: "close-tab", title: String(localized: "Close Tab"), systemImage: "xmark.square", shortcut: "⌘W") { [weak self] in
                self?.closeActiveTab()
            })
        }
        if canGoBack {
            commands.append(PaletteCommand(id: "back", title: String(localized: "Back"), systemImage: "chevron.left", shortcut: "⌘[") { [weak self] in
                self?.goBack()
            })
        }
        commands.append(PaletteCommand(id: "home", title: String(localized: "Home"), systemImage: "house", shortcut: "⇧⌘H") { [weak self] in
            self?.openHome(inNewTab: false)
        })
        commands.append(PaletteCommand(id: "recent", title: String(localized: "Recent"), systemImage: "clock") { [weak self] in
            self?.openRecent()
        })
        commands.append(PaletteCommand(id: "new-base", title: String(localized: "New Base…"), systemImage: "square.stack", shortcut: "⇧⌘N") { [weak self] in
            self?.sheet = .name(.newBase(in: nil))
        })
        commands.append(PaletteCommand(id: "new-category", title: String(localized: "New Collection…"), systemImage: "rectangle.stack.badge.plus") { [weak self] in
            self?.sheet = .name(.newCategory())
        })
        commands.append(PaletteCommand(id: "sidebar", title: isSidebarVisible ? String(localized: "Hide Sidebar") : String(localized: "Show Sidebar"), systemImage: "sidebar.left", shortcut: "⌃⌘S") { [weak self] in
            self?.isSidebarVisible.toggle()
        })
        if isEncryptionSetUp, !keyring.isEmpty {
            commands.append(PaletteCommand(
                id: "lock-all", title: String(localized: "Lock Everything"), systemImage: "lock.square.stack", shortcut: "⌃⌘L"
            ) { [weak self] in
                self?.lockNow()
            })
        }
        if isEncryptionSetUp, hasClosedLocks {
            commands.append(PaletteCommand(
                id: "unlock-all", title: String(localized: "Unlock Everything"), systemImage: "lock.open", shortcut: "⌃⌘U"
            ) { [weak self] in
                self?.unlockAll()
            })
        }
        commands.append(PaletteCommand(id: "import", title: String(localized: "Import Notes…"), systemImage: "square.and.arrow.down") { [weak self] in
            self?.showImportAssistant()
        })
        if let store {
            commands.append(PaletteCommand(id: "finder", title: String(localized: "Show Vault in Finder"), systemImage: "folder") { [weak self] in
                self?.revealInFinder(store.root)
            })
        }
        for (index, space) in spaces.enumerated() where space.id != currentSpaceID {
            commands.append(PaletteCommand(
                id: "space-" + space.id.uuidString, title: String(localized: "Go to “\(space.name)”"), systemImage: "archivebox",
                shortcut: index < 9 ? String(localized: "⌃\(index + 1)") : nil, icon: space.iconChoice
            ) { [weak self] in
                self?.openSpace(space)
            })
        }
        commands.append(PaletteCommand(id: "open-vault", title: String(localized: "Open Vault…"), systemImage: "folder", shortcut: "⌘O") { [weak self] in
            if let self { VaultPanels.open(self) }
        })
        commands.append(PaletteCommand(id: "settings", title: String(localized: "Settings…"), systemImage: "gearshape", shortcut: "⌘,", action: openSettings))
        return commands
    }
}
