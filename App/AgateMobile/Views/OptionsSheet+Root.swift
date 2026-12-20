import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// MARK: First page

/// The view's layout and name, its settings, then its base's.
struct OptionsRoot: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    @Binding var path: [OptionsPage]
    let close: () -> Void
    let trashBase: () -> Void
    @State private var confirmsTrash = false
    @State private var baseName = ""
    @State private var addsFiles = false
    @FocusState private var isBaseNameFocused: Bool

    var body: some View {
        Form {
            // The base on the page itself, its settings and its open
            // view's in gray rows below.
            Section {
                baseHeader
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
            .listRowBackground(Color.clear)
            // Close to the bar above and to the view below: a form's
            // margins are made for a group of rows, not for a header.
            .listSectionSpacing(8)
            // The base's settings in a few groups, as the Mac's panel:
            // what it holds, how it is kept, then the Trash on its own.
            Section {
                baseRows
            }
            .listRowBackground(Color.clear)
            if model.canOpen(node) {
                Section {
                    keepRows
                }
                .listRowBackground(Color.clear)
            }
            Section {
                Button(role: .destructive) {
                    confirmsTrash = true
                } label: {
                    DestructiveLabel(String(localized: "Move to Trash"))
                }
            }
            .listRowBackground(Color.clear)
        }
        .listSectionSpacing(12)
        .contentMargins(.top, 4, for: .scrollContent)
        .panelBackground()
        .labelStyle(.row)
        .onAppear { baseName = model.displayName(node) }
        .onChange(of: isBaseNameFocused) { _, isFocused in
            if !isFocused { renameBase() }
        }
        .alert("Move “\(model.displayName(node))” to the Trash?", isPresented: $confirmsTrash) {
            Button("Move to Trash", role: .destructive, action: trashBase)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The base and its notes go to the Trash of iCloud Drive.")
        }
    }

    /// The base's icon, which opens Icon & Color, and its name, typed over
    /// to rename the base.
    private var baseHeader: some View {
        HStack(spacing: 12) {
            Button {
                path.append(.icon)
            } label: {
                BaseIcon(color: model.baseColor(node), icon: model.baseIcon(node), size: 24)
                    .frame(width: Theme.buttonSize, height: Theme.buttonSize)
                    .background(Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!model.canOpen(node))
            .accessibilityLabel("Icon & Color")
            TextField("Base Name", text: $baseName)
                .font(.title3.weight(.semibold))
                .submitLabel(.done)
                .focused($isBaseNameFocused)
                .onSubmit(renameBase)
                .disabled(!model.canOpen(node))
        }
    }

    private func renameBase() {
        let trimmed = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            baseName = model.displayName(node)
            return
        }
        guard trimmed != model.displayName(node) else { return }
        Task { await model.renameBase(node, to: trimmed) }
    }

    /// How many fields the base has.
    private var fieldsSummary: String {
        let count = model.config(of: node)?.fields.count ?? 0
        return count == 0 ? String(localized: "None") : "\(count)"
    }

    /// The default template's name, or how many there are.
    private var templatesSummary: String {
        let templates = model.config(of: node)?.templates ?? []
        guard let first = templates.first else { return String(localized: "None") }
        return templates.count == 1 ? first.name : "\(templates.count)"
    }

    /// What can be done with the base. One behind a padlock can only be
    /// unlocked or thrown away.
    @ViewBuilder
    private var baseRows: some View {
        if model.canOpen(node) {
            // The open view's settings on a page of their own, so this one
            // is about the base.
            let view = model.currentView(of: node)
            NavigationLink(value: OptionsPage.view) {
                LabeledContent {
                    Text(view.name)
                } label: {
                    Label {
                        Text("View")
                    } icon: {
                        IconGlyph(icon: view.iconChoice)
                    }
                }
            }
            NavigationLink(value: OptionsPage.baseFields) {
                LabeledContent {
                    Text(fieldsSummary)
                } label: {
                    Label("Fields", systemImage: "list.bullet.rectangle")
                }
            }
            NavigationLink(value: OptionsPage.template) {
                LabeledContent {
                    Text(templatesSummary)
                } label: {
                    Label("Note Templates", systemImage: "doc.text")
                }
            }
            NavigationLink(value: OptionsPage.category) {
                LabeledContent {
                    Text(model.category(of: node) ?? String(localized: "None"))
                } label: {
                    Label("Collection", systemImage: "rectangle.stack")
                }
            }
            // PDFs and images kept in the base beside its notes, as the
            // Mac's drop from the Finder.
            if node.kind == .base {
                Button {
                    addsFiles = true
                } label: {
                    Label("Add Files…", systemImage: "doc.badge.plus")
                }
                .foregroundStyle(Color.primary)
                .fileImporter(isPresented: $addsFiles, allowedContentTypes: [.pdf, .image, .plainText] + [UTType(filenameExtension: "md")].compactMap(\.self),
                              allowsMultipleSelection: true) { result in
                    switch result {
                    case .success(let urls): Task { await model.addFiles(urls, to: node) }
                    case .failure(let error): model.show(error)
                    }
                }
            }
        } else {
            Button {
                close()
                Task { await model.unlock(node) }
            } label: {
                Label("Unlock", systemImage: "lock.open")
            }
            .foregroundStyle(Color.primary)
        }
    }

    /// How the base is kept: a favorite, locked.
    @ViewBuilder
    private var keepRows: some View {
        Toggle(isOn: Binding(
            get: { model.isFavorite(node) },
            set: { _ in Task { await model.toggleFavorite(node) } })) {
            Label("Favorite", systemImage: "star")
        }
        Toggle(isOn: Binding(
            get: { node.kind == .lockedBase },
            set: { isOn in
                // Asks for Face ID, or the recovery key, over the app.
                close()
                Task {
                    if isOn {
                        await model.lock(node)
                    } else {
                        await model.removeLock(from: node)
                    }
                }
            })) {
            Label("Lock Base", systemImage: "lock")
        }
        if node.kind == .lockedBase {
            Button {
                close()
                model.relock(node)
            } label: {
                Label("Lock Base Now", systemImage: "lock")
            }
            .foregroundStyle(Color.primary)
        }
    }
}

/// The view's settings: its fields, what its layout groups by and shows
/// as covers or boxes, its sort and filter, and copying or deleting it.
struct ViewRows: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    @Binding var confirmsDelete: Bool

    var body: some View {
        let config = model.config(of: node)
        let views = config?.views ?? [.defaultList]
        layoutRows
        Button {
            Task { await model.duplicateView(view.id, of: node) }
        } label: {
            Label("Duplicate View", systemImage: "plus.square.on.square")
        }
        .foregroundStyle(Color.primary)
        if views.count > 1 {
            let index = views.firstIndex { $0.id == view.id } ?? 0
            Button {
                Task { await model.moveView(view.id, of: node, by: -1) }
            } label: {
                Label("Move Left", systemImage: "arrow.left")
            }
            .foregroundStyle(Color.primary)
            .disabled(index == 0)
            Button {
                Task { await model.moveView(view.id, of: node, by: 1) }
            } label: {
                Label("Move Right", systemImage: "arrow.right")
            }
            .foregroundStyle(Color.primary)
            .disabled(index == views.count - 1)
        }
        Button(role: .destructive) {
            confirmsDelete = true
        } label: {
            DestructiveLabel(String(localized: "Delete View"))
        }
        .disabled(views.count <= 1)
    }

    /// What the tiles leave: the layout's switches and the covers' shape.
    @ViewBuilder
    private var layoutRows: some View {
        switch view.layout {
        case .list:
            EmptyView()
        case .table:
            Toggle(isOn: Binding(
                get: { view.showsTotals == true },
                set: { isOn in Task { await model.updateView(view.id, of: node) { $0.showsTotals = isOn ? true : nil } } })) {
                Label("Show Totals", systemImage: "sum")
            }
        case .cards, .board:
            fieldStyle
            coverSize
        case .checklist:
            Toggle(isOn: Binding(
                get: { view.hideChecked == true },
                set: { isOn in Task { await model.updateView(view.id, of: node) { $0.hideChecked = isOn ? true : nil } } })) {
                Label("Hide Checked", systemImage: "eye.slash")
            }
        }
    }

    /// How the cards show their fields, as on the Mac.
    private var fieldStyle: some View {
        LabeledContent {
            CapsulePicker(FieldStyle.allCases, selection: Binding(
                get: { view.shownFieldStyle },
                set: { style in
                    Task { await model.updateView(view.id, of: node) { $0.fieldStyle = style == $0.defaultFieldStyle ? nil : style } }
                }), spokenTitle: { $0.title }, title: { $0.title })
        } label: {
            Label("Fields", systemImage: "list.bullet.rectangle")
        }
    }

    /// The covers' shape, once the view shows them, as on the Mac, and
    /// for the Cards view, how many columns of cards fill this iPhone's
    /// width, as the Mac's Columns does for its window; for the Kanban
    /// view how many columns the screen shows. The Mac's own counts are
    /// for its wider window, so the iPhone keeps its own.
    @ViewBuilder
    private var coverSize: some View {
        if view.type == .cards, !view.isBoard {
            LabeledContent {
                CapsulePicker([1, 2, 3], selection: Binding(
                    get: { model.cardsPerRow(view.id, in: node) },
                    set: { model.setCardsPerRow($0, of: view.id, in: node) }),
                    spokenTitle: { "\($0)" }, title: { "\($0)" })
            } label: {
                Label("Columns", systemImage: "square.grid.3x2")
            }
        }
        if view.isBoard {
            LabeledContent {
                CapsulePicker([1, 2, 3], selection: Binding(
                    get: { model.columnsPerScreen(view.id, in: node) },
                    set: { model.setColumnsPerScreen($0, of: view.id, in: node) }),
                    spokenTitle: { "\($0)" }, title: { "\($0)" })
            } label: {
                Label("Columns per Screen", systemImage: "rectangle.split.3x1")
            }
        }
        if view.cover != nil {
            let current = view.coverFormat ?? .landscape
            LabeledContent {
                CapsulePicker(CoverFormat.allCases, selection: Binding(
                    get: { current },
                    set: { format in
                        Task {
                            await model.updateView(view.id, of: node) { view in
                                view.coverFormat = format
                                view.coverRatio = nil
                                view.coverSize = nil
                            }
                        }
                    }), spokenTitle: { $0.title }, title: { $0.ratioLabel })
            } label: {
                Label("Cover Format", systemImage: "aspectratio")
            }
        }
    }
}

/// The view's settings that open a page, its layout first, each a row
/// with its value, as on the Mac.
struct ViewTiles: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    private struct Tile: Identifiable {
        let page: OptionsPage
        let title: String
        let symbol: String
        let value: String
        var id: String { title }
    }

    /// One row each, as the rows under them: the setting, its value in
    /// gray, and the chevron of the page it opens. The layout first.
    var body: some View {
        row(Tile(page: .layout, title: String(localized: "Layout"), symbol: view.type.symbol, value: view.type.defaultName))
        ForEach(tiles) { tile in
            row(tile)
        }
    }

    private func row(_ tile: Tile) -> some View {
        NavigationLink(value: tile.page) {
            LabeledContent {
                Text(tile.value)
                    .lineLimit(1)
            } label: {
                Label(tile.title, systemImage: tile.symbol)
            }
        }
    }

    private var tiles: [Tile] {
        let config = model.config(of: node)
        var tiles = [Tile(page: .fields, title: String(localized: "Fields"), symbol: "list.bullet",
                          value: String(localized: "\(ShownFields.fields(for: view, config: config).count + (view.isContentShown ? 1 : 0)) shown"))]
        tiles.append(Tile(page: .sort, title: String(localized: "Sort"), symbol: "arrow.up.arrow.down", value: view.sortSummary(in: config) ?? String(localized: "Default")))
        tiles.append(Tile(page: .filter, title: String(localized: "Filter"), symbol: "line.3.horizontal.decrease", value: view.filterSummary(in: config) ?? String(localized: "None")))
        for choice in ViewChoice.choices(for: view.type) {
            tiles.append(Tile(page: .choice(choice), title: choice.title, symbol: choice.symbol, value: choice.value(of: view, in: config)))
        }
        return tiles
    }

}
