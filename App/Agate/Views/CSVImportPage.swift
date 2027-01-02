import SwiftUI
import VaultKit

/// The CSV import page inside the floating Import Notes sheet: base name and
/// destination on top, column mapping on the left, live note preview on the
/// right (or full-width columns and duplicate handling for an existing base).
struct CSVImportPage: View {
    @Environment(AppModel.self) private var model
    @Bindable var draft: CSVImportDraft
    let isWorking: Bool
    let errorText: String?
    let onBack: () -> Void
    let onImport: () -> Void

    private var unlockedBases: [SidebarNode] {
        CSVImportDraft.unlockedBases(from: model.sidebar)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
                .layoutPriority(1)
            if draft.isNewBase {
                CSVColumnsPreviewLayout(previewWidth: 296, spacing: 14) {
                    scrollableColumns
                    CSVNotePreview(draft: draft)
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    scrollableColumns
                    if draft.duplicateCount > 0, let base = draft.targetBase {
                        duplicatesCard(for: base)
                            .layoutPriority(1)
                    }
                }
            }
            footer
                .layoutPriority(1)
        }
        .onDisappear { draft.stop() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if draft.isNewBase {
                    TextField(String(localized: "Base Name"), text: $draft.baseName)
                        .textFieldStyle(.plain)
                        .font(Theme.title)
                        .onSubmit(onImport)
                        .help("The new base’s name")
                } else {
                    Text(draft.stem)
                        .font(Theme.title)
                        .lineLimit(1)
                }
                Text("\(Counts.lines(draft.rowCount)), \(Counts.columns(draft.columnCount)). Each line becomes a note.")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            destinationMenu
        }
    }

    private var destinationMenu: some View {
        let bases = unlockedBases
        return HStack(spacing: 8) {
            Text("Into")
                .font(Theme.small)
                .foregroundStyle(Theme.secondaryText)
            Menu {
                Toggle(isOn: Binding(get: { draft.isNewBase }, set: { isOn in
                    if isOn { draft.setDestination(.newBase) }
                })) {
                    Label(String(localized: "New Base"), systemImage: "plus")
                }
                if !bases.isEmpty {
                    Divider()
                    ForEach(bases) { base in
                        Toggle(isOn: Binding(get: { draft.targetBase?.id == base.id }, set: { isOn in
                            if isOn { draft.setDestination(.base(base)) }
                        })) {
                            Label {
                                Text(base.name)
                            } icon: {
                                Image(nsImage: MenuIcon.base(base))
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if let base = draft.targetBase {
                        BaseIcon(base: base, size: 14)
                    } else {
                        Image(systemName: "plus")
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Text(draft.targetBase?.name ?? String(localized: "New Base"))
                        .font(Theme.bodyMedium)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(Theme.glyph)
                        .foregroundStyle(Theme.tertiaryText)
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Theme.chosen, in: .capsule)
                .overlay {
                    Capsule().strokeBorder(Theme.border, lineWidth: Theme.lineWidth)
                }
                .contentShape(.capsule)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel("Into")
            .accessibilityValue(draft.targetBase?.name ?? String(localized: "New Base"))
        }
    }

    // MARK: Columns

    private var scrollableColumns: some View {
        ViewThatFits(in: .vertical) {
            columnsCard
            ScrollView {
                columnsCard
            }
        }
    }

    private var columnsCard: some View {
        let pillWidth: CGFloat = draft.isNewBase ? 236 : 280
        return VStack(spacing: 0) {
            ForEach(Array(draft.columns.enumerated()), id: \.element.id) { index, column in
                if index > 0 {
                    Divider()
                        .padding(.leading, 14)
                }
                columnRow(column, pillWidth: pillWidth)
            }
        }
        .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    private func columnRow(_ column: CSVColumn, pillWidth: CGFloat) -> some View {
        let unreadable = draft.unreadableCounts[column.id] ?? 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(column.name)
                        .font(Theme.bodySemibold)
                        .lineLimit(1)
                    if !column.example.isEmpty {
                        Text(column.example)
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.right")
                    .font(Theme.glyph)
                    .foregroundStyle(Theme.tertiaryText)
                    .accessibilityHidden(true)
                Menu {
                    columnMenuItems(for: column)
                } label: {
                    columnPill(for: column, width: pillWidth)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .accessibilityLabel(column.name)
                .accessibilityValue(draft.accessibilityChoice(for: column, includesType: true))
            }
            if draft.showsDateOrder(for: column), let example = draft.dateExamples[column.id] {
                HStack(spacing: 8) {
                    Text("\(example.raw) is")
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                    CapsulePicker(
                        [true, false],
                        selection: Binding(
                            get: { column.writing.isDayFirst },
                            set: { draft.setDayFirst($0, for: column.id) })
                    ) { isDayFirst in
                        isDayFirst ? example.dayFirstLabel : example.monthFirstLabel
                    }
                    .controlSize(.small)
                }
            }
            if unreadable > 0 {
                Text(Counts.valuesStayingAsText(unreadable))
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .accessibilityElement(children: .contain)
    }

    private func columnPill(for column: CSVColumn, width: CGFloat) -> some View {
        let skipped = draft.isSkipped(column)
        return HStack(spacing: 6) {
            Image(systemName: draft.targetSymbol(for: column))
                .font(Theme.small)
                .foregroundStyle(skipped ? Theme.tertiaryText : Theme.secondaryText)
                .frame(width: 16)
            Text(draft.targetTitle(for: column))
                .font(Theme.body)
                .foregroundStyle(skipped ? Theme.tertiaryText : Color.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let typeLabel = draft.targetTypeLabel(for: column) {
                Text(typeLabel)
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.up.chevron.down")
                .font(Theme.glyph)
                .foregroundStyle(Theme.tertiaryText)
        }
        .padding(.horizontal, 10)
        .frame(width: width, height: 30)
        .background(Theme.chosen, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: Theme.lineWidth)
        }
        .contentShape(.rect(cornerRadius: Theme.controlRadius, style: .continuous))
    }

    @ViewBuilder
    private func columnMenuItems(for column: CSVColumn) -> some View {
        menuChoice(String(localized: "Title"), symbol: "textformat", isOn: column.target == .title) {
            draft.chooseTitle(for: column.id)
        }
        menuChoice(String(localized: "Content"), symbol: "doc.text", isOn: column.target == .content) {
            draft.chooseContent(for: column.id)
        }
        menuChoice(String(localized: "Created"), symbol: "calendar", isOn: column.target == .created) {
            draft.chooseCreated(for: column.id)
        }
        if let base = draft.targetBase {
            let existingFields = base.config?.fields ?? []
            if !existingFields.isEmpty {
                Section(String(localized: "Fields of \(base.name)")) {
                    ForEach(existingFields) { field in
                        let isOn: Bool = if case .field(let current) = column.target {
                            current.id == field.id
                        } else {
                            false
                        }
                        menuChoice(field.name, symbol: field.symbol, isOn: isOn) {
                            draft.chooseExistingField(field, for: column.id)
                        }
                    }
                }
            }
            Section {
                Menu {
                    ForEach(FieldType.choosable, id: \.self) { type in
                        let isOn: Bool = if case .field(let current) = column.target {
                            draft.isNewField(current) && current.type == type
                        } else {
                            false
                        }
                        menuChoice(type.label, symbol: type.symbol, isOn: isOn) {
                            draft.chooseNewField(type: type, for: column.id)
                        }
                    }
                } label: {
                    Label(String(localized: "New Field"), systemImage: "plus")
                }
            }
        } else {
            Section(String(localized: "New Field")) {
                ForEach(FieldType.choosable, id: \.self) { type in
                    let isOn: Bool = if case .field(let current) = column.target {
                        current.type == type
                    } else {
                        false
                    }
                    menuChoice(type.label, symbol: type.symbol, isOn: isOn) {
                        draft.chooseNewField(type: type, for: column.id)
                    }
                }
            }
        }
        Section {
            menuChoice(String(localized: "Don't Import"), symbol: "nosign", isOn: draft.isSkipped(column)) {
                draft.chooseSkip(for: column.id)
            }
        }
    }

    private func menuChoice(
        _ title: String, symbol: String, isOn: Bool, action: @escaping () -> Void
    ) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { checked in if checked { action() } })) {
            Label(title, systemImage: symbol)
        }
    }

    // MARK: Duplicates

    private func duplicatesCard(for base: SidebarNode) -> some View {
        let title = draft.duplicateCount == 1
            ? String(localized: "1 note is already in \(base.name)")
            : String(localized: "\(draft.duplicateCount) notes are already in \(base.name)")
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.bodySemibold)
                    .lineLimit(1)
                if !draft.duplicateSamples.isEmpty {
                    Text("Same title: \(draft.duplicateSampleText)")
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Menu {
                Toggle(isOn: Binding(get: { draft.skipsExisting }, set: { isOn in
                    if isOn { draft.skipsExisting = true }
                })) {
                    Text("Skip Them")
                }
                Toggle(isOn: Binding(get: { !draft.skipsExisting }, set: { isOn in
                    if isOn { draft.skipsExisting = false }
                })) {
                    Text("Add Them Too")
                }
            } label: {
                HStack(spacing: 8) {
                    Text(draft.skipsExisting ? String(localized: "Skip Them") : String(localized: "Add Them Too"))
                        .font(Theme.body)
                        .foregroundStyle(Color.primary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(Theme.glyph)
                        .foregroundStyle(Theme.tertiaryText)
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Theme.chosen, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: Theme.lineWidth)
                }
                .contentShape(.rect(cornerRadius: Theme.controlRadius, style: .continuous))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel("Existing Notes")
            .accessibilityValue(draft.skipsExisting ? String(localized: "Skip Them") : String(localized: "Add Them Too"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Button("Back", action: onBack)
                .buttonBorderShape(.capsule)
            Spacer(minLength: 8)
            if let errorText {
                Text(errorText)
                    .font(Theme.small)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            } else {
                Text("“\(draft.fileName)” itself is not changed.")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Button(primaryTitle, action: onImport)
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .accentTint()
                .disabled(!draft.canImport || isWorking)
        }
    }

    private var primaryTitle: String {
        if draft.isNewBase { return String(localized: "Create Base") }
        let count = draft.notesToAdd
        return count == 1 ? String(localized: "Add 1 Note") : String(localized: "Add \(count) Notes")
    }
}

/// Live preview of the row selected in `CSVImportDraft`, built by
/// `CSVImporter.note(for:columns:)`.
private struct CSVNotePreview: View {
    let draft: CSVImportDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button {
                    draft.previousNote()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(Theme.glyph)
                        .foregroundStyle(draft.previewIndex > 0 ? Theme.secondaryText : Theme.tertiaryText)
                        .frame(width: 24, height: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(draft.previewIndex == 0)
                .help("Previous Note")
                .accessibilityLabel("Previous Note")

                Spacer()
                Text("Note \(draft.previewIndex + 1) of \(draft.rowCount)")
                    .font(Theme.small.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                Spacer()

                Button {
                    draft.nextNote()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(Theme.glyph)
                        .foregroundStyle(draft.previewIndex + 1 < draft.rowCount ? Theme.secondaryText : Theme.tertiaryText)
                        .frame(width: 24, height: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(draft.previewIndex + 1 >= draft.rowCount)
                .help("Next Note")
                .accessibilityLabel("Next Note")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(draft.previewTitle)
                        .font(Theme.title)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)

                    if !draft.previewProperties.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(draft.previewProperties) { item in
                                HStack(alignment: .center, spacing: 8) {
                                    HStack(spacing: 6) {
                                        Image(systemName: item.field.symbol)
                                            .font(Theme.small)
                                            .foregroundStyle(Theme.secondaryText)
                                            .frame(width: 14)
                                        Text(item.field.name)
                                            .font(Theme.small)
                                            .foregroundStyle(Theme.secondaryText)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 108, alignment: .leading)
                                    CSVPreviewValue(field: item.field, value: item.value)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }

                    if !draft.previewNote.body.isEmpty {
                        if !draft.previewProperties.isEmpty {
                            Divider()
                        }
                        Text(draft.previewNote.body)
                            .font(Theme.body)
                            .foregroundStyle(Color.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 16)
            }
        }
        .background(Theme.page, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: Theme.lineWidth)
        }
    }
}

/// One property value inside the note preview, drawn with the app's own
/// chips, stars, checkboxes and dates.
private struct CSVPreviewValue: View {
    @Environment(AppModel.self) private var model
    let field: FieldDefinition
    let value: PropertyValue

    var body: some View {
        switch field.type {
        case .select:
            if let text = value.textValue {
                TagChip(tag: text, color: model.tagColor(text))
            }
        case .multiSelect:
            FlowLayout(spacing: 4, lineSpacing: 4) {
                ForEach(value.listValue, id: \.self) { tag in
                    TagChip(tag: tag, color: model.tagColor(tag))
                }
            }
        case .rating:
            if case .number = value {
                StarsView(value: value.stars, max: field.starCount)
            } else if let text = value.textValue {
                plain(text)
            }
        case .checkbox:
            if case .bool(let isOn) = value {
                CheckBox(isOn: isOn)
            } else if let text = value.textValue {
                plain(text)
            }
        case .date:
            let text = value.textValue ?? ""
            plain(DateParsing.parse(text)?.shortLabel ?? text)
        case .url:
            let text = value.textValue ?? ""
            if PropertyLink.url(for: text) != nil {
                Text(PropertyLink.label(for: text))
                    .font(Theme.small)
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
            } else {
                plain(text)
            }
        case .image:
            plain(ImageSource.label(for: value.textValue ?? ""))
        case .text, .number, .link:
            plain(value.textValue ?? "")
        }
    }

    private func plain(_ text: String) -> some View {
        Text(text)
            .font(Theme.small)
            .foregroundStyle(Color.primary)
            .lineLimit(2)
    }
}

/// Places the columns card beside the fixed-width preview card so the preview
/// matches the columns' height instead of stretching a short CSV sheet.
private struct CSVColumnsPreviewLayout: Layout {
    let previewWidth: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let totalWidth = proposal.width ?? 800
        let leftWidth = max(240, totalWidth - previewWidth - spacing)
        let leftSize = subviews[0].sizeThatFits(ProposedViewSize(width: leftWidth, height: proposal.height))
        let maxHeight = proposal.height ?? .infinity
        let height = min(maxHeight, max(leftSize.height, 260))
        return CGSize(width: totalWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let leftWidth = max(240, bounds.width - previewWidth - spacing)
        let leftHeight = min(
            subviews[0].sizeThatFits(ProposedViewSize(width: leftWidth, height: bounds.height)).height,
            bounds.height)
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            proposal: ProposedViewSize(width: leftWidth, height: leftHeight))
        subviews[1].place(
            at: CGPoint(x: bounds.maxX - previewWidth, y: bounds.minY),
            proposal: ProposedViewSize(width: previewWidth, height: bounds.height))
    }
}
