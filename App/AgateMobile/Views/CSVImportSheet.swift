import SwiftUI
import VaultKit

/// Sheet for importing a CSV file on iPhone: base name, destination, column
/// mapping, duplicate handling, a pushed note preview, and a pinned action.
struct CSVImportSheet: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Bindable var draft: CSVImportDraft
    @State private var path: [Page]
    @State private var isWorking = false

    private enum Page: Hashable {
        case preview
    }

    init(draft: CSVImportDraft) {
        self.draft = draft
        _path = State(initialValue: [])
    }

    #if DEBUG
    init(draft: CSVImportDraft, startsOnPreview: Bool) {
        self.draft = draft
        _path = State(initialValue: startsOnPreview ? [.preview] : [])
    }
    #endif

    private var unlockedBases: [SidebarNode] {
        CSVImportDraft.unlockedBases(from: model.sidebar)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    intoCard
                        .padding(.top, 18)
                    columnsCard
                        .padding(.top, 14)
                    if draft.duplicateCount > 0, let base = draft.targetBase {
                        duplicatesCard(for: base)
                            .padding(.top, 14)
                    }
                    Button {
                        path.append(.preview)
                    } label: {
                        Text("Preview Notes")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.primary)
                            .frame(maxWidth: .infinity, minHeight: Theme.buttonSize)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 12)
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
            // The one action, pinned within the thumb's reach.
            .safeAreaInset(edge: .bottom) {
                Button(action: confirm) {
                    if isWorking {
                        ProgressView()
                            .tint(Theme.onAccent)
                    } else {
                        Text(primaryTitle)
                    }
                }
                .buttonStyle(PrimaryCapsuleButtonStyle())
                .disabled(!draft.canImport || isWorking)
                .opacity(draft.canImport ? 1 : 0.5)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 8)
                .background(Theme.page)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    CloseButton { dismiss() }
                }
            }
            .navigationDestination(for: Page.self) { _ in
                CSVPreviewPage(draft: draft)
            }
        }
        .showsImportProgress()
        .background(Theme.page)
        // Switches in the accent, as everywhere in the app: a sheet does not
        // take the style from the app's root.
        .toggleStyle(.accentSwitch)
        .modifier(ErrorAlert())
        .interactiveDismissDisabled(isWorking)
        .onDisappear { draft.stop() }
    }

    // MARK: Header and destination

    @ViewBuilder
    private var header: some View {
        if draft.isNewBase {
            TextField(String(localized: "Base Name"), text: $draft.baseName)
                .font(Theme.pageTitle)
                .submitLabel(.done)
                .accessibilityLabel("Base Name")
        } else {
            Text(draft.stem)
                .font(Theme.pageTitle)
                .lineLimit(2)
        }
        Text(subtitle)
            .font(Theme.body)
            .foregroundStyle(Theme.secondaryText)
            .padding(.top, 4)
    }

    private var subtitle: String {
        draft.rowCount == 1
            ? String(localized: "1 line becomes a note.")
            : String(localized: "\(draft.rowCount) lines, each becomes a note.")
    }

    private var intoCard: some View {
        let bases = unlockedBases
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        return layout {
            Text("Into")
                .font(.body)
                .foregroundStyle(Color.primary)
            if !isStacked {
                Spacer(minLength: 8)
            }
            Menu {
                Toggle(isOn: Binding(get: { draft.isNewBase }, set: { isOn in
                    if isOn { draft.setDestination(.newBase) }
                })) {
                    Label(String(localized: "New Base"), systemImage: "plus")
                }
                .toggleStyle(.automatic)
                if !bases.isEmpty {
                    Divider()
                    ForEach(bases) { base in
                        Toggle(isOn: Binding(get: { draft.targetBase?.id == base.id }, set: { isOn in
                            if isOn { draft.setDestination(.base(base)) }
                        })) {
                            BaseMenuLabel(node: base)
                        }
                        .toggleStyle(.automatic)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if let base = draft.targetBase {
                        BaseIcon(icon: model.baseIcon(base), size: 15)
                    } else {
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Text(draft.targetBase?.name ?? String(localized: "New Base"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.tertiaryText)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(Theme.chosen, in: .capsule)
                .overlay {
                    Capsule().strokeBorder(Theme.border, lineWidth: Theme.lineWidth)
                }
            }
            .menuOrder(.fixed)
            .buttonStyle(.plain)
            .accessibilityLabel("Into")
            .accessibilityValue(draft.targetBase?.name ?? String(localized: "New Base"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    // MARK: Columns

    private var columnsCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(draft.columns.enumerated()), id: \.element.id) { index, column in
                if index > 0 {
                    Divider()
                        .padding(.leading, 14)
                }
                columnRow(column)
            }
        }
        .cardBackground()
    }

    private func columnRow(_ column: CSVColumn) -> some View {
        let isStacked = typeSize.isAccessibilitySize
        let unreadable = draft.unreadableCounts[column.id] ?? 0
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return VStack(alignment: .leading, spacing: 8) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(column.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .nameLines()
                    if !column.example.isEmpty {
                        Text(column.example)
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !isStacked {
                    Image(systemName: "arrow.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.tertiaryText)
                        .accessibilityHidden(true)
                }
                Menu {
                    columnMenuItems(for: column)
                } label: {
                    columnPill(for: column, isStacked: isStacked)
                }
                .menuOrder(.fixed)
                .buttonStyle(.plain)
                .accessibilityLabel(column.name)
                .accessibilityValue(draft.accessibilityChoice(for: column, includesType: false))
            }
            if draft.showsDateOrder(for: column), let example = draft.dateExamples[column.id] {
                dateOrderRow(column: column, example: example)
            }
            if unreadable > 0 {
                Text(Counts.valuesStayingAsText(unreadable))
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
    }

    private func columnPill(for column: CSVColumn, isStacked: Bool) -> some View {
        let skipped = draft.isSkipped(column)
        return HStack(spacing: 6) {
            Image(systemName: draft.targetSymbol(for: column))
                .font(.subheadline)
                .foregroundStyle(skipped ? Theme.tertiaryText : Theme.secondaryText)
                .frame(width: 18)
            Text(draft.shortTargetTitle(for: column))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(skipped ? Theme.tertiaryText : Color.primary)
                .lineLimit(1)
            Spacer(minLength: 2)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.tertiaryText)
        }
        .padding(.horizontal, 10)
        .frame(width: isStacked ? nil : 180)
        .frame(maxWidth: isStacked ? .infinity : nil, minHeight: 38)
        .background(Theme.chosen, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: Theme.lineWidth)
        }
    }

    private func dateOrderRow(column: CSVColumn, example: CSVImportDraft.DateExample) -> some View {
        let picker = CapsulePicker(
            [true, false],
            selection: Binding(
                get: { column.writing.isDayFirst },
                set: { draft.setDayFirst($0, for: column.id) })
        ) { isDayFirst in
            isDayFirst ? example.dayFirstLabel : example.monthFirstLabel
        }
        .dynamicTypeSize(...Theme.controlTypeLimit)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text("\(example.raw) is")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                picker
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("\(example.raw) is")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                picker
            }
        }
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
        // The app's switch style cannot draw inside a menu, which grays out lines.
        .toggleStyle(.automatic)
    }

    // MARK: Duplicates

    private func duplicatesCard(for base: SidebarNode) -> some View {
        let title = draft.duplicateCount == 1
            ? String(localized: "1 note is already in \(base.name)")
            : String(localized: "\(draft.duplicateCount) notes are already in \(base.name)")
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                if !draft.duplicateSamples.isEmpty {
                    Text("Same title: \(draft.duplicateSampleText)")
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Toggle(isOn: Binding(get: { draft.skipsExisting }, set: { isOn in
                    if isOn { draft.skipsExisting = true }
                })) {
                    Text("Skip Them")
                }
                .toggleStyle(.automatic)
                Toggle(isOn: Binding(get: { !draft.skipsExisting }, set: { isOn in
                    if isOn { draft.skipsExisting = false }
                })) {
                    Text("Add Them Too")
                }
                .toggleStyle(.automatic)
            } label: {
                HStack(spacing: 6) {
                    Text(draft.skipsExisting ? String(localized: "Skip Them") : String(localized: "Add Them Too"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.tertiaryText)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(Theme.chosen, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: Theme.lineWidth)
                }
            }
            .menuOrder(.fixed)
            .buttonStyle(.plain)
            .accessibilityLabel("Existing Notes")
            .accessibilityValue(draft.skipsExisting ? String(localized: "Skip Them") : String(localized: "Add Them Too"))
        }
        .padding(14)
        .cardBackground()
    }

    // MARK: Action

    private var primaryTitle: String {
        if draft.isNewBase { return String(localized: "Create Base") }
        let count = draft.notesToAdd
        return count == 1 ? String(localized: "Add 1 Note") : String(localized: "Add \(count) Notes")
    }

    private func confirm() {
        guard draft.canImport, !isWorking else { return }
        isWorking = true
        Task {
            if await model.importCSV(draft) {
                dismiss()
                // Back in the vault, where the toast says what was imported.
                model.showsSettings = false
            }
            isWorking = false
        }
    }
}

/// Pushed preview page showing one row at a time with arrows in the bar.
private struct CSVPreviewPage: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var nameWidth: CGFloat = 112
    let draft: CSVImportDraft

    var body: some View {
        let isStacked = typeSize.isAccessibilitySize
        let rowLayout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(draft.previewTitle)
                    .font(Theme.pageTitle)
                    .fixedSize(horizontal: false, vertical: true)

                if !draft.previewProperties.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(draft.previewProperties.enumerated()), id: \.element.id) { index, item in
                            if index > 0 {
                                Rectangle()
                                    .fill(Theme.border)
                                    .frame(height: Theme.lineWidth)
                                    .padding(.leading, 12)
                            }
                            rowLayout {
                                HStack(spacing: 6) {
                                    Image(systemName: item.field.symbol)
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.secondaryText)
                                        .frame(width: 18)
                                    Text(item.field.name)
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.secondaryText)
                                        .lineLimit(1)
                                }
                                .frame(width: isStacked ? nil : nameWidth, alignment: .leading)
                                valueView(for: item.field, value: item.value)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                        }
                    }
                    .cardBackground(Theme.blockRadius)
                }

                if !draft.previewNote.body.isEmpty {
                    Text(draft.previewNote.body)
                        .font(.body)
                        .foregroundStyle(Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin)
            .padding(.vertical, 16)
        }
        .background(Theme.page)
        .navigationTitle(String(localized: "Note \(draft.previewIndex + 1) of \(draft.rowCount)"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    draft.previousNote()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(draft.previewIndex == 0)
                .accessibilityLabel("Previous Note")

                Button {
                    draft.nextNote()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(draft.previewIndex + 1 >= draft.rowCount)
                .accessibilityLabel("Next Note")
            }
        }
    }

    @ViewBuilder
    private func valueView(for field: FieldDefinition, value: PropertyValue) -> some View {
        switch field.type {
        case .select:
            if let text = value.textValue {
                TagChip(tag: text, color: model.tagColor(text))
            }
        case .multiSelect:
            FlowLayout(spacing: 5, lineSpacing: 5) {
                ForEach(value.listValue, id: \.self) { tag in
                    TagChip(tag: tag, color: model.tagColor(tag))
                }
            }
        case .rating:
            if case .number = value {
                StarsView(value: value.stars, max: field.starCount, size: 15)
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
                    .font(.subheadline)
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
            .font(.subheadline)
            .foregroundStyle(Color.primary)
            .lineLimit(3)
    }
}

#if DEBUG
/// Opens `CSVImportSheet` directly for snapshots, optionally on its preview page.
struct CSVImportPresentation: Identifiable {
    let draft: CSVImportDraft
    let startsOnPreview: Bool
    var id: UUID { draft.id }
}
#endif
