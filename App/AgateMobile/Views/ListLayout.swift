import SwiftUI
import VaultKit

/// The List view: a note after the other, without a background, as on the
/// Mac: its picture, its title, and its fields under it, where a phone has
/// the room, at the size the view picks (`NoteRow`). With a checkbox field, each line starts with a round box; checked notes
/// go last, under "Done", which folds, or away when the view hides them. Grouped when the view has a
/// "group by" field.
struct ChecklistLayout: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let node: SidebarNode
    let view: ViewConfig
    let config: BaseConfig?
    let items: [BaseItem]
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    @State private var showsDone = true

    private var size: RowSize { view.rowSize ?? .large }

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
                        // A line as the others, not a section's header: it
                        // would stay where the tabs were once they rise.
                        GroupHeader(value: group.value, field: ViewEngine.field(groupBy, in: config), count: shown.count)
                            .padding(.top, 12)
                            .padding(.bottom, 2)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 0, leading: Theme.margin, bottom: 0, trailing: Theme.margin))
                        rows(shown)
                    }
                }
            } else {
                rows(items.filter { !isChecked($0) })
                let done = view.hideChecked == true ? [] : items.filter(isChecked)
                if !done.isEmpty {
                    doneHeader(done.count)
                    if showsDone { rows(done) }
                }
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
        .noteList()
    }

    /// Above the checked notes: a tap folds them.
    private func doneHeader(_ count: Int) -> some View {
        Button {
            withAnimation(Theme.motion) { showsDone.toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(showsDone ? 0 : -90))
                Text(verbatim: String(localized: "checklist.done", defaultValue: "Done", comment: "The group of checked items in a checklist"))
                    .font(.footnote.weight(.medium))
                Text(count, format: .number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.tertiaryText)
            }
            .foregroundStyle(Theme.secondaryText)
            .frame(maxWidth: .infinity, minHeight: Theme.buttonSize, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(showsDone ? Text("Expanded") : Text("Collapsed"))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 0, leading: Theme.margin, bottom: 0, trailing: Theme.margin))
    }

    private func rows(_ items: [BaseItem]) -> some View {
        // What a group's header says is not repeated under it.
        let picture = view.coverField(in: config)
        let fields = ShownFields.fields(for: view, config: config).filter { $0.id != picture && $0.id != view.groupBy }
        return ForEach(items) { item in
            row(item, fields: fields, picture: picture)
                .noteLine(item)
        }
    }

    private func row(_ item: BaseItem, fields: [FieldDefinition], picture: String?) -> some View {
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
                .disabled(!item.takesValues)
                .accessibilityLabel(Text(verbatim: checked ? String(localized: "Uncheck") : String(localized: "Check")))
            }

            let open = { router.open(.note(item.id)) }
            Button(action: open) {
                NoteRow(
                    item: item, fields: fields, image: picture.flatMap { image(of: item, in: $0) },
                    size: size, isChecked: checked, open: open)
            }
            .buttonStyle(.plain)
        }
        .frame(minHeight: size == .compact && !(fields.isEmpty && picture == nil) ? 68 : Theme.buttonSize)
    }

    /// The note's picture; none while it is on the web and web images are
    /// off, rather than an empty square.
    private func image(of item: BaseItem, in field: String) -> URL? {
        CoverSource.url(for: item, field: field, base: node.url, model: model, loadsWeb: loadsWebImages)
    }
}

extension View {
    /// A list of notes: their lines on the page itself.
    func noteList() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.vertical, 6, for: .scrollContent)
    }

    /// A note's line in a List, nothing but room between two, and what can
    /// be done with it under a swipe, or held.
    func noteLine(_ item: BaseItem) -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: Theme.margin, bottom: 0, trailing: Theme.margin))
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                ItemActionButtons(item: item, isSwipe: true)
            }
            .contextMenu { ItemActionButtons(item: item) }
    }
}
