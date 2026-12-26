import SwiftUI
import VaultKit

/// One thing the ⌘K palette can do.
struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    var shortcut: String?
    /// Drawn in place of `systemImage`: a view's or a vault's own icon.
    var icon: IconChoice?
    let action: @MainActor () -> Void
}

/// The ⌘K palette, over the page blurred, in two bubbles of glass: the
/// field, then what it finds, each result its picture and two lines, the
/// kinds of results above them. Before anything is typed, the last notes.
/// The filters are the iPhone's: a base or a tag, kept in the field.
/// Arrows move, Return opens, ⌘Return or ⌘-click opens in a new tab, Tab
/// goes from a kind to the next, Escape closes.
struct CommandPalette: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @State private var search = SearchQuery()
    @State private var results: [BaseItem] = []
    /// The query `results` were found for: they lag the field while a
    /// search runs.
    @State private var searched = ""
    /// Return was pressed before the results caught up with the field.
    @State private var submitsWhenFound = false
    @State private var selection = 0
    @State private var filters = MenuPlace()
    @FocusState private var focused: Bool

    private static let width: CGFloat = 600
    private static let fieldHeight: CGFloat = 54
    private static let gap: CGFloat = 10
    /// Its lines' corners, and the space around them.
    private static let radius = Theme.rowRadius + 8
    private static let gridColumns = 4
    private static let kinds = SearchScope.allCases.filter { $0 != .all }
    /// The row the arrows are on: a quiet gray, not the accent.
    static let selection = Theme.pressed

    fileprivate enum Row: Identifiable {
        case command(PaletteCommand)
        case base(SidebarNode)
        case item(BaseItem)

        var id: String {
            switch self {
            case .command(let command): "command:" + command.id
            case .base(let node): "base:" + node.id
            case .item(let item): "item:" + item.id
            }
        }
    }

    private var isGrid: Bool { search.scope == .pictures }

    private var rows: [Row] {
        let words = search.terms
        // A base is what one looks for by its name, not in another.
        let named = search.filter != nil || search.scope == .all && words.isEmpty ? [] : model.sidebar.flatMap(\.allBases)
            .filter { base in base.isBase && words.allSatisfy { base.name.localizedStandardContains($0) } }
            .map(Row.base)
        if search.scope == .bases { return named }
        guard !search.query.isEmpty else {
            let last = model.recentItems.filter(search.holds)
            return last.prefix(isGrid ? 24 : search.scope == .all ? 6 : 12).map(Row.item)
        }
        let notes = results.filter(search.holds).map(Row.item)
        guard !search.isFiltered, !words.isEmpty else { return notes }
        let commands = model.paletteCommands(openSettings: { openSettings() }).filter { command in
            words.allSatisfy { command.title.localizedStandardContains($0) }
        }
        var all = Array(named.prefix(3))
        all += notes
        all += commands.prefix(6).map(Row.command)
        all += newNote.map(Row.command)
        return all
    }

    /// A note named as what is typed, in the base a new note goes to.
    private var newNote: [PaletteCommand] {
        let title = search.words
        guard let base = model.newNoteBase, base.isOpen else { return [] }
        return [PaletteCommand(
            id: "new-named-note", title: String(localized: "New Note “\(title)” in \(base.name)"), systemImage: "square.and.pencil"
        ) { [model] in
            model.createNote(in: base, title: title)
        }]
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
        .animation(Theme.motion, value: search.scope)
        .animation(Theme.quick, value: search.filter)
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
        .task { search.tags = await model.tagCounts() }
        .onChange(of: search.query) { selection = 0 }
        .onChange(of: search.scope) {
            selection = 0
            focused = true
        }
        // Off the main thread, once typing pauses, as on the iPhone.
        .task(id: search.query) {
            let text = search.query
            if !text.isEmpty {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                let found = await model.search(text)
                guard !Task.isCancelled else { return }
                results = found
            } else {
                results = []
            }
            searched = text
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
            if let filter = search.filter {
                token(filter)
                    .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
            }
            TextField("Search notes, bases and commands", text: $search.text)
                .textFieldStyle(.plain)
                .font(.system(size: 19))
                .focused($focused)
                .onSubmit {
                    if searched == search.query { submit() } else { submitsWhenFound = true }
                }
                .onKeyPress(.downArrow) { move(isGrid ? Self.gridColumns : 1, count: rows.count) }
                .onKeyPress(.upArrow) { move(isGrid ? -Self.gridColumns : -1, count: rows.count) }
                // Among the pictures, sideways too, unless there is text to
                // move in.
                .onKeyPress(.rightArrow) { isGrid && search.text.isEmpty ? move(1, count: rows.count) : .ignored }
                .onKeyPress(.leftArrow) { isGrid && search.text.isEmpty ? move(-1, count: rows.count) : .ignored }
                // Tab goes to the next kind, then back to all.
                .onKeyPress(.tab) {
                    let all = [SearchScope.all] + Self.kinds
                    search.scope = all[((all.firstIndex(of: search.scope) ?? 0) + 1) % all.count]
                    return .handled
                }
                // With nothing typed, it takes off the base or the tag,
                // then the kind.
                .onKeyPress(.delete) { widen() ? .handled : .ignored }
                .onKeyPress(.escape) {
                    if !widen() { close() }
                    return .handled
                }
            Button { filters.open(filterMenu) } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(search.filter == nil ? Theme.secondaryText : Theme.accent)
                    .frame(width: 28, height: 28)
                    .contentShape(.circle)
                    .background(MenuPlaceView(place: filters))
            }
            .buttonStyle(.plain)
            .help("Search in a base or a tag")
            .accessibilityLabel("Filters")
            .accessibilityValue(search.filter?.title ?? "")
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

    /// Takes off one thing the search is kept to, once nothing is typed.
    private func widen() -> Bool {
        guard search.text.isEmpty, search.isFiltered else { return false }
        if search.filter != nil { search.filter = nil } else { search.scope = .all }
        return true
    }

    /// The base or the tag searched, as on the iPhone: a click takes it
    /// out.
    private func token(_ filter: SearchFilter) -> some View {
        Button { search.filter = nil } label: {
            HStack(spacing: 5) {
                if case .base(_, _, let icon) = filter {
                    IconImage(icon: IconChoice(icon) ?? .baseDefault, style: AnyShapeStyle(Theme.accent))
                }
                Text(filter.name)
                    .lineLimit(1)
            }
            .font(Theme.bodyMedium)
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 10)
            .frame(maxWidth: 200)
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: 26)
            .background(Theme.accentFill, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(filter.title)
        .accessibilityHint("Removes this filter")
    }

    /// In a Base, With a Tag: the one picked is checked, and let go picked
    /// again.
    private var filterMenu: [MenuEntry] {
        func entry(_ title: String, _ icon: MenuEntry.Icon?, _ filter: SearchFilter) -> MenuEntry {
            let isOn = search.filter == filter
            return MenuEntry(title: title, icon: icon, kind: .action {
                search.filter = isOn ? nil : filter
                focused = true
            }, isOn: isOn)
        }
        let bases = model.openBases.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var entries = [MenuEntry.submenu(String(localized: "In a Base"), "square.stack", isEnabled: !bases.isEmpty, bases.map {
            entry($0.name, .image(MenuIcon.base($0)), .base(id: $0.id, name: $0.name, icon: $0.config?.icon))
        })]
        if !search.tags.isEmpty {
            entries.append(.submenu(String(localized: "With a Tag"), "number", search.tags.map {
                entry("#" + $0.name, nil, .tag($0.name))
            }))
        }
        return entries
    }

    private func found(_ rows: [Row]) -> some View {
        VStack(spacing: 0) {
            kinds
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
            } else if search.query.isEmpty || searched == search.query {
                Text(search.words.isEmpty ? String(localized: "Nothing to show yet.") : String(localized: "No results for “\(search.words)”."))
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(24)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The kinds of results, across the glass: a click keeps one, another
    /// brings all of them back.
    private var kinds: some View {
        HStack(spacing: 8) {
            ForEach(Self.kinds, id: \.self) { kind in
                let isOn = kind == search.scope
                Button { search.scope = isOn ? .all : kind } label: {
                    Text(kind.title)
                        .font(Theme.bodyMedium)
                        .foregroundStyle(isOn ? Color.primary : Theme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(isOn ? Theme.pressed : Theme.fill, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
    }

    private func list(_ rows: [Row]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                PaletteRow(row: row, words: search.terms, isSelected: index == selection)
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
                        PaletteImage(item: item, url: item.isSealedWhole ? nil : item.url)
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
        close()
        switch row {
        case .command(let command):
            command.action()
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
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 13) {
            icon
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title.marking(words))
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    if case .item(let item) = row { KindMark(item: item) }
                }
                if let detail {
                    Text(detail.marking(words))
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if case .command(let command) = row, let shortcut = command.shortcut {
                Text(shortcut)
                    .font(Theme.body)
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 14)
        .frame(height: 54)
        .background(isSelected ? CommandPalette.selection : .clear, in: Theme.rowShape)
        .contentShape(.rect)
    }

    @ViewBuilder
    private var icon: some View {
        switch row {
        case .command(let command):
            IconImage(icon: command.icon ?? .symbol(command.systemImage), style: AnyShapeStyle(Theme.secondaryText), size: 20)
        case .base(let node):
            BaseIcon(base: node, size: 24)
        case .item(let item):
            PaletteImage(item: item, url: cover(of: item))
                .clipShape(.rect(cornerRadius: 9, style: .continuous))
        }
    }

    private var title: String {
        switch row {
        case .command(let command): command.title
        case .base(let node): node.name
        case .item(let item): item.title
        }
    }

    private var detail: String? {
        switch row {
        case .command: nil
        case .base(let node): Counts.notes(model.noteCount(of: node))
        case .item(let item): [model.baseName(of: item), found(in: item)].joined(separator: " · ")
        }
    }

    /// The start of its text when its name is not what was found.
    private func found(in item: BaseItem) -> String {
        let isNamed = words.allSatisfy { item.title.localizedStandardContains($0) }
        return isNamed || item.excerpt.isEmpty ? item.modified.formatted(.relative(presentation: .named)) : item.excerpt.replacingOccurrences(of: "\n", with: " ")
    }

    /// The cover the note's base shows it with in a view, else the file
    /// itself when it is a picture.
    private func cover(of item: BaseItem) -> URL? {
        guard let base = model.base(of: item) else { return nil }
        let field = base.config?.views.first { $0.cover != nil }?.cover
        return CoverSource.shown(for: item, field: field, base: base, model: model)
    }
}

/// A result's picture, filling its frame; the symbol of what it is without
/// one, on nothing.
private struct PaletteImage: View {
    let item: BaseItem
    let url: URL?
    @State private var image: NSImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: item.kind == .pdf ? "doc" : item.isPicture ? "photo" : "doc.text")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.secondaryText)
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
            self?.sheet = .name(.newCategory)
        })
        commands.append(PaletteCommand(id: "sidebar", title: isSidebarVisible ? String(localized: "Hide Sidebar") : String(localized: "Show Sidebar"), systemImage: "sidebar.left", shortcut: "⌃⌘S") { [weak self] in
            self?.isSidebarVisible.toggle()
        })
        if isEncryptionSetUp, !keyring.isEmpty {
            commands.append(PaletteCommand(
                id: "lock-all", title: String(localized: "Lock Everything Now"), systemImage: "lock.square.stack", shortcut: "⌃⌘L"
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
            self?.offerImport()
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
