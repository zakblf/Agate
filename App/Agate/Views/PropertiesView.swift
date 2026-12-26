import SwiftUI
import VaultKit

/// The fields block at the top of a note: its base, when it was modified
/// and made, the base's fields, then any other value its frontmatter
/// holds, so nothing in the file is lost. Every change is written to the
/// note's frontmatter. A property's name drags it up or down, and the eye at its
/// right hides it from the base's notes; those hidden wait under the
/// others, a click away.
struct PropertiesView: View {
    let document: NoteDocument
    let item: BaseItem
    /// The note's base, whose fields it shows.
    let base: SidebarNode?
    /// The Image field shown as the note's banner, left out of the rows.
    var banner: String?
    @Environment(AppModel.self) private var model

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        let values = document.note.frontmatter
        PropertiesBlock(item: item, base: base, extraFields: extraFields, banner: banner) { field in
            PropertyValue.isBlank(values[field.id])
        } editor: { field, startsEditing in
            FieldEditor(
                field: field, value: values[field.id], note: ObjectIdentifier(document),
                folder: item.url.deletingLastPathComponent(), isLocked: item.isSealedWhole,
                isBanner: field.type == .image ? isBanner(field.id) : nil,
                startsEditing: startsEditing
            ) { newValue in
                document.setProperty(field.id, newValue)
            }
        }
    }

    /// Whether the base's notes show the field as their banner.
    private func isBanner(_ id: String) -> Binding<Bool>? {
        guard let base, !item.isSealedWhole else { return nil }
        return Binding {
            base.config?.bannerField == id
        } set: { isOn in
            model.updateConfig(of: base) { config in
                if isOn { config.showAsBanner(id) } else { config.banner = BaseConfig.noBanner }
            }
        }
    }

    /// Values the note has for fields its base does not define.
    private var extraFields: [FieldDefinition] {
        let known = Set((base?.config?.fields ?? []).map(\.id) + ["created", BannerPosition.key])
        return document.note.frontmatter.properties
            .filter { !known.contains($0.key) }
            .map(\.impliedField)
    }
}

/// The fields block above a PDF or image: its dates, the base's fields,
/// then any other value it has. Its values are kept in the base's
/// `base.json`. A property moves and hides as in a note.
struct FilePropertiesView: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem
    let base: SidebarNode?

    /// The item as it is now, so a change shows at once.
    private var current: BaseItem { model.currentItem(id: item.id) ?? item }

    var body: some View {
        PropertiesBlock(item: current, base: base, extraFields: extraFields) { field in
            ViewEngine.value(of: current, field: field.id) == nil
        } editor: { field, startsEditing in
            FieldEditor(
                field: field, value: ViewEngine.value(of: current, field: field.id), note: item.id,
                folder: item.url.deletingLastPathComponent(), startsEditing: startsEditing
            ) { newValue in
                model.setValue(newValue, field: field.id, for: current)
            }
        }
    }

    /// Values the file has for fields its base does not define.
    private var extraFields: [FieldDefinition] {
        var known = Set((base?.config?.fields ?? []).map(\.id) + ["created"])
        var extra: [FieldDefinition] = []
        if !current.tags.isEmpty, !known.contains("tags") {
            extra.append(FieldDefinition(id: "tags", name: "tags", type: .multiSelect))
        }
        known.insert("tags")
        extra += current.properties.properties.filter { !known.contains($0.key) }.map(\.impliedField)
        return extra
    }
}

/// A note's or file's properties: its base, whose chevron folds the
/// others, then, in the order the base keeps, when it was modified and
/// made, and the base's fields that have a value, those hidden a click
/// away under the others; then the values its base has no
/// field for. The fields still empty wait folded in one line of buttons
/// under the rows: a click on one brings its row back and starts editing
/// it.
private struct PropertiesBlock<Editor: View>: View {
    let item: BaseItem
    let base: SidebarNode?
    let extraFields: [FieldDefinition]
    /// The Image field shown as the note's banner, left out of the rows.
    var banner: String?
    /// Whether the note has no value for the field.
    let isEmpty: (FieldDefinition) -> Bool
    /// The field's control; `true` when it should start editing at once.
    @ViewBuilder let editor: (FieldDefinition, Bool) -> Editor
    @State private var showsHidden = false
    /// The empty fields given back their row on this note, the last one
    /// starting to edit.
    @State private var added: [String] = []
    /// Whether the properties under the base show: the same for every note.
    @AppStorage("showsProperties") private var showsProperties = true

    private var config: BaseConfig { base?.config ?? BaseConfig() }

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        let config = config
        let ids = config.noteProperties.filter { $0 != banner }
        // An empty field has nothing to hide: hidden or not, it waits
        // with the others under the rows.
        let empty = ids.filter { id in
            !BaseConfig.noteDates.contains(id) && !added.contains(id) && isEmpty(config.noteField(id))
        }
        let hidden = ids.filter { config.isHidden($0) && !empty.contains($0) && !added.contains($0) }
        let rows = ids.filter { id in
            !empty.contains(id) && (!config.isHidden(id) || showsHidden || added.contains(id))
        }
        VStack(alignment: .leading, spacing: PropertyRow.spacing) {
            BaseRow(item: item, base: base, showsProperties: $showsProperties)
            if showsProperties {
                PropertyRows(ids: rows, base: base) { id in
                    if BaseConfig.noteDates.contains(id) {
                        DateValue(date: id == "created" ? item.created : item.modified)
                    } else {
                        editor(config.noteField(id), added.last == id)
                    }
                }
                ForEach(extraFields) { field in
                    HStack(spacing: 12) {
                        FieldName(field.name, symbol: field.symbol)
                        editor(field, false)
                    }
                }
                if !empty.isEmpty {
                    EmptyFields(fields: empty.map { config.noteField($0) }) { id in
                        withAnimation(Theme.motion) { added.append(id) }
                    }
                }
                if !hidden.isEmpty {
                    HiddenFieldsToggle(count: hidden.count, isShown: $showsHidden)
                }
            }
        }
        .font(Theme.body)
        .onChange(of: item.id) { added = [] }
        // A field just hidden loses the row it was given back: empty, it
        // folds with the others again.
        .onChange(of: Set(config.noteProperties.filter(config.isHidden))) { old, new in
            added.removeAll { new.subtracting(old).contains($0) }
        }
    }
}

/// The first property of a note or file: the base it is in. A click lists
/// the bases it can go to, where it stays open; the chevron at the end
/// folds the properties under it. They show or go at once, as on iPhone:
/// sliding, they would push the text along.
private struct BaseRow: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem
    let base: SidebarNode?
    @Binding var showsProperties: Bool

    var body: some View {
        let targets = model.moveTargets(for: item)
        let choices = ([base].compactMap(\.self) + targets)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        HStack(spacing: 12) {
            FieldName(String(localized: "Base"), symbol: "square.stack")
            Group {
                // An item of a locked base stays there.
                if targets.isEmpty {
                    name
                } else {
                    Menu {
                        ForEach(choices) { node in
                            Toggle(isOn: Binding(get: { node.id == base?.id }, set: { isOn in
                                if isOn { model.move(item, to: node, staysOpen: true) }
                            })) {
                                Label {
                                    Text(node.name)
                                } icon: {
                                    Image(nsImage: MenuIcon.base(node))
                                }
                            }
                        }
                    } label: {
                        name
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .accessibilityLabel("Base")
                    .accessibilityValue(base?.name ?? String(localized: "No Base"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                showsProperties.toggle()
            } label: {
                Image(systemName: "chevron.down")
                    .font(Theme.glyph)
                    .foregroundStyle(Theme.secondaryText)
                    .rotationEffect(.degrees(showsProperties ? 0 : -90))
                    .animation(Theme.motion, value: showsProperties)
                    .frame(width: 22, height: PropertyRow.height)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(showsProperties ? String(localized: "Hide Properties") : String(localized: "Show Properties"))
            .accessibilityLabel(showsProperties ? String(localized: "Hide Properties") : String(localized: "Show Properties"))
        }
    }

    private var name: some View {
        HStack(spacing: 6) {
            if let base {
                BaseIcon(base: base, size: 14)
                Text(base.name).lineLimit(1)
            } else {
                Text("Choose").foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: PropertyRow.height)
        .contentShape(.rect)
    }
}

/// The base's fields a note has no value for, folded in one line under
/// its properties: each a pill with its name, that gives the field its
/// row back.
private struct EmptyFields: View {
    let fields: [FieldDefinition]
    let add: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 4, lineSpacing: 4) {
            ForEach(fields) { field in
                EmptyFieldPill(name: field.name) { add(field.id) }
            }
        }
        .padding(.top, 6)
        .transition(.opacity)
    }
}

/// An empty field as a quiet pill: the plus and its name, which take the
/// flat gray of the sidebar's and Home's pills under the pointer.
private struct EmptyFieldPill: View {
    let name: String
    let add: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: add) {
            Label(name, systemImage: "plus")
                .labelStyle(EmptyFieldLabelStyle())
                .foregroundStyle(isHovered ? Theme.secondaryText : Theme.tertiaryText)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(isHovered ? Theme.hover : .clear, in: Theme.rowShape)
                .contentShape(Theme.rowShape)
        }
        .buttonStyle(.pressable)
        .onHover { isHovered = $0 }
        .animation(Theme.quick, value: isHovered)
        .help("Add \(name)")
    }
}

/// The small plus, then the field's name.
private struct EmptyFieldLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(Theme.glyph)
            configuration.title
        }
    }
}

/// When a note or file was modified or made: shown, never typed.
private struct DateValue: View {
    let date: Date

    var body: some View {
        Text(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: PropertyRow.height, alignment: .leading)
    }
}

/// A note's properties as the views in the views' list: a property's
/// name, dragged, lifts its row, which follows the pointer while the
/// others slide out of its way, and the base keeps the order where it is
/// let go. The eye at a row's right hides the property from the base's
/// notes, or shows it again.
private struct PropertyRows<Value: View>: View {
    @Environment(AppModel.self) private var model
    /// The properties shown, by id: a date or one of the base's fields.
    let ids: [String]
    let base: SidebarNode?
    @ViewBuilder let value: (String) -> Value
    @State private var hovered: String?
    /// The properties in the order shown while one is dragged, and until
    /// the base has the new one.
    @State private var order: [String] = []
    @State private var draggedID: String?
    /// Where the dragged row's top started.
    @State private var dragStart: CGFloat = 0
    /// How far the dragged row is from its place in `order`.
    @State private var dragOffset: CGFloat = 0
    @State private var heights: [String: CGFloat] = [:]

    private var config: BaseConfig { base?.config ?? BaseConfig() }

    var body: some View {
        let shown = order.isEmpty ? ids : order.filter(ids.contains)
        ForEach(shown, id: \.self) { id in
            row(id)
        }
        // The base has the new order: the rows follow it again.
        .onChange(of: ids) {
            if draggedID == nil { order = [] }
        }
    }

    private func row(_ id: String) -> some View {
        let isDragged = draggedID == id
        let isHidden = config.isHidden(id)
        return HStack(spacing: 12) {
            FieldName(config.noteField(id))
                .contentShape(.rect)
                // In the window's space: the row moves under the pointer.
                .gesture(
                    DragGesture(minimumDistance: 3, coordinateSpace: .global)
                        .onChanged { drag(id, by: $0.translation.height) }
                        .onEnded { _ in drop() })
            value(id)
            if let base {
                FieldEyeButton(isHidden: isHidden, isHovered: hovered == id && draggedID == nil) {
                    model.updateConfig(of: base) { $0.setHidden(!isHidden, id) }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { heights[id] = $0 }
        .background {
            RoundedRectangle(cornerRadius: Theme.controlRadius)
                .fill(isDragged ? Theme.page : .clear)
                .shadow(color: .black.opacity(isDragged ? 0.18 : 0), radius: 6, y: 2)
        }
        .scaleEffect(isDragged ? 1.02 : 1)
        .offset(y: isDragged ? dragOffset : 0)
        .zIndex(isDragged ? 1 : 0)
        // The dragged row stays under the pointer while the others slide.
        .transaction(value: order) { if isDragged { $0.animation = nil } }
        .onHover { isInside in
            if isInside {
                hovered = id
            } else if hovered == id {
                hovered = nil
            }
        }
    }

    private func height(_ id: String) -> CGFloat { heights[id] ?? PropertyRow.height }

    /// Where a row's top is, the rows in `order`.
    private func top(_ id: String, in order: [String]) -> CGFloat {
        order.prefix { $0 != id }.reduce(0) { $0 + height($1) + PropertyRow.spacing }
    }

    /// The row follows the pointer; past the middle of the next row, it
    /// takes that row's place, and that row slides into its own.
    private func drag(_ id: String, by translation: CGFloat) {
        guard base != nil else { return }
        if draggedID == nil {
            order = ids
            dragStart = top(id, in: order)
            withAnimation(Theme.quick) { draggedID = id }
        }
        guard draggedID == id, var index = order.firstIndex(of: id) else { return }
        let middle = dragStart + translation + height(id) / 2
        var moved = order
        while index + 1 < moved.count, middle > top(moved[index + 1], in: moved) + height(moved[index + 1]) / 2 {
            moved.swapAt(index, index + 1)
            index += 1
        }
        while index > 0, middle < top(moved[index - 1], in: moved) + height(moved[index - 1]) / 2 {
            moved.swapAt(index, index - 1)
            index -= 1
        }
        if moved != order {
            withAnimation(Theme.motion) { order = moved }
        }
        dragOffset = dragStart + translation - top(id, in: moved)
    }

    /// The row settles in its place, and the base keeps the new order.
    private func drop() {
        guard let id = draggedID, let index = order.firstIndex(of: id) else { return }
        if let base, order != ids {
            let (target, after) = index + 1 < order.count ? (order[index + 1], false) : (order[index - 1], true)
            model.updateConfig(of: base) { $0.moveProperty(id, to: target, after: after) }
        } else {
            order = []
        }
        withAnimation(Theme.motion) {
            dragOffset = 0
            draggedID = nil
        }
    }
}

/// The rows of a properties block.
private enum PropertyRow {
    static let height: CGFloat = 28
    static let spacing: CGFloat = 2
}

/// A field's name, beside its value, after the symbol of its type.
private struct FieldName: View {
    let name: String
    let symbol: String

    init(_ name: String, symbol: String) {
        self.name = name
        self.symbol = symbol
    }

    init(_ field: FieldDefinition) {
        self.init(field.name, symbol: field.symbol)
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(Theme.small)
                .foregroundStyle(Theme.tertiaryText)
                .frame(width: 16)
            Text(name)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
        }
        .padding(.leading, 8)
        .frame(width: 150, height: PropertyRow.height, alignment: .leading)
    }
}

/// The eye at the right of a property, shown under the pointer and on a
/// hidden property: a click hides the property from the base's notes, or
/// shows it again.
private struct FieldEyeButton: View {
    let isHidden: Bool
    let isHovered: Bool
    let toggle: () -> Void

    private var visibility: FieldVisibility { isHidden ? .never : .always }

    var body: some View {
        Button(action: toggle) {
            Image(systemName: visibility.symbol)
                .foregroundStyle(Theme.tertiaryText)
                .frame(width: 22, height: PropertyRow.height)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isHovered || isHidden ? 1 : 0)
        .help(visibility.actionTitle)
        .accessibilityLabel(visibility.actionTitle)
    }
}

/// The line under a note's properties that shows those hidden, or hides
/// them again.
private struct HiddenFieldsToggle: View {
    let count: Int
    @Binding var isShown: Bool

    var body: some View {
        Button {
            isShown.toggle()
        } label: {
            Label(FieldVisibility.toggleTitle(hidden: count, isShown: isShown), systemImage: isShown ? "chevron.up" : "chevron.down")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(Theme.secondaryText)
                .padding(.leading, 8)
                .frame(height: PropertyRow.height, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// One field of a note, with the control that fits its type. The next
/// note shows in the same controls, but what is being typed or picked is
/// never given to it: a text or image field is the note's own, and a
/// popover closes.
private struct FieldEditor: View {
    @Environment(AppModel.self) private var model
    let field: FieldDefinition
    let value: PropertyValue?
    /// The note's document, or the PDF or image by its path.
    let note: AnyHashable
    /// The note's folder, where relative image paths start.
    let folder: URL
    /// An encrypted note, whose Image fields take no image file.
    var isLocked = false
    /// Whether an Image field shows as its notes' banner.
    var isBanner: Binding<Bool>?
    /// The row was just given back to an empty field: its text takes the
    /// keyboard, or its popover opens.
    var startsEditing = false
    let onChange: (PropertyValue?) -> Void
    @State private var isEditing = false
    @State private var focusToken: Int?

    var body: some View {
        Group {
            if case .raw(let yaml) = value {
                // A nested structure Agate does not edit: shown, kept as is.
                Text(yaml)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(3)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 28)
            } else {
                editor
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: note) { isEditing = false }
        .task {
            guard startsEditing else { return }
            switch field.type {
            case .select, .multiSelect, .date: isEditing = true
            case .checkbox, .rating, .image, .url: break
            default: focusToken = 1
            }
        }
    }

    @ViewBuilder
    private var editor: some View {
        switch field.type {
        case .checkbox:
            Toggle(field.name, isOn: Binding(get: { value?.boolValue == true }, set: { onChange(.bool($0)) }))
                .toggleStyle(.box)
                .padding(.horizontal, 8)
                .frame(minHeight: 28)
        case .select:
            Button { isEditing = true } label: {
                chooser {
                    if let text = value?.textValue {
                        TagChip(tag: text, color: model.tagColor(text))
                    }
                }
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isEditing, arrowEdge: .bottom) {
                ValuePicker(values: value?.textValue.map { [$0] } ?? [], suggestions: field.options ?? [], allowsMany: false) { values in
                    isEditing = false
                    onChange(values.first.map { .text($0) })
                }
            }
        case .multiSelect:
            Button { isEditing = true } label: {
                chooser {
                    HStack(spacing: 4) {
                        ForEach(value?.listValue ?? [], id: \.self) { text in
                            TagChip(tag: text, color: model.tagColor(text))
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isEditing, arrowEdge: .bottom) {
                ValuePicker(values: value?.listValue ?? [], suggestions: model.suggestions(for: field)) { values in
                    onChange(values.isEmpty ? nil : .list(values))
                }
            }
        case .rating:
            StarsView(value: value?.stars ?? 0, max: field.starCount) { star in
                onChange(star.map { .number(Double($0)) })
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
        case .image:
            ImageFieldControl(value: value?.textValue, base: folder, isLocked: isLocked, isBanner: isBanner) { text in
                onChange(text.map { .text($0) })
            }
            .id(note)
            .frame(maxWidth: 360, alignment: .leading)
        case .date:
            Button { isEditing = true } label: {
                chooser {
                    if let text = value?.textValue {
                        Text(DateParsing.parse(text)?.shortLabel ?? text)
                    }
                }
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isEditing, arrowEdge: .bottom) {
                DateEditor(date: value?.textValue.flatMap(DateParsing.parse)) { date in
                    isEditing = false
                    onChange(date.map { .text(DateParsing.dayString($0)) })
                }
            }
        case .url:
            LinkField(name: field.name, value: value?.textValue, startsEditing: startsEditing) { text in
                onChange(text.map { .text($0) })
            }
            .id(note)
        default:
            textField
        }
    }

    private var textField: some View {
        InlineTextField(text: value?.textValue ?? "", placeholder: String(localized: "Empty"), focusToken: focusToken) { text in
            onChange(text.isEmpty ? nil : ViewEngine.typedValue(text, for: field))
        }
        .id(note)
        .padding(.horizontal, 8)
        .frame(minHeight: 28)
        .hoverHighlight()
    }

    /// The clickable value of a Select, Multi-select or Date field: the
    /// value, or a grey "Empty".
    private func chooser<Value: View>(@ViewBuilder value content: () -> Value) -> some View {
        HStack(spacing: 4) {
            if value == nil {
                Text("Empty").foregroundStyle(Theme.tertiaryText)
            } else {
                content()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: 360, minHeight: 28, alignment: .leading)
        .contentShape(.rect)
        // A chip stays in line with the other values, and the gray starts
        // as far before it as it goes above it.
        .hoverHighlight(leading: value != nil && field.type.hasOptions ? 4 : 0)
    }

}
