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

/// The ⌘K palette, over the window, as macOS's Spotlight: a field alone on
/// its glass with three round buttons beside it, Notes, Pictures and Bases.
/// Once something is typed the buttons go into the field's glass, which
/// opens down over the results, each its picture and two lines, the kinds
/// of results above them. A round button lists the last notes, the
/// pictures or the bases before anything is typed. Arrows move, Return
/// opens, ⌘Return or ⌘-click opens in a new tab, Escape closes.
struct CommandPalette: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @State private var query = ""
    @State private var results: [BaseItem] = []
    /// The query `results` were found for: they lag the field while a
    /// search runs.
    @State private var searched = ""
    /// Return was pressed before the results caught up with the field.
    @State private var submitsWhenFound = false
    @State private var selection = 0
    @State private var scope = SearchScope.all
    @FocusState private var focused: Bool

    private static let width: CGFloat = 640
    private static let fieldHeight: CGFloat = 56
    private static let gap: CGFloat = 10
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

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }
    /// Whether the field's glass holds results under it.
    private var isOpen: Bool { !trimmed.isEmpty || scope != .all }
    private var isGrid: Bool { scope == .pictures }

    private var rows: [Row] {
        let bases = model.sidebar.flatMap(\.allBases).filter(\.isBase)
        guard !trimmed.isEmpty else {
            switch scope {
            case .all: return []
            case .notes: return model.recentItems.filter { !$0.isPicture }.prefix(12).map(Row.item)
            case .pictures: return model.recentItems.filter(\.isPicture).prefix(24).map(Row.item)
            case .bases: return bases.map(Row.base)
            }
        }
        let words = trimmed.split(separator: " ").map(String.init)
        func matches(_ text: String) -> Bool { words.allSatisfy { text.localizedStandardContains($0) } }
        let named = bases.filter { matches($0.name) }.map(Row.base)
        switch scope {
        case .notes: return results.filter { !$0.isPicture }.map(Row.item)
        case .pictures: return results.filter(\.isPicture).map(Row.item)
        case .bases: return named
        case .all:
            let commands = model.paletteCommands(openSettings: { openSettings() }).filter { matches($0.title) }.prefix(6)
            var all = Array(named.prefix(3))
            all += results.map(Row.item)
            all += commands.map(Row.command)
            all += newNote.map(Row.command)
            return all
        }
    }

    /// A note named as what is typed, in the base a new note goes to.
    private var newNote: [PaletteCommand] {
        let title = trimmed
        guard let base = model.newNoteBase, base.isOpen else { return [] }
        return [PaletteCommand(
            id: "new-named-note", title: String(localized: "New Note “\(title)” in \(base.name)"), systemImage: "square.and.pencil"
        ) { [model] in
            model.createNote(in: base, title: title)
        }]
    }

    var body: some View {
        let rows = self.rows
        let shape = RoundedRectangle(cornerRadius: Self.fieldHeight / 2, style: .continuous)
        GlassEffectContainer(spacing: Self.gap) {
            HStack(alignment: .top, spacing: Self.gap) {
                VStack(spacing: 0) {
                    field(rows: rows)
                    if isOpen {
                        opened(rows)
                            .transition(.opacity)
                    }
                }
                .clipShape(shape)
                // A little of the page's color, to read over covers.
                .glassEffect(.regular.tint(Theme.page.opacity(0.5)), in: shape)
                if !isOpen {
                    ForEach(Self.kinds, id: \.self) { kind in
                        KindButton(kind: kind, side: Self.fieldHeight) { scope = kind }
                    }
                }
            }
        }
        .frame(width: Self.width)
        .animation(Theme.motion, value: isOpen)
        .animation(Theme.motion, value: scope)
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
        .onChange(of: query) { selection = 0 }
        .onChange(of: scope) {
            selection = 0
            focused = true
        }
        // Off the main thread, once typing pauses, as on the iPhone.
        .task(id: query) {
            let text = query
            if !text.trimmingCharacters(in: .whitespaces).isEmpty {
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
        HStack(spacing: 13) {
            Image(systemName: scope.symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 24)
            TextField(scope == .all ? String(localized: "Search") : scope.title, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 22))
                .focused($focused)
                .onSubmit {
                    if searched == query { submit() } else { submitsWhenFound = true }
                }
                .onKeyPress(.downArrow) { move(isGrid ? Self.gridColumns : 1, count: rows.count) }
                .onKeyPress(.upArrow) { move(isGrid ? -Self.gridColumns : -1, count: rows.count) }
                // Among the pictures, sideways too, unless there is text to
                // move in.
                .onKeyPress(.rightArrow) { isGrid && query.isEmpty ? move(1, count: rows.count) : .ignored }
                .onKeyPress(.leftArrow) { isGrid && query.isEmpty ? move(-1, count: rows.count) : .ignored }
                // Tab goes to the next of Notes, Pictures and Bases, then
                // back to all.
                .onKeyPress(.tab) {
                    let all = [SearchScope.all] + Self.kinds
                    scope = all[((all.firstIndex(of: scope) ?? 0) + 1) % all.count]
                    return .handled
                }
                // With nothing typed, it takes off the kind.
                .onKeyPress(.delete) {
                    guard query.isEmpty, scope != .all else { return .ignored }
                    scope = .all
                    return .handled
                }
                .onKeyPress(.escape) {
                    if trimmed.isEmpty, scope != .all { scope = .all } else { close() }
                    return .handled
                }
        }
        .padding(.horizontal, 18)
        .frame(height: Self.fieldHeight)
    }

    @ViewBuilder
    private func opened(_ rows: [Row]) -> some View {
        VStack(spacing: 0) {
            Theme.border
                .frame(height: 0.5)
                .padding(.horizontal, 18)
            if !trimmed.isEmpty { kinds }
            if !rows.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        Group {
                            if isGrid { grid(rows) } else { list(rows) }
                        }
                        .padding(10)
                    }
                    .scrollIndicators(.never)
                    .frame(maxHeight: 440)
                    .onChange(of: selection) { _, new in
                        if rows.indices.contains(new) { proxy.scrollTo(rows[new].id) }
                    }
                }
            } else if trimmed.isEmpty || searched == query {
                Text(trimmed.isEmpty ? String(localized: "Nothing to show yet.") : String(localized: "No results for “\(trimmed)”."))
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
                let isOn = kind == scope
                Button { scope = isOn ? .all : kind } label: {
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
        .padding(.horizontal, 18)
        .padding(.top, 10)
    }

    private func list(_ rows: [Row]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                PaletteRow(row: row, words: trimmed, isSelected: index == selection)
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
        .padding(.horizontal, 8)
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

extension SearchScope {
    fileprivate var symbol: String {
        switch self {
        case .all: "magnifyingglass"
        case .notes: "doc.text"
        case .pictures: "photo"
        case .bases: "cylinder.split.1x2"
        }
    }
}

/// A round button of glass beside the field, as Spotlight's.
private struct KindButton: View {
    let kind: SearchScope
    let side: CGFloat
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            Image(systemName: kind.symbol)
                .font(.system(size: 20, weight: .medium))
                .frame(width: side, height: side)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Theme.page.opacity(0.5)).interactive(), in: .circle)
        .help(kind.title)
        .accessibilityLabel(kind.title)
    }
}

/// A result: its picture or its symbol, its name, and under it where it is
/// and when it changed, or the text that was found.
private struct PaletteRow: View {
    @Environment(AppModel.self) private var model
    let row: CommandPalette.Row
    let words: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 13) {
            icon
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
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
        let isNamed = words.split(separator: " ").allSatisfy { item.title.localizedStandardContains($0) }
        return isNamed || item.excerpt.isEmpty ? item.modified.formatted(.relative(presentation: .named)) : item.excerpt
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
                    Image(systemName: item.isPicture ? "photo" : "doc.text")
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
