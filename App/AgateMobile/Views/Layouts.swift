import SwiftUI
import VaultKit

// MARK: Groups

/// The title of a group, as the Mac's: the value as its field shows it, and
/// the item count. An option, held, gets another color.
struct GroupHeader: View {
    @Environment(MobileModel.self) private var model
    let value: String?
    let field: FieldDefinition
    let count: Int

    var body: some View {
        if let value, field.type.hasOptions {
            title.contextMenu {
                Menu("Color", systemImage: "paintpalette") { ColorChoices(option: value) }
            }
        } else {
            title
        }
    }

    private var title: some View {
        HStack(spacing: 8) {
            if let value {
                switch field.type {
                case .select, .multiSelect:
                    TagChip(tag: value, color: model.tagColor(value))
                case .checkbox:
                    HStack(spacing: 6) {
                        CheckBox(isOn: value == "true")
                        Text(value == "true" ? "Checked" : "Unchecked")
                            .font(.subheadline.weight(.semibold))
                    }
                case .rating:
                    StarsView(value: PropertyValue.stars(Double(value)), max: field.starCount, size: 11)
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
    }
}

// MARK: Table

/// Rows and columns, the title column scrolling with the others, one way at
/// a time as on the board: across or down, never on a slant. Only the rows
/// on screen are made, so a base of thousands of notes opens as fast as a
/// short one. Grouped when the view has a "group by" field, each group under
/// its header.
struct TableLayout: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    /// Nil in Recent, whose notes are from every base.
    let node: SidebarNode?
    let view: ViewConfig
    let config: BaseConfig?
    let items: [BaseItem]
    /// In Recent, the notes by day, and whether their pictures show.
    var days: [DaySection<BaseItem>] = []
    var showsCover = true
    /// Each note's base, in a column after its title, in Recent.
    var source: ((BaseItem) -> NoteSource?)?
    /// What pulling the rows down does. Given here, never set on the table
    /// with `refreshable`: the columns' scroll view would take it, and with
    /// it every drag down at the top of the rows.
    let refresh: @MainActor @Sendable () async -> Void

    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    @State private var slide = TableSlide()

    // Rows and columns grow with the text size picked in iOS, up to
    // `Theme.cardTypeLimit`, where the base's screen stops the text.
    @ScaledMetric(relativeTo: .caption) private var headerHeight: CGFloat = 36
    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1

    private var rowHeight: CGFloat { 50 * scale }
    /// Wide enough for a title, narrow enough to leave the other columns in
    /// sight.
    private var titleColumn: CGFloat { min(182 * scale, 240) }

    var body: some View {
        GeometryReader { proxy in table(in: proxy) }
    }

    private func table(in proxy: GeometryProxy) -> some View {
        let viewport = proxy.size.width
        let fields = ShownFields.fields(for: view, config: config)
        let columns = fields.reduce(source == nil ? 0 : Self.baseWidth) { $0 + Self.width(of: $1) } * scale
        let picture = view.coverField(in: config)
        // A table of few columns fills the page.
        let width = max(titleColumn + columns, viewport)
        // One scroll view for each way, as a page of the App Store with its
        // rows: the system gives each drag to one of them. In a single one
        // going both ways, a slanted drag slid the columns, and one it held
        // back seemed not to answer. The one that goes down is inside, for
        // its rows to be made as they come.
        return ScrollView(.horizontal) {
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    headerRow(fields: fields, width: width)
                    if let node, let groupBy = view.groupBy {
                        ForEach(model.groups(of: node, view: view, by: groupBy, includeEmptyOptions: false)) { group in
                            row(width: width) {
                                GroupHeader(value: group.value, field: ViewEngine.field(groupBy, in: config), count: group.items.count)
                                    .padding(.leading, Theme.margin)
                                    .frame(height: headerHeight)
                                    .padding(.top, 12)
                            } cells: {
                                EmptyView()
                            }
                            rows(group.items, fields: fields, picture: picture, width: width)
                        }
                    } else if node == nil {
                        ForEach(days) { day in
                            if !day.title.isEmpty {
                                SectionTitle(day.title)
                                    .padding(.leading, Theme.margin)
                                    .frame(height: headerHeight)
                                    .padding(.top, 12)
                            }
                            rows(day.items, fields: fields, picture: picture, width: width)
                        }
                    } else {
                        rows(items, fields: fields, picture: picture, width: width)
                    }
                    if view.showsTotals == true {
                        row(width: width) {
                            totalCell(ColumnTotal.count(items.count), width: titleColumn, inset: Theme.margin, weight: .medium)
                        } cells: {
                            if source != nil { Color.clear.frame(width: Self.baseWidth * scale, height: headerHeight) }
                            ForEach(fields) { field in
                                totalCell(ColumnTotal.text(of: items, field: field), width: Self.width(of: field) * scale)
                            }
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            // The room the bars take, given back to the rows, which go under them.
            .safeAreaPadding(.top, proxy.safeAreaInsets.top)
            .safeAreaPadding(.bottom, proxy.safeAreaInsets.bottom)
            .scrollBounceBehavior(.always, axes: .vertical)
            .refreshable { await refresh() }
            .frame(width: width)
            .modifier(IndicatorInSight(slide: slide, hidden: width - viewport))
        }
        .scrollIndicators(.hidden, axes: .horizontal)
        // A table as wide as the page doesn't move sideways.
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { slide.x = $1 }
        // The keyboard's room too, which the rows are given with the bars'.
        .ignoresSafeArea(edges: .vertical)
    }

    private func headerRow(fields: [FieldDefinition], width: CGFloat) -> some View {
        row(width: width) {
            header(String(localized: "Title"), symbol: "textformat", width: titleColumn, inset: Theme.margin)
        } cells: {
            if source != nil {
                header(String(localized: "Base"), symbol: "square.stack", width: Self.baseWidth * scale)
            }
            ForEach(fields) { field in
                header(field.name, symbol: field.symbol, width: Self.width(of: field) * scale)
            }
        }
    }

    private func rows(_ items: [BaseItem], fields: [FieldDefinition], picture: String?, width: CGFloat) -> some View {
        ForEach(items) { item in
            row(width: width) {
                titleCell(item, picture: picture, width: titleColumn)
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

    /// A line of the table: its title cell, then the cells.
    private func row(
        width: CGFloat, @ViewBuilder title: () -> some View, @ViewBuilder cells: () -> some View
    ) -> some View {
        HStack(spacing: 0) {
            title()
                .frame(width: titleColumn, alignment: .leading)
            cells()
        }
        .frame(width: width, alignment: .leading)
    }

    /// The note's picture; none while it is on the web and web images are
    /// off.
    private func picture(of item: BaseItem, in field: String?) -> URL? {
        guard let node else { return showsCover ? model.homeCoverURL(item, loadsWeb: loadsWebImages) : nil }
        guard let field else { return nil }
        return CoverSource.url(for: item, field: field, base: node.url, model: model, loadsWeb: loadsWebImages)
    }

    private func titleCell(_ item: BaseItem, picture field: String?, width: CGFloat) -> some View {
        let picture = picture(of: item, in: field)
        let side: CGFloat = 36 * scale
        return HStack(spacing: 5) {
            if let picture {
                RowPicture(url: picture, size: CGSize(width: side, height: side), radius: Theme.smallRadius)
                    .id(picture)
                    .padding(.trailing, 4)
            }
            Text(item.title)
                .font(Theme.bodyMedium)
                .nameLines()
            KindMark(item: item)
            if model.isPending(item) {
                Image(systemName: "icloud.and.arrow.down")
                    .font(.caption2)
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(.leading, Theme.margin)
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
                    // An empty cell stays blank, as on the Mac.
                    .environment(\.emptyWord, "")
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

/// How far a table's columns have slid. Read by its scroll indicator alone:
/// the rows are not made again as they slide.
@MainActor
@Observable
private final class TableSlide {
    var x: CGFloat = 0
}

/// Keeps the indicator of a table wider than the page at the page's edge,
/// not at the last column's.
private struct IndicatorInSight: ViewModifier {
    let slide: TableSlide
    /// The width of the table past the page's.
    let hidden: CGFloat

    func body(content: Content) -> some View {
        content.contentMargins(.trailing, min(max(hidden - slide.x, 0), max(hidden, 0)), for: .scrollIndicators)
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
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    @State private var hasScrolled = false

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
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 2
        } action: { _, scrolled in
            if scrolled { hasScrolled = true }
        }
        .onChange(of: "\(node.id)|\(view.id)") { hasScrolled = false }
    }

    private func grid(_ items: [BaseItem], fields: [FieldDefinition]) -> some View {
        let keepsHeights = view.cover != nil && view.coverFormat == .original
        let style = view.shownFieldStyle
        return CardGrid(
            items: items, columns: model.cardsPerRow(view.id, in: node),
            keepsHeights: keepsHeights,
            defaultAspect: view.coverAspect,
            hasScrolled: hasScrolled,
            coverURL: keepsHeights ? { CoverSource.url(for: $0, field: view.cover, base: node.url, model: model, loadsWeb: loadsWebImages) } : nil,
            wordsHeight: keepsHeights ? { Self.estimatedWordsHeight(of: $0, fields: fields, style: style, hasCover: $1, width: $2) } : nil
        ) { item in
            ItemCard(
                item: item, fields: fields,
                cover: CoverSource.url(for: item, field: view.cover, base: node.url, model: model, loadsWeb: loadsWebImages),
                view: view)
        }
    }

    /// Rough height of a card's title, fields and padding at `width`, used to
    /// place cards under the shortest column before they are laid out.
    private static func estimatedWordsHeight(
        of item: BaseItem, fields: [FieldDefinition], style: FieldStyle, hasCover: Bool, width: CGFloat
    ) -> CGFloat {
        let textWidth = max(width - 28, 40)
        let titleLines = item.title.count > max(1, Int(textWidth / 8)) ? 2 : 1
        var height: CGFloat = 24 + CGFloat(titleLines) * 20
        let shown = CardFields.shown(item, fields)
        guard !shown.isEmpty else { return height }
        height += 8
        let hasText = shown.contains { $0.id == ShownFields.content.id }
        let regularCount = shown.count - (hasText ? 1 : 0)
        var textHeight: CGFloat = 0
        if hasText {
            let limit = hasCover ? 2 : 4
            let perLine = max(1, Int(textWidth / 7))
            let lines = min(limit, max(1, (item.plainExcerpt.count + perLine - 1) / perLine))
            textHeight = CGFloat(lines) * 18 + CGFloat(max(0, lines - 1)) * 3
        }
        switch style {
        case .detailed:
            height += textHeight + CGFloat(regularCount) * 42 + CGFloat(max(0, shown.count - 1)) * 10
        case .inline:
            height += textHeight + CGFloat(regularCount) * 20 + CGFloat(max(0, shown.count - 1)) * 6
        case .compact:
            let rows = regularCount > 0 ? (regularCount + 1) / 2 : 0
            height += textHeight + CGFloat(rows) * 24 + CGFloat(max(0, rows - 1)) * 6 + (hasText && rows > 0 ? 6 : 0)
        }
        return height
    }
}

/// Notes as cards side by side, a tap opening one: one to a row at the
/// largest text sizes. Pictures shown whole keep each card its own height:
/// each card goes under the shortest column, as on the Mac, inside lazy
/// stacks so only cards on screen exist.
struct CardGrid<Card: View>: View {
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let items: [BaseItem]
    let columns: Int
    var keepsHeights = false
    var defaultAspect: Double = ViewConfig.defaultCoverRatio
    var hasScrolled = false
    var coverURL: ((BaseItem) -> URL?)? = nil
    /// By whether it has a cover, and its width.
    var wordsHeight: ((BaseItem, Bool, CGFloat) -> CGFloat)? = nil
    @ViewBuilder let card: (BaseItem) -> Card

    private struct PlanKey: Equatable {
        let ids: [String]
        let count: Int
    }

    private struct Plan: Equatable {
        let key: PlanKey
        let columns: [[String]]
    }

    /// Kept so a cover ratio decoded later never moves a card to another column.
    @State private var plan: Plan?
    @State private var width: CGFloat = 0
    /// Live copy of `hasScrolled` readable after an async preload.
    @State private var scrolled = false

    private static var spacing: CGFloat { 12 }

    var body: some View {
        let count = typeSize.isAccessibilitySize ? 1 : columns
        if keepsHeights, count > 1 {
            let key = PlanKey(ids: items.map(\.id), count: count)
            let active = plan?.key == key ? (plan?.columns ?? []) : distribute(count: count)
            let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            HStack(alignment: .top, spacing: Self.spacing) {
                ForEach(0..<count, id: \.self) { column in
                    let columnItems = column < active.count ? active[column].compactMap { byID[$0] } : []
                    LazyVStack(spacing: Self.spacing) {
                        ForEach(columnItems) { cell($0) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if $0 > 0 { width = $0 } }
            .onChange(of: hasScrolled, initial: true) { _, value in scrolled = value }
            .task(id: key) {
                if plan?.key != key {
                    plan = Plan(key: key, columns: distribute(count: count))
                }
                guard let coverURL else { return }
                let urls = items.compactMap(coverURL)
                let added = await CoverCache.shared.preloadRatios(for: urls)
                guard !Task.isCancelled, added, !scrolled, plan?.key == key else { return }
                plan = Plan(key: key, columns: distribute(count: count))
            }
        } else {
            let column = GridItem(.flexible(), spacing: 12, alignment: .top)
            LazyVGrid(columns: Array(repeating: column, count: count), alignment: .leading, spacing: 12) {
                ForEach(items) { cell($0) }
            }
        }
    }

    /// Places each note under the shortest column from its estimated height.
    private func distribute(count: Int) -> [[String]] {
        let total = width > 0 ? width : 360
        let columnWidth = max((total - Self.spacing * CGFloat(count - 1)) / CGFloat(count), 1)
        var columns = Array(repeating: [String](), count: count)
        var heights = Array(repeating: CGFloat(0), count: count)
        for item in items {
            let column = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            let url = coverURL?(item)
            let ratio = url.map { CoverCache.shared.originalRatio(of: $0) ?? defaultAspect } ?? 0
            let cover = columnWidth * CGFloat(ratio)
            let words = wordsHeight?(item, url != nil, columnWidth) ?? Self.defaultWordsHeight(of: item, width: columnWidth)
            columns[column].append(item.id)
            heights[column] += cover + words + Self.spacing
        }
        return columns
    }

    private static func defaultWordsHeight(of item: BaseItem, width: CGFloat) -> CGFloat {
        let textWidth = max(width - 28, 40)
        let titleLines = item.title.count > max(1, Int(textWidth / 8)) ? 2 : 1
        return 24 + CGFloat(titleLines) * 20
    }

    private func cell(_ item: BaseItem) -> some View {
        Button {
            router.open(.note(item.id))
        } label: {
            card(item)
        }
        .buttonStyle(.pressable)
        .contextMenu { ItemActionButtons(item: item) }
    }
}

/// A note as a card, as on the Mac: a thin line around it, its cover across
/// the top from edge to edge, and under it the title on up to two lines and
/// the view's fields, in its style (`CardFields`), the start of the text
/// among them, on two lines with covers and four without. A note without a
/// cover has the start of its text in its place (`CardFace`), so every card
/// is laid out alike. In the Cards view, a card is as tall as the tallest of
/// its line. Compact ones, on the board, have smaller margins, their own
/// height, and no place for a missing cover, nor have those whose covers are
/// shown whole.
struct ItemCard: View {
    @Environment(MobileModel.self) private var model
    let item: BaseItem
    let fields: [FieldDefinition]
    let cover: URL?
    let view: ViewConfig
    /// Its base and its date, in Recent.
    var source: NoteSource?
    /// On a board.
    var compact = false
    /// A cover that could not be read: the card is as one without.
    @State private var failedCover: URL?

    var body: some View {
        let cover = self.cover == failedCover ? nil : self.cover
        let keepsCover = cover != nil || view.cover != nil && !compact && view.coverFormat != .original
        VStack(alignment: .leading, spacing: 0) {
            if let cover {
                CardCover(url: cover, aspect: view.coverAspect, isWhole: view.coverFormat == .original) { failedCover = cover }
            } else if keepsCover {
                CardFaceView(face: model.cardFace(of: item))
                    .aspectRatio(1 / view.coverAspect, contentMode: .fit)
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
                let shown = CardFields.shown(item, fields)
                if !shown.isEmpty {
                    CardFields(item: item, fields: shown, style: view.shownFieldStyle, textLimit: keepsCover ? 2 : 4)
                }
                if let source { SourceLine(source: source).font(.caption) }
            }
            // A title on two lines keeps both, whatever is under it.
            .fixedSize(horizontal: false, vertical: true)
            .cardWords(compact: compact)
        }
        .frame(maxHeight: compact ? nil : .infinity, alignment: .top)
        .cardOutline()
    }
}

extension View {
    /// The room around a card's words, as on the Mac (`NoteCard.padding`).
    func cardWords(compact: Bool = false) -> some View {
        padding(.horizontal, compact ? 11 : 14)
            .padding(.vertical, compact ? 9 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What a note's card is drawn on: the page's own color, inside a thin
    /// line, which rounds its cover too.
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
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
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
                    look: AnyHashable([AnyHashable(field), AnyHashable(fields), AnyHashable(view), AnyHashable(node.url), AnyHashable(loadsWebImages)]),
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
        let cover = CoverSource.url(for: item, field: view.cover, base: node.url, model: model, loadsWeb: loadsWebImages)
        return Button {
            router.open(.note(item.id))
        } label: {
            ItemCard(item: item, fields: fields, cover: cover, view: view, compact: true)
        }
        .buttonStyle(.pressable)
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
                Menu(field.name, systemImage: field.symbol) {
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
            GroupHeader(value: group.value, field: field, count: group.items.count)
            Button {
                Task { await model.newNote(in: node, column: (field.id, group.value)) }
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
}
