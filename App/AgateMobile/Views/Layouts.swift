import SwiftUI
import VaultKit

// MARK: Groups

/// The title of a group: the value as a chip, and the item count.
struct GroupHeader: View {
    @Environment(MobileModel.self) private var model
    let value: String?
    let field: FieldDefinition
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            if let value {
                switch field.type {
                case .select, .multiSelect:
                    TagChip(tag: value, color: model.tagColor(value))
                case .checkbox:
                    Text(value == "true" ? "Checked" : "Unchecked")
                        .font(.subheadline.weight(.semibold))
                default:
                    Text(value)
                        .font(.subheadline.weight(.semibold))
                }
            } else {
                Text("No \(field.name)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            Text("\(count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.tertiaryText)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.primary)
        .textCase(nil)
        .padding(.horizontal, 6)
    }
}

// MARK: Table

/// Rows and columns, the title column scrolling with the others, one way
/// at a time as on the board: across or down, never on a slant. Only the rows on screen are made,
/// so a base of thousands of notes opens as fast as a short one. Grouped
/// when the view has a "group by" field, each group under its header.
struct TableLayout: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let node: SidebarNode
    let view: ViewConfig
    let config: BaseConfig?
    let items: [BaseItem]

    // Rows and columns grow with the text size picked in iOS, up to
    // `Theme.cardTypeLimit`, where the base's screen stops the text.
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 46
    @ScaledMetric(relativeTo: .subheadline) private var titleWidth: CGFloat = 160
    @ScaledMetric(relativeTo: .caption) private var headerHeight: CGFloat = 36
    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1

    var body: some View {
        let fields = ShownFields.fields(for: view, config: config)
        // Wide enough for a title, narrow enough to leave the other
        // columns in sight.
        let titleColumn = min(titleWidth, 240)
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                row(width: titleColumn) {
                    header(String(localized: "Title"), width: titleColumn)
                } cells: {
                    ForEach(fields) { field in
                        header(field.name, width: Self.width(of: field) * scale)
                    }
                }
                if let groupBy = view.groupBy {
                    ForEach(model.groups(of: node, view: view, by: groupBy, includeEmptyOptions: false)) { group in
                        row(width: titleColumn) {
                            GroupHeader(value: group.value, field: ViewEngine.field(groupBy, in: config), count: group.items.count)
                                .padding(.leading, Theme.margin - 6)
                                .frame(height: headerHeight)
                        } cells: {
                            ForEach(fields) { field in
                                Color.clear.frame(width: Self.width(of: field) * scale, height: headerHeight)
                            }
                        }
                        rows(group.items, fields: fields, titleColumn: titleColumn)
                    }
                } else {
                    rows(items, fields: fields, titleColumn: titleColumn)
                }
                if view.showsTotals == true {
                    row(width: titleColumn) {
                        totalCell(ColumnTotal.count(items.count), width: titleColumn, weight: .medium)
                    } cells: {
                        ForEach(fields) { field in
                            totalCell(ColumnTotal.text(of: items, field: field), width: Self.width(of: field) * scale)
                        }
                    }
                }
            }
            .padding(.bottom, 12)
            .background(DirectionalLock())
        }
        .scrollIndicators(.hidden, axes: .horizontal)
    }

    private func rows(_ items: [BaseItem], fields: [FieldDefinition], titleColumn: CGFloat) -> some View {
        ForEach(items) { item in
            row(width: titleColumn) {
                titleCell(item, width: titleColumn)
            } cells: {
                ForEach(fields) { field in
                    cell(item, field)
                }
            }
        }
    }

    /// A line of the table: its title cell, then the cells.
    private func row(
        width: CGFloat, @ViewBuilder title: () -> some View, @ViewBuilder cells: () -> some View
    ) -> some View {
        HStack(spacing: 0) {
            title()
                .frame(width: width, alignment: .leading)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(Theme.border).frame(width: Theme.hairline)
                }
            HStack(spacing: 0) {
                cells()
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.hairline) }
        }
    }

    private func titleCell(_ item: BaseItem, width: CGFloat) -> some View {
        HStack(spacing: 5) {
            Text(item.title)
                .font(.subheadline.weight(.medium))
                .nameLines()
            KindMark(item: item)
            if model.isPending(item) {
                Image(systemName: "icloud.and.arrow.down")
                    .font(.caption2)
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(.horizontal, 12)
        .frame(width: width, height: rowHeight, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.hairline) }
        .contentShape(.rect)
        .onTapGesture { router.open(.note(item.id)) }
        .contextMenu { ItemActionButtons(item: item) }
    }

    private func totalCell(_ text: String?, width: CGFloat, weight: Font.Weight = .regular) -> some View {
        Text(text ?? "")
            .font(.footnote.weight(weight).monospacedDigit())
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(width: width, height: headerHeight, alignment: .leading)
    }

    private func header(_ title: String, width: CGFloat) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(width: width, height: headerHeight, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.hairline) }
    }

    @ViewBuilder
    private func cell(_ item: BaseItem, _ field: FieldDefinition) -> some View {
        let width = Self.width(of: field) * scale
        Group {
            switch field.id {
            case "modified":
                Text(item.modified.listLabel)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .onTapGesture { router.open(.note(item.id)) }
            case "created":
                Text(item.created.shortLabel)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .onTapGesture { router.open(.note(item.id)) }
            default:
                if field.type == .checkbox {
                    let checked = ViewEngine.value(of: item, field: field.id)?.boolValue == true
                    Button {
                        Task { await model.setValue(.bool(!checked), field: field.id, for: item) }
                    } label: {
                        CheckBox(isOn: checked)
                            .frame(width: 44, height: rowHeight, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(item.kind == .locked)
                    .accessibilityLabel(field.name)
                    .accessibilityValue(Text(verbatim: checked ? String(localized: "Checked") : String(localized: "Unchecked")))
                } else if !ViewEngine.isBuiltIn(field.id), item.kind == .note {
                    // Edited in the cell itself, as in a note's
                    // properties: a menu for a Select, stars, a date, or
                    // the text to type.
                    FieldEditor(field: field, value: ViewEngine.value(of: item, field: field.id)) { value in
                        Task { await model.setValue(value, field: field.id, for: item) }
                    }
                    .environment(\.imageFieldBase, item.isLocked || item.isInLockedBase ? nil : item.url.deletingLastPathComponent())
                    .accessibilityLabel(field.name)
                } else {
                    FieldValueView(item: item, field: field)
                        .contentShape(.rect)
                        .onTapGesture { router.open(.note(item.id)) }
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(width: width, height: rowHeight, alignment: .leading)
        .clipped()
    }

    static func width(of field: FieldDefinition) -> CGFloat {
        switch field.type {
        case .checkbox: 84
        case .number: 100
        case .rating: 116
        case .date: 140
        case .select: 140
        case .multiSelect: 200
        case .text, .url, .image, .link: 170
        }
    }
}

/// Makes the scroll view it sits in scroll one way at a time, across or
/// down, as the board does: SwiftUI has no setting for it, and UIKit's
/// own directional lock still lets a slanted drag go both ways. Each drag
/// picks its way from where the finger first goes, and the table keeps to
/// it until the drag and its glide end.
private struct DirectionalLock: UIViewRepresentable {
    func makeUIView(context: Context) -> LockView { LockView() }
    func updateUIView(_ view: LockView, context: Context) {}

    final class LockView: UIView {
        private enum Axis { case across, down }
        private weak var scroll: UIScrollView?
        private var observation: NSKeyValueObservation?
        private var axis: Axis?
        /// Where the scroll view was when the drag began.
        private var start = CGPoint.zero

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var view = superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            guard let found = view as? UIScrollView, found !== scroll else { return }
            scroll?.panGestureRecognizer.removeTarget(self, action: #selector(panned(_:)))
            scroll = found
            found.isDirectionalLockEnabled = true
            found.panGestureRecognizer.addTarget(self, action: #selector(panned(_:)))
            observation = found.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
                MainActor.assumeIsolated { self?.hold(scroll) }
            }
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            guard let scroll, pan.state == .began else { return }
            start = scroll.contentOffset
            let velocity = pan.velocity(in: scroll)
            let moved = pan.translation(in: scroll)
            let dx = abs(velocity.x) + abs(moved.x)
            let dy = abs(velocity.y) + abs(moved.y)
            // Only one way to go: no need to choose.
            let wide = scroll.contentSize.width > scroll.bounds.width
            let tall = scroll.contentSize.height + scroll.adjustedContentInset.top + scroll.adjustedContentInset.bottom
                > scroll.bounds.height
            axis = !wide ? .down : !tall ? .across : dx > dy ? .across : .down
        }

        /// Puts back the way the drag does not go.
        private func hold(_ scroll: UIScrollView) {
            guard let axis else { return }
            guard scroll.isTracking || scroll.isDragging || scroll.isDecelerating else {
                self.axis = nil
                return
            }
            var offset = scroll.contentOffset
            switch axis {
            case .across: offset.y = start.y
            case .down: offset.x = start.x
            }
            if offset != scroll.contentOffset { scroll.contentOffset = offset }
        }
    }
}

// MARK: Cards

/// Two columns of cards unless Options says otherwise, one at the
/// largest text sizes.
struct CardsLayout: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let node: SidebarNode
    let view: ViewConfig
    let config: BaseConfig?
    let items: [BaseItem]

    var body: some View {
        let fields = ShownFields.fields(for: view, config: config)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                WebCoversHint(node: node, view: view, items: items)
                if let groupBy = view.groupBy {
                    ForEach(model.groups(of: node, view: view, by: groupBy, includeEmptyOptions: false)) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            GroupHeader(value: group.value, field: ViewEngine.field(groupBy, in: config), count: group.items.count)
                            grid(group.items, fields: fields)
                        }
                    }
                } else {
                    grid(items, fields: fields)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.vertical, 10)
        }
    }

    private func grid(_ items: [BaseItem], fields: [FieldDefinition]) -> some View {
        let columns = typeSize.isAccessibilitySize ? 1 : model.cardsPerRow(view.id, in: node)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: columns),
                         alignment: .leading, spacing: 12) {
            ForEach(items) { item in
                Button {
                    router.open(.note(item.id))
                } label: {
                    ItemCard(item: item, fields: fields, node: node, view: view, isUniform: true)
                }
                .buttonStyle(.pressable)
                .contextMenu { ItemActionButtons(item: item) }
            }
        }
    }
}

/// "Web images are off", with a way to turn them on, above cards whose
/// covers are on the web while this iPhone does not load them: otherwise
/// the covers stay empty with nothing to say why. Off by default, as a
/// note from someone else could see when it is opened.
private struct WebCoversHint: View {
    @Environment(MobileModel.self) private var model
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    let node: SidebarNode
    let view: ViewConfig
    let items: [BaseItem]

    var body: some View {
        if !loadsWebImages, hasWebCovers {
            HStack(spacing: 8) {
                Image(systemName: "photo")
                    .font(.caption.weight(.medium))
                Text("Web images are off.")
                    .font(.caption.weight(.medium))
                Spacer(minLength: 4)
                Button("Turn On") { loadsWebImages = true }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 12)
            .frame(minHeight: Theme.pillHeight)
            .background(Theme.fill, in: .capsule)
        }
    }

    /// Whether the first cards' covers are web addresses.
    private var hasWebCovers: Bool {
        guard let field = view.cover else { return false }
        return items.prefix(24).contains { item in
            CoverSource.url(for: item, field: field, base: node.url, model: model).map { !$0.isFileURL } ?? false
        }
    }
}

/// A note as a card, as on the Mac: a soft gray surface without border or
/// shadow, a cover at the top, rounded and set inside the card's edge,
/// the title on up to two lines, the start of its text on up to three
/// when there is no cover, then the fields that have a value, in the
/// view's style. Compact cards, on the board, have a smaller margin and
/// no text. Uniform cards, in the Cards view, take the height of the
/// line's tallest card, and keep the room of a cover they lack, empty.
struct ItemCard: View {
    @Environment(MobileModel.self) private var model
    let item: BaseItem
    let fields: [FieldDefinition]
    let node: SidebarNode
    let view: ViewConfig
    var compact = false
    var isUniform = false

    var body: some View {
        let cover = CoverSource.url(for: item, field: view.cover, base: node.url, model: model)
        let keepsEmptyCover = cover == nil && isUniform && view.cover != nil
        let keepsCover = cover != nil || keepsEmptyCover
        let inset: CGFloat = compact ? 7 : 8
        let coverRadius = Theme.coverRadius
        VStack(alignment: .leading, spacing: 0) {
            if let cover {
                CardCover(url: cover, aspect: view.coverAspect, isWhole: view.coverFormat == .original)
                    .clipShape(.rect(cornerRadius: coverRadius, style: .continuous))
                    .padding([.horizontal, .top], inset)
            } else if keepsEmptyCover {
                Theme.fill
                    .aspectRatio(1 / view.coverAspect, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .clipShape(.rect(cornerRadius: coverRadius, style: .continuous))
                    .padding([.horizontal, .top], inset)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(item.kind == .locked ? Theme.secondaryText : Color.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    KindMark(item: item)
                    Spacer(minLength: 0)
                    if model.isPending(item) {
                        Image(systemName: "icloud.and.arrow.down")
                            .font(.caption2)
                            .foregroundStyle(Theme.tertiaryText)
                    }
                }
                if view.isContentShown && !keepsCover && !item.excerpt.isEmpty {
                    Text(item.excerpt)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(4)
                        .lineSpacing(3)
                }
                let present = CardFields.present(item, fields)
                if !present.isEmpty {
                    CardFields(item: item, fields: present, style: view.shownFieldStyle)
                }
            }
            .padding(.horizontal, compact ? 11 : 14)
            .padding(.vertical, compact ? 9 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: isUniform ? .infinity : nil, alignment: .top)
        .background(Theme.card)
        .clipShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
        .lifted()
        .contentShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

// MARK: Kanban

/// One column per option of the view's Select field, scrolling sideways.
/// Each column is headed by its option in its chip, the count and a +
/// that adds a note there; the field's name in a card's menu changes its
/// column, as dragging the card to another does.
struct KanbanLayout: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let node: SidebarNode
    let view: ViewConfig
    let config: BaseConfig?
    let items: [BaseItem]
    /// Opens Options on the base's fields, where a Select field is made.
    var editFields: () -> Void = {}

    private var groupField: FieldDefinition? {
        let selects = (config?.fields ?? []).filter { $0.type == .select }
        if let id = view.groupBy, let field = selects.first(where: { $0.id == id }) { return field }
        return selects.first
    }

    var body: some View {
        if let field = groupField {
            let fields = ShownFields.fields(for: view, config: config)
            let groups = model.groups(of: node, view: view, by: field.id)
                .filter { $0.value != nil || !$0.items.isEmpty }
            // UIKit's own scroll views, which give a drag to the board or
            // to a column by its direction, never to both.
            KanbanBoard(columns: groups.map { group in
                KanbanBoard.Column(
                    id: group.id,
                    header: AnyView(header(group, field: field)
                        .environment(model).environment(\.fieldSupport, FieldSupport(model)).environment(router)),
                    items: group.items,
                    look: AnyHashable([AnyHashable(field), AnyHashable(fields), AnyHashable(view), AnyHashable(node.url)]),
                    card: { item in
                        AnyView(card(item, field: field, fields: fields)
                            .environment(model).environment(\.fieldSupport, FieldSupport(model)).environment(router))
                    },
                    drop: { drop($0, on: group, field: field) })
            }, perScreen: model.columnsPerScreen(view.id, in: node))
            .padding(.top, 4)
        } else {
            // As on the Mac: the same line, and the button that leads there.
            EmptyState(
                systemImage: "rectangle.split.3x1",
                message: String(localized: "A board needs a Select field."),
                actionTitle: String(localized: "Edit Fields…"), action: editFields)
        }
    }

    /// Notes dropped on a column, or on one of its cards, take its option.
    private func drop(_ ids: [String], on group: ItemGroup, field: FieldDefinition) {
        let moved = items.filter { ids.contains($0.id) && $0.kind != .locked }
        let value: PropertyValue? = group.value.map { .text($0) }
        let changed = moved.filter { ViewEngine.value(of: $0, field: field.id)?.textValue != group.value }
        Task {
            for item in changed { await model.setValue(value, field: field.id, for: item) }
        }
    }

    /// A card of a column, which the board's column lists. Held, it shows
    /// its menu; dragged, it moves to another column, as on the Mac.
    private func card(_ item: BaseItem, field: FieldDefinition, fields: [FieldDefinition]) -> some View {
        Button {
            router.open(.note(item.id))
        } label: {
            ItemCard(item: item, fields: fields, node: node, view: view, compact: true)
        }
        .buttonStyle(.plain)
        .draggable(item.id) {
            ItemCard(item: item, fields: [], node: node, view: view, compact: true)
                .frame(width: 220)
                .environment(model)
        }
        .contextMenu {
            if item.kind != .locked {
                // Named and drawn as the field the board is split by, its
                // column checked.
                Picker(selection: Binding(
                    get: { ViewEngine.value(of: item, field: field.id)?.textValue ?? "" },
                    set: { option in
                        Task { await model.setValue(option.isEmpty ? nil : .text(option), field: field.id, for: item) }
                    })
                ) {
                    ForEach(field.options ?? [], id: \.self) { option in
                        Text(option).tag(option)
                    }
                    Text("No \(field.name)").tag("")
                } label: {
                    Label(field.name, systemImage: field.type.symbol)
                }
                .pickerStyle(.menu)
            }
            ItemActionButtons(item: item)
        }
    }

    private func header(_ group: ItemGroup, field: FieldDefinition) -> some View {
        HStack(spacing: 8) {
            if let value = group.value {
                TagChip(tag: value, color: model.tagColor(value))
            } else {
                Text("No \(field.name)")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.secondaryText)
            }
            Text("\(group.items.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.tertiaryText)
            Spacer(minLength: 0)
            Button {
                Task { await newNote(value: group.value, field: field) }
            } label: {
                Image(systemName: "plus")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 30, height: 26)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New Note")
        }
        .frame(minHeight: 28)
        .padding(.leading, 2)
    }

    /// A new note in a column, with the column's option, opened at once.
    private func newNote(value: String?, field: FieldDefinition) async {
        var properties = ViewEngine.newItemProperties(for: view, config: config).filter { $0.key != field.id }
        if let value { properties.append(Property(key: field.id, value: .text(value))) }
        let title = (config ?? BaseConfig()).newNoteTitle()
        if let path = await model.createNote(in: node, title: title, properties: properties) {
            router.open(.note(path))
        }
    }
}

// MARK: Checklist

/// The List view: one line per note, without a background, as on the
/// Mac. With a checkbox field, each line starts with a round box; checked
/// notes go last, or away when the view hides them. Grouped when the view
/// has a "group by" field.
struct ChecklistLayout: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let node: SidebarNode
    let view: ViewConfig
    let config: BaseConfig?
    let items: [BaseItem]

    /// The checkbox field each line starts with; nil for none.
    private var checkField: String? {
        view.layout == .checklist ? view.checkField(in: config) : nil
    }

    private func isChecked(_ item: BaseItem) -> Bool {
        guard let checkField else { return false }
        return ViewEngine.value(of: item, field: checkField)?.boolValue == true
    }

    /// Unchecked first, then checked unless the view hides them.
    private func ordered(_ items: [BaseItem]) -> [BaseItem] {
        let open = items.filter { !isChecked($0) }
        return view.hideChecked == true ? open : open + items.filter(isChecked)
    }

    var body: some View {
        let ordered = ordered(items)
        List {
            if let groupBy = view.groupBy {
                ForEach(model.groups(of: node, view: view, by: groupBy, includeEmptyOptions: false)) { group in
                    let shown = self.ordered(group.items)
                    if !shown.isEmpty {
                        Section {
                            rows(shown)
                        } header: {
                            GroupHeader(value: group.value, field: ViewEngine.field(groupBy, in: config), count: shown.count)
                        }
                    }
                }
            } else {
                rows(ordered)
            }
            // Every item checked and hidden. A base without notes shows
            // the empty state instead (see BaseViewContent).
            if ordered.isEmpty, !items.isEmpty {
                Text(verbatim: String(localized: "All done."))
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.vertical, 6, for: .scrollContent)
    }

    private func rows(_ items: [BaseItem]) -> some View {
        let fields = ShownFields.fields(for: view, config: config)
        return ForEach(items) { item in
            row(item, fields: fields)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: Theme.margin, bottom: 0, trailing: Theme.margin))
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    ItemActionButtons(item: item, isSwipe: true)
                }
        }
    }

    private func row(_ item: BaseItem, fields: [FieldDefinition]) -> some View {
        let checked = isChecked(item)
        return HStack(spacing: 12) {
            if let checkField {
                Button {
                    Task { await model.setValue(.bool(!checked), field: checkField, for: item) }
                } label: {
                    if checked {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Theme.onAccent, Theme.accent)
                            .contentTransition(.symbolEffect(.replace))
                    } else {
                        Image(systemName: "circle")
                            .font(.title3)
                            .foregroundStyle(Theme.tertiaryText)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .buttonStyle(.plain)
                .disabled(item.kind == .locked)
                .accessibilityLabel(Text(verbatim: checked ? String(localized: "Uncheck") : String(localized: "Check")))
            }

            Button {
                router.open(.note(item.id))
            } label: {
                HStack(spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(item.title)
                            .font(.callout)
                            .strikethrough(checked)
                            .foregroundStyle(checked ? Theme.secondaryText : Color.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        // A note locked on its own carries its padlock, as
                        // in the Table and on cards.
                        if item.isLocked { KindMark(item: item) }
                    }
                    Spacer(minLength: 0)
                    let present = CardFields.present(item, fields, showsUnsetCheckboxes: true)
                    if !present.isEmpty {
                        CardFields(item: item, fields: present, style: .compact, singleLine: true)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .frame(minHeight: Theme.buttonSize)
    }
}
