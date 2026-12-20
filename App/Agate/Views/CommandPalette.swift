import SwiftUI
import VaultKit

/// One thing the ⌘K palette can do.
struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    var shortcut: String?
    /// Drawn in place of `systemImage`: a view's own icon, emoji or symbol.
    var icon: IconChoice?
    let action: @MainActor () -> Void
}

/// The ⌘K palette, over the window, as Spotlight: a field, a choice of
/// what to find (All, Pictures, Notes, Bases) and, apart, the results:
/// pictures as a grid of thumbnails, as in Locus, then the best note with
/// its cover, the other notes, bases and commands. With nothing typed it
/// shows the recent pictures and notes and the commands that fit the
/// page. Arrows move, Return opens, ⌘Return or ⌘-click opens in a new tab,
/// Escape closes.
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
    @State private var scope = Scope.all
    @FocusState private var focused: Bool

    /// What the palette finds.
    private enum Scope: CaseIterable {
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

    private static func isPicture(_ item: BaseItem) -> Bool {
        item.kind == .image || item.kind == .pdf
    }

    private enum Row: Identifiable {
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

        var isCommand: Bool {
            if case .command = self { return true }
            return false
        }
    }

    private struct Section: Identifiable {
        let title: String
        let rows: [Row]
        var id: String { title }
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    private var sections: [Section] {
        let commands = scope == .all ? model.paletteCommands(openSettings: { openSettings() }) : []
        let showsPictures = scope == .all || scope == .pictures
        let showsNotes = scope == .all || scope == .notes
        guard !trimmed.isEmpty else {
            let recent = model.recentItems
            return [
                Section(title: Self.pictures, rows: showsPictures ? recent.filter(Self.isPicture).prefix(10).map(Row.item) : []),
                Section(title: String(localized: "Recent"), rows: showsNotes ? recent.filter { !Self.isPicture($0) }.prefix(6).map(Row.item) : []),
                Section(title: String(localized: "Bases"), rows: scope == .bases ? model.sidebar.flatMap(\.allBases).filter(\.isBase).prefix(12).map(Row.base) : []),
                Section(title: String(localized: "Commands"), rows: commands.prefix(8).map(Row.command)),
            ].filter { !$0.rows.isEmpty }
        }
        let words = trimmed.split(separator: " ").map(String.init)
        func matches(_ text: String) -> Bool { words.allSatisfy { text.localizedStandardContains($0) } }
        let bases = scope == .all || scope == .bases
            ? model.sidebar.flatMap(\.allBases).filter { $0.isBase && matches($0.name) }.prefix(scope == .bases ? 20 : 4).map(Row.base)
            : []
        let pictures = showsPictures ? results.filter(Self.isPicture) : []
        let notes = showsNotes ? results.filter { !Self.isPicture($0) } : []
        // The pictures as a grid, then the best note set apart, then the
        // other notes.
        return [
            Section(title: Self.pictures, rows: pictures.prefix(15).map(Row.item)),
            Section(title: Self.topHit, rows: notes.prefix(1).map(Row.item)),
            Section(title: String(localized: "Notes"), rows: notes.dropFirst().map(Row.item)),
            Section(title: String(localized: "Bases"), rows: Array(bases)),
            Section(title: String(localized: "Commands"), rows: commands.filter { matches($0.title) }.prefix(6).map(Row.command)),
        ].filter { !$0.rows.isEmpty }
    }

    private static let topHit = String(localized: "Top Hit")
    private static let pictures = String(localized: "Pictures")
    /// The row the arrows are on: a quiet gray, not the accent.
    static let selection = Color.primary.opacity(0.1)

    var body: some View {
        let sections = self.sections
        let rows = sections.flatMap(\.rows)
        // The field and the results, two pieces of glass, as Spotlight.
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                field(rows: rows)
                if !rows.isEmpty || !trimmed.isEmpty || scope != .all {
                    resultsPanel(sections: sections, rows: rows)
                }
            }
        }
        .frame(width: 600)
        .animation(Theme.quick, value: rows.isEmpty)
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
        .onChange(of: scope) { selection = 0 }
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
        let rows = sections.flatMap(\.rows)
        if rows.indices.contains(selection) { run(rows[selection], inNewTab: model.wantsNewTab) }
    }

    private func field(rows: [Row]) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
            TextField("Search notes, bases and commands", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 19))
                .focused($focused)
                .onSubmit {
                    if searched == query { submit() } else { submitsWhenFound = true }
                }
                .onKeyPress(.downArrow) { move(1, count: rows.count) }
                .onKeyPress(.upArrow) { move(-1, count: rows.count) }
                // Tab goes to the next of All, Pictures, Notes and Bases.
                .onKeyPress(.tab) {
                    let all = Scope.allCases
                    let next = ((all.firstIndex(of: scope) ?? 0) + 1) % all.count
                    withAnimation(Theme.motion) { scope = all[next] }
                    return .handled
                }
                .onKeyPress(.escape) {
                    close()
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
        .frame(height: 54)
        .glassEffect(.regular, in: .capsule)
    }

    @ViewBuilder
    private func resultsPanel(sections: [Section], rows: [Row]) -> some View {
        VStack(spacing: 0) {
            CapsulePicker(Scope.allCases, selection: $scope) { $0.title }
                .controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.top, 12)
            if rows.isEmpty {
                Text(trimmed.isEmpty ? String(localized: "Nothing to show yet.") : String(localized: "No results for “\(trimmed)”."))
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(24)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(sections) { section in
                                if section.title != Self.topHit {
                                    sectionTitle(section.title)
                                }
                                if section.title == Self.pictures {
                                    pictureGrid(section.rows, rows: rows)
                                } else {
                                ForEach(section.rows) { row in
                                    let index = rows.firstIndex { $0.id == row.id } ?? 0
                                    Group {
                                        if section.title == Self.topHit, case .item(let item) = row {
                                            TopHit(item: item, isSelected: index == selection)
                                                .padding(.bottom, 4)
                                        } else {
                                            rowView(row, isSelected: index == selection)
                                        }
                                    }
                                    .id(row.id)
                                    .onTapGesture { run(row, inNewTab: model.wantsNewTab) }
                                    .onHover { if $0 { selection = index } }
                                }
                                }
                            }
                        }
                        .padding(8)
                    }
                    .scrollIndicators(.never)
                    .frame(maxHeight: 420)
                    .onChange(of: selection) { _, newValue in
                        if rows.indices.contains(newValue) { proxy.scrollTo(rows[newValue].id) }
                    }
                }
                footer
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
        .transition(Theme.arrival)
    }

    /// Pictures as thumbnails at their own shape, five to a row, the one
    /// the arrows are on outlined.
    private func pictureGrid(_ section: [Row], rows: [Row]) -> some View {
        MasonryLayout(columns: 5, spacing: 8) {
            ForEach(section) { row in
                if case .item(let item) = row {
                    let index = rows.firstIndex { $0.id == row.id } ?? 0
                    PaletteThumbnail(item: item, isSelected: index == selection)
                        .id(row.id)
                        .onTapGesture { run(row, inNewTab: model.wantsNewTab) }
                        .onHover { if $0 { selection = index } }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
    }

    private var footer: some View {
        HStack(spacing: 16) {
            hint("↑↓", String(localized: "Move"))
            hint("↩", String(localized: "Open"))
            hint("⌘↩", String(localized: "Open in New Tab"))
            hint("⇥", String(localized: "Pictures, Notes, Bases"))
            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(height: 32)
    }

    private func hint(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(keys)
                .font(Theme.smallMedium)
                .foregroundStyle(Theme.secondaryText)
            Text(label)
                .font(Theme.small)
                .foregroundStyle(Theme.tertiaryText)
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(Theme.smallMedium)
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 4)
    }

    @ViewBuilder
    private func rowView(_ row: Row, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            switch row {
            case .command(let command):
                IconImage(icon: command.icon ?? .symbol(command.systemImage), style: AnyShapeStyle(Theme.secondaryText))
                    .font(Theme.icon)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 20)
                Text(command.title)
                    .font(Theme.body)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let shortcut = command.shortcut {
                    Text(shortcut)
                        .font(Theme.body)
                        .foregroundStyle(Theme.tertiaryText)
                }
            case .base(let node):
                BaseIcon(base: node, size: 20)
                Text(node.name)
                    .font(Theme.bodyMedium)
                    .lineLimit(1)
                Text(model.noteCount(of: node) == 1 ? "1 note" : "\(model.noteCount(of: node)) notes")
                    .font(Theme.small)
                    .foregroundStyle(Theme.tertiaryText)
                Spacer(minLength: 8)
            case .item(let item):
                // The note's base, by its icon.
                if let base = model.base(of: item) {
                    BaseIcon(base: base, size: 20)
                } else {
                    Color.clear
                        .frame(width: 20, height: 1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(item.title)
                            .font(Theme.bodyMedium)
                            .lineLimit(1)
                        KindMark(item: item)
                        Text(baseName(of: item))
                            .font(Theme.small)
                            .foregroundStyle(Theme.tertiaryText)
                            .lineLimit(1)
                    }
                    if !item.excerpt.isEmpty {
                        Text(item.excerpt)
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
            }
            if isSelected, !row.isCommand {
                Image(systemName: "return")
                    .font(Theme.glyph)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: Theme.controlHeight + 4)
        .padding(.vertical, 2)
        .background(isSelected ? CommandPalette.selection : .clear, in: Theme.rowShape)
        .contentShape(.rect)
    }

    private func baseName(of item: BaseItem) -> String {
        (item.id as NSString).deletingLastPathComponent
            .split(separator: "/").joined(separator: " › ")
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

/// The best note for what is typed, set apart at the top of the results:
/// its cover when its base shows one, else its base's icon, its title, its
/// base and when it changed, and the start of its text.
private struct TopHit: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem
    let isSelected: Bool
    @State private var cover: NSImage?

    var body: some View {
        let base = model.base(of: item)
        HStack(spacing: 14) {
            Group {
                if let cover {
                    Image(nsImage: cover)
                        .resizable()
                        .scaledToFill()
                } else if let base {
                    BaseIcon(base: base, size: 26)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.fill)
                } else {
                    Theme.fill
                }
            }
            .frame(width: cover == nil ? 56 : 52, height: cover == nil ? 56 : 72)
            .clipShape(.rect(cornerRadius: Theme.controlRadius, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                    KindMark(item: item)
                }
                Text([base?.name, item.modified.formatted(.relative(presentation: .named))].compactMap(\.self).joined(separator: " · "))
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                if !item.excerpt.isEmpty {
                    Text(item.excerpt)
                        .font(Theme.small)
                        .foregroundStyle(Theme.tertiaryText)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if isSelected {
                Image(systemName: "return")
                    .font(Theme.glyph)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(10)
        .background(isSelected ? CommandPalette.selection : Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
        .contentShape(.rect)
        .task(id: coverURL) {
            guard let url = coverURL else {
                cover = nil
                return
            }
            cover = CoverCache.shared.cached(url, maxPixel: 300)
            if cover == nil { cover = await CoverCache.shared.load(url, maxPixel: 300) }
        }
    }

    /// The cover the note's base shows it with in a view, else the note
    /// itself when it is a picture.
    private var coverURL: URL? {
        guard let base = model.base(of: item) else { return nil }
        let field = base.config?.views.first { $0.cover != nil }?.cover
        guard let url = CoverSource.url(for: item, field: field, base: base, model: model),
              !CoverCache.shared.hasFailed(url)
        else { return nil }
        return url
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
                    self?.activeWindow?.renamingViewID = view.id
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
                id: "space-" + space.id.uuidString, title: String(localized: "Go to “\(space.name)”"), systemImage: "square.on.square",
                shortcut: index < 9 ? String(localized: "⌃\(index + 1)") : nil
            ) { [weak self] in
                self?.openSpace(space)
            })
        }
        commands.append(PaletteCommand(id: "open-vault", title: String(localized: "Open Vault…"), systemImage: "archivebox", shortcut: "⌘O") { [weak self] in
            if let self { VaultPanels.open(self) }
        })
        commands.append(PaletteCommand(id: "settings", title: String(localized: "Settings…"), systemImage: "gearshape", shortcut: "⌘,", action: openSettings))
        return commands
    }
}

/// A picture among the palette's results: small, whole, at its own shape,
/// its name under it, outlined while the arrows are on it.
private struct PaletteThumbnail: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem
    let isSelected: Bool
    @State private var image: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if let image, image.size.width > 0, image.size.height > 0 {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(image.size.width / image.size.height, contentMode: .fit)
                } else {
                    Theme.fill.aspectRatio(1, contentMode: .fit)
                }
            }
            .frame(maxWidth: .infinity)
            .clipShape(.rect(cornerRadius: Theme.controlRadius, style: .continuous))
            .choiceOutline(isSelected, cornerRadius: Theme.controlRadius)
            Text(item.title)
                .font(.caption)
                .foregroundStyle(isSelected ? Color.primary : Theme.secondaryText)
                .lineLimit(1)
        }
        .contentShape(.rect)
        .task(id: item.url) {
            // A locked base's pictures are sealed.
            guard !item.isSealedWhole else { return }
            image = CoverCache.shared.cached(item.url, maxPixel: 300)
            if image == nil { image = await CoverCache.shared.load(item.url, maxPixel: 300) }
        }
    }
}
