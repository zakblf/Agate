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
                case .rating:
                    StarsView(value: PropertyValue.stars(Double(value)), max: field.starCount, size: 14)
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

/// How a table is drawn: in a frame, with its lines, or its values alone on
/// the page. Both are in the app only while one is being chosen.
enum TableStyle: String, CaseIterable {
    case framed, open

    static let key = "tableStyle"
}

/// Rows and columns, the titles staying in place as the others slide, one
/// way at a time as on the board: across or down, never on a slant. Only the rows on screen are made,
/// so a base of thousands of notes opens as fast as a short one. Grouped
/// when the view has a "group by" field, each group under its header.
struct TableLayout: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    /// Nil in Recent, whose notes are from every base.
    let node: SidebarNode?
    let view: ViewConfig
    let config: BaseConfig?
    let items: [BaseItem]
    /// Each note's base, in a column after its title, in Recent.
    var source: ((BaseItem) -> NoteSource?)?

    @AppStorage(TableStyle.key) private var style = TableStyle.framed
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    /// The width the table shows in, less than its columns'.
    @State private var viewport: CGFloat = 0

    // Rows and columns grow with the text size picked in iOS, up to
    // `Theme.cardTypeLimit`, where the base's screen stops the text.
    @ScaledMetric(relativeTo: .caption) private var headerHeight: CGFloat = 36
    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1

    private var isFramed: Bool { style == .framed }
    private var rowHeight: CGFloat { (isFramed ? 46 : 50) * scale }
    /// Wide enough for a title, narrow enough to leave the other columns in
    /// sight.
    private var titleColumn: CGFloat { min((isFramed ? 172 : 182) * scale, 240) }
    /// Before a title: the page's margin when nothing frames the table.
    private var titleInset: CGFloat { isFramed ? 12 : Theme.margin }

    /// The field whose picture is beside the title, as in a List.
    private var pictureField: String? { view.cover ?? config?.fields.first { $0.type == .image }?.id }

    var body: some View {
        let fields = ShownFields.fields(for: view, config: config).filter { $0.id != pictureField }
        let columns = fields.reduce(source == nil ? 0 : Self.baseWidth) { $0 + Self.width(of: $1) } * scale
        let width = max(titleColumn + columns, viewport)
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                headerRow(fields: fields, width: width)
                if let node, let groupBy = view.groupBy {
                    ForEach(model.groups(of: node, view: view, by: groupBy, includeEmptyOptions: false)) { group in
                        row(width: width) {
                            GroupHeader(value: group.value, field: ViewEngine.field(groupBy, in: config), count: group.items.count)
                                .padding(.leading, titleInset - 6)
                                .frame(height: headerHeight)
                                .padding(.top, isFramed ? 0 : 12)
                        } cells: {
                            EmptyView()
                        }
                        rows(group.items, fields: fields, width: width)
                    }
                } else {
                    rows(items, fields: fields, width: width)
                }
                if view.showsTotals == true {
                    row(width: width) {
                        totalCell(ColumnTotal.count(items.count), width: titleColumn, inset: titleInset, weight: .medium)
                    } cells: {
                        if source != nil { Color.clear.frame(width: Self.baseWidth * scale, height: headerHeight) }
                        ForEach(fields) { field in
                            totalCell(ColumnTotal.text(of: items, field: field), width: Self.width(of: field) * scale)
                        }
                    }
                }
            }
            .overlay(alignment: .topLeading) { titleEdge }
            .overlay(alignment: .topLeading) { if isFramed { outline } }
            .padding(.bottom, 12)
            .background(DirectionalLock())
        }
        .defaultScrollAnchor(.topLeading, for: .alignment)
        .scrollIndicators(.hidden, axes: .horizontal)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewport = $0 }
        // The columns slide inside the frame, which stays.
        .padding(.horizontal, isFramed ? Theme.margin : 0)
        .safeAreaInset(edge: .bottom) { stylePicker }
    }

    /// Goes from a style to the other, while one is being chosen.
    private var stylePicker: some View {
        Picker(String("Style"), selection: $style) {
            Text(verbatim: "A").tag(TableStyle.framed)
            Text(verbatim: "B").tag(TableStyle.open)
        }
        .pickerStyle(.segmented)
        .frame(width: 140)
        .padding(6)
        .glassEffect(.regular, in: .capsule)
        .padding(.bottom, 76)
    }

    /// The line after the titles: always there in a frame, else only once
    /// columns have slid under them.
    private var titleEdge: some View {
        let isFramed = isFramed
        return Rectangle().fill(Theme.border)
            .frame(width: Theme.lineWidth)
            .padding(.leading, titleColumn - Theme.lineWidth)
            .visualEffect { content, proxy in
                let slid = -proxy.frame(in: .scrollView(axis: .horizontal)).minX
                return content.offset(x: slid).opacity(isFramed ? 1 : min(1, max(0, slid / 12)))
            }
            .allowsHitTesting(false)
    }

    /// The table's outline, a card's, around what shows of it.
    private var outline: some View {
        RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
            .strokeBorder(Theme.border, lineWidth: Theme.lineWidth)
            .frame(width: viewport)
            .keptInPlace()
            .allowsHitTesting(false)
    }

    private func headerRow(fields: [FieldDefinition], width: CGFloat) -> some View {
        row(width: width, isHeader: true) {
            header(String(localized: "Title"), width: titleColumn, inset: titleInset)
        } cells: {
            if source != nil {
                header(String(localized: "Base"), symbol: "cylinder.split.1x2", width: Self.baseWidth * scale)
            }
            ForEach(fields) { field in
                header(field.name, symbol: field.type.symbol, width: Self.width(of: field) * scale)
            }
        }
        .background(alignment: .leading) {
            if isFramed {
                UnevenRoundedRectangle(
                    topLeadingRadius: Theme.cardRadius, topTrailingRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.card)
                    .frame(width: viewport)
                    .keptInPlace()
            }
        }
    }

    private func rows(_ items: [BaseItem], fields: [FieldDefinition], width: CGFloat) -> some View {
        ForEach(items) { item in
            row(width: width) {
                titleCell(item, width: titleColumn)
            } cells: {
                if let source {
                    Group {
                        if let source = source(item) { SourceLine(source: source).font(.footnote) } else { Color.clear }
                    }
                    .padding(.horizontal, 12)
                    .frame(width: Self.baseWidth * scale, height: rowHeight, alignment: .leading)
                    .contentShape(.rect)
                    .onTapGesture { router.open(.note(item.id)) }
                }
                ForEach(fields) { field in
                    cell(item, field)
                }
            }
        }
    }

    /// A line of the table: its title cell, which stays in place over the
    /// others, then the cells.
    private func row(
        width: CGFloat, isHeader: Bool = false, @ViewBuilder title: () -> some View, @ViewBuilder cells: () -> some View
    ) -> some View {
        HStack(spacing: 0) {
            title()
                .frame(width: titleColumn, alignment: .leading)
                .background { titleGround(isHeader: isHeader) }
                .keptInPlace()
                .zIndex(1)
            cells()
        }
        .frame(width: width, alignment: .leading)
        .overlay(alignment: .top) {
            if isFramed, !isHeader { Rectangle().fill(Theme.border).frame(height: Theme.lineWidth) }
        }
    }

    /// What hides the columns that slide under a title.
    private func titleGround(isHeader: Bool) -> some View {
        let radius = isFramed && isHeader ? Theme.cardRadius : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, style: .continuous)
        return shape.fill(Theme.page)
            .overlay { if isFramed, isHeader { shape.fill(Theme.card) } }
    }

    /// The note's picture; none while it is on the web and web images are
    /// off.
    private func picture(of item: BaseItem) -> URL? {
        guard let node else { return model.recentCover(item, loadsWeb: loadsWebImages) }
        guard let pictureField,
              let url = CoverSource.url(for: item, field: pictureField, base: node.url, model: model)
        else { return nil }
        return url.isFileURL || loadsWebImages ? url : nil
    }

    private func titleCell(_ item: BaseItem, width: CGFloat) -> some View {
        let picture = picture(of: item)
        let side: CGFloat = (isFramed ? 28 : 36) * scale
        return HStack(spacing: 5) {
            if let picture {
                RowPicture(url: picture, size: CGSize(width: side, height: side), radius: Theme.smallRadius)
                    .id(picture)
                    .padding(.trailing, 4)
            }
            Text(item.title)
                .font(.subheadline.weight(.semibold))
                .nameLines()
            KindMark(item: item)
            if model.isPending(item) {
                Image(systemName: "icloud.and.arrow.down")
                    .font(.caption2)
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(.leading, titleInset)
        .padding(.trailing, 10)
        .frame(width: width, height: rowHeight, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture { router.open(.note(item.id)) }
        .contextMenu { ItemActionButtons(item: item) }
    }

    private func totalCell(
        _ text: String?, width: CGFloat, inset: CGFloat = 12, weight: Font.Weight = .regular
    ) -> some View {
        Text(text ?? "")
            .font(.footnote.weight(weight).monospacedDigit())
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(1)
            .padding(.leading, inset)
            .padding(.trailing, 12)
            .frame(width: width, height: headerHeight, alignment: .leading)
    }

    private func header(_ title: String, symbol: String? = nil, width: CGFloat, inset: CGFloat = 12) -> some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.caption2.weight(.semibold)).accessibilityHidden(true) }
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(Theme.secondaryText)
        .padding(.leading, inset)
        .padding(.trailing, 12)
        .frame(width: width, height: headerHeight, alignment: .leading)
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
                let value = ViewEngine.value(of: item, field: field.id)
                if field.type == .checkbox, value?.isNested != true {
                    let checked = value?.boolValue == true
                    Button {
                        Task { await model.setValue(.bool(!checked), field: field.id, for: item) }
                    } label: {
                        CheckBox(isOn: checked)
                            .frame(width: 44, height: rowHeight, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!item.takesValues)
                    .accessibilityLabel(field.name)
                    .accessibilityValue(Text(verbatim: checked ? String(localized: "Checked") : String(localized: "Unchecked")))
                } else if !ViewEngine.isBuiltIn(field.id), item.takesValues {
                    // Edited in the cell itself, as in a note's
                    // properties: a menu for a Select, stars, a date, or
                    // the text to type.
                    FieldEditor(field: field, value: value) { value in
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

    private static let baseWidth: CGFloat = 150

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

private extension View {
    /// Stays where it is in the table as its columns slide.
    func keptInPlace() -> some View {
        visualEffect { content, proxy in
            content.offset(x: -proxy.frame(in: .scrollView(axis: .horizontal)).minX)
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
    let node: SidebarNode
    let view: ViewConfig
    let config: BaseConfig?
    let items: [BaseItem]

    var body: some View {
        let fields = ShownFields.fields(for: view, config: config)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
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
        CardGrid(items: items, columns: model.cardsPerRow(view.id, in: node)) { item in
            ItemCard(
                item: item, fields: fields,
                cover: CoverSource.url(for: item, field: view.cover, base: node.url, model: model),
                view: view, isUniform: true)
        }
    }
}

/// Notes as cards side by side, a tap opening one: one to a row at the
/// largest text sizes.
struct CardGrid<Card: View>: View {
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let items: [BaseItem]
    let columns: Int
    @ViewBuilder let card: (BaseItem) -> Card

    var body: some View {
        let column = GridItem(.flexible(), spacing: 12, alignment: .top)
        LazyVGrid(
            columns: Array(repeating: column, count: typeSize.isAccessibilitySize ? 1 : columns),
            alignment: .leading, spacing: 12
        ) {
            ForEach(items) { item in
                Button {
                    router.open(.note(item.id))
                } label: {
                    card(item)
                }
                .buttonStyle(.pressable)
                .contextMenu { ItemActionButtons(item: item) }
            }
        }
    }
}

/// A note as a card: the page's own color inside a thin line, without
/// shadow, a cover at the top, rounded and set inside the card's edge,
/// the title on up to two lines, the start of its text on up to four
/// when there is no cover, then the fields that have a value, in the
/// view's style. Compact cards, on the board, have a smaller margin.
/// Uniform cards, in the Cards view, take the height of the line's
/// tallest card. A note without a cover starts with its title.
struct ItemCard: View {
    @Environment(MobileModel.self) private var model
    let item: BaseItem
    let fields: [FieldDefinition]
    let cover: URL?
    let view: ViewConfig
    /// Its base and its date, in Recent.
    var source: NoteSource?
    var compact = false
    var isUniform = false

    var body: some View {
        let inset: CGFloat = compact ? 7 : 8
        VStack(alignment: .leading, spacing: 0) {
            if let cover {
                CardCover(url: cover, aspect: view.coverAspect, isWhole: view.coverFormat == .original)
                    .coverShape(cover)
                    .padding([.horizontal, .top], inset)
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
                if view.isContentShown && cover == nil && !item.excerpt.isEmpty {
                    Text(item.excerpt)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(4)
                        .lineSpacing(3)
                }
                if let source { SourceLine(source: source).font(.caption) }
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
        .cardOutline()
    }
}

extension View {
    /// A cover's rounded corners inside a card, and, for a PDF, whose paper
    /// is as white as the page, its edge.
    func coverShape(_ url: URL) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.coverRadius, style: .continuous)
        return clipShape(shape)
            .overlay { if PDFCover.isPDF(url) { shape.strokeBorder(Theme.border, lineWidth: Theme.lineWidth) } }
    }

    /// What a note's card is drawn on: the page's own color inside a thin
    /// line.
    func cardOutline() -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return background(Theme.page)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Theme.border, lineWidth: Theme.lineWidth) }
            .contentShape(shape)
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
        let moved = items.filter { ids.contains($0.id) && $0.takesValues }
        let value: PropertyValue? = group.value.map { .text($0) }
        let changed = moved.filter { ViewEngine.value(of: $0, field: field.id)?.textValue != group.value }
        Task {
            for item in changed { await model.setValue(value, field: field.id, for: item) }
        }
    }

    /// A card of a column, which the board's column lists. Held, it shows
    /// its menu; dragged, it moves to another column, as on the Mac.
    private func card(_ item: BaseItem, field: FieldDefinition, fields: [FieldDefinition]) -> some View {
        let cover = CoverSource.url(for: item, field: view.cover, base: node.url, model: model)
        return Button {
            router.open(.note(item.id))
        } label: {
            ItemCard(item: item, fields: fields, cover: cover, view: view, compact: true)
        }
        .buttonStyle(.plain)
        .draggable(item.id) {
            ItemCard(item: item, fields: [], cover: cover, view: view, compact: true)
                .frame(width: 220)
                .environment(model)
        }
        .contextMenu {
            if item.takesValues {
                // Named and drawn as the field the board is split by, its column
                // checked. Its own menu around the picker: a picker in the
                // menu style has every choice disabled here.
                Menu(field.name, systemImage: field.type.symbol) {
                    Picker(field.name, selection: Binding(
                        get: { ViewEngine.value(of: item, field: field.id)?.textValue ?? "" },
                        set: { option in
                            Task { await model.setValue(option.isEmpty ? nil : .text(option), field: field.id, for: item) }
                        })
                    ) {
                        ForEach(field.options ?? [], id: \.self) { option in
                            Text(option).tag(option)
                        }
                        Text("No \(field.name)").tag("")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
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
