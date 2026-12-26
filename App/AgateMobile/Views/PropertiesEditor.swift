import PhotosUI
import SwiftUI
import UIKit
import VaultKit

/// The properties at the top of a note: the base's fields, then any other
/// key the note's frontmatter has, so nothing in the file is lost. Each
/// change is written to the frontmatter. Those the base hides wait under
/// the others, a tap away; Edit Properties, in the note's More menu, puts
/// them in order and says which show.
struct PropertiesEditor: View {
    @Environment(MobileModel.self) private var model
    @Bindable var document: NoteDocument
    let config: BaseConfig?
    /// How tall the box grows before it scrolls; nil grows with its rows.
    var maxHeight: CGFloat? = 230
    /// The note's path in the vault, which gives its dates; nil for none.
    var path: String?
    /// The Image field shown as the note's banner, left out of the rows.
    var banner: String?
    /// When a new note was made, for its dates until its base lists it.
    var made: Date?

    /// The note as its base lists it, with when it was modified and made.
    private var item: BaseItem? {
        path.flatMap(model.item(atPath:))
    }

    /// The note's dates and the base's fields, in the order its base keeps:
    /// the dates only when the note is known. None for a note in no base:
    /// they come with it.
    private var properties: [FieldDefinition] {
        if let path, model.isInNoBase(path) { return [] }
        let config = config ?? BaseConfig()
        return config.noteProperties
            .filter { $0 != banner && (item != nil || made != nil || !BaseConfig.noteDates.contains($0)) }
            .map { config.noteField($0) }
    }

    /// Those the note hides, shown at a tap under the others.
    private var hidden: [FieldDefinition] {
        properties.filter { config?.isHidden($0.id) ?? false }
    }

    private var fields: [FieldDefinition] {
        let own = properties.filter { !(config?.isHidden($0.id) ?? false) }
        let known = Set((config?.fields ?? []).map(\.id) + ["created", BannerPosition.key])
        let extra = document.note.frontmatter.properties
            .filter { !known.contains($0.key) }
            .map(\.impliedField)
        return own + extra
    }

    var body: some View {
        PropertyRows(
            fields: fields,
            value: { document.note.frontmatter[$0] },
            set: { id, value in document.setProperty(id, value) },
            fixed: dateLabel,
            maxHeight: maxHeight,
            hidden: hidden,
            foldsEmpty: true,
            isFlat: true)
        .environment(\.imageFieldBase, imageBase)
        .environment(\.showAsBanner, showAsBanner)
    }

    /// Shows an Image field across the top of the base's notes: none for a
    /// value the base has no field for.
    private var showAsBanner: ((String) -> Void)? {
        guard let path, let config, imageBase != nil else { return nil }
        let pictures = Set(config.pictureFields.map(\.id))
        return { id in
            guard pictures.contains(id) else { return }
            Task { await model.updateNoteProperties(forItemAt: path) { $0.showAsBanner(id) } }
        }
    }

    /// When the note was modified or made, shown and never typed.
    private func dateLabel(_ id: String) -> String? {
        guard BaseConfig.noteDates.contains(id), let date = (id == "created" ? item?.created : item?.modified) ?? made else { return nil }
        return date
            .formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    /// Where a picked image goes: none in an encrypted note or base.
    private var imageBase: URL? {
        let base = document.url.deletingLastPathComponent()
        return document.lockID == nil && base.pathExtension != VaultLayout.lockedBaseExtension ? base : nil
    }
}

/// The values of a PDF or an image, kept beside it in `base.json`: the
/// same rows as a note's, its dates and the base's fields, those hidden a
/// tap away, then any other value it has.
struct FileProperties: View {
    @Environment(MobileModel.self) private var model
    let item: BaseItem
    let config: BaseConfig?
    /// How tall the box grows before it scrolls; nil grows with its rows.
    var maxHeight: CGFloat? = 230

    /// The item as the base holds it now, with the values just set.
    private var current: BaseItem {
        model.item(atPath: item.id) ?? item
    }

    private var properties: [FieldDefinition] {
        let config = config ?? BaseConfig()
        return config.noteProperties.map { ViewEngine.field($0, in: config) }
    }

    private var hidden: [FieldDefinition] {
        properties.filter { config?.isHidden($0.id) ?? false }
    }

    private var fields: [FieldDefinition] {
        let own = properties.filter { !(config?.isHidden($0.id) ?? false) }
        var known = Set((config?.fields ?? []).map(\.id) + ["created"])
        var extra: [FieldDefinition] = []
        if !current.tags.isEmpty, !known.contains("tags") {
            extra.append(FieldDefinition(id: "tags", name: "tags", type: .multiSelect))
        }
        known.insert("tags")
        for property in current.properties.properties where !known.contains(property.key) {
            if case .list = property.value {
                extra.append(FieldDefinition(id: property.key, name: property.key, type: .multiSelect))
            } else {
                extra.append(FieldDefinition(id: property.key, name: property.key, type: .text))
            }
        }
        return own + extra
    }

    var body: some View {
        PropertyRows(
            fields: fields,
            value: { ViewEngine.value(of: current, field: $0) },
            set: { id, value in Task { await model.setValue(value, field: id, for: current) } },
            fixed: dateLabel,
            maxHeight: maxHeight,
            hidden: hidden,
            foldsEmpty: true,
            isFlat: true)
        // A picked photo goes next to the file, unless it is sealed.
        .environment(\.imageFieldBase, item.isLocked ? nil : item.url.deletingLastPathComponent())
    }

    /// When the file was modified or added, shown and never typed.
    private func dateLabel(_ id: String) -> String? {
        guard BaseConfig.noteDates.contains(id) else { return nil }
        return (id == "created" ? current.created : current.modified)
            .formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }
}

/// A note's properties in the order its base's notes show them, dragged
/// into another, each with whether the notes show it: the base's fields,
/// and when a note was modified and made.
struct FieldsOrderSheet: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let path: String

    var body: some View {
        let config = model.config(forItemAt: path) ?? BaseConfig()
        let ids = config.noteProperties
        NavigationStack {
            List {
                bannerSection(config)
                Section {
                    ForEach(ids, id: \.self) { id in
                        let field = ViewEngine.field(id, in: config)
                        LabeledContent {
                            eye(id, isHidden: config.isHidden(id))
                        } label: {
                            Label(field.name, systemImage: field.type.symbol)
                                .labelStyle(.row)
                        }
                    }
                    .onMove { source, destination in
                        var moved = ids
                        moved.move(fromOffsets: source, toOffset: destination)
                        let order = moved
                        Task { await model.updateNoteProperties(forItemAt: path) { $0.setNoteProperties(order) } }
                    }
                } footer: {
                    Text("For every note of the base. Hidden properties stay a tap away under the others.")
                }
                .listRowBackground(Theme.card)
            }
            .environment(\.editMode, .constant(.active))
            .pageBackground()
            .navigationTitle("Properties")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    CloseButton { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Which picture goes across the top of the base's notes, when it has
    /// an Image field.
    @ViewBuilder
    private func bannerSection(_ config: BaseConfig) -> some View {
        let images = config.pictureFields.filter { !$0.isHidden }
        if !images.isEmpty {
            Section {
                Picker("Banner", selection: Binding(
                    get: { config.bannerField ?? BaseConfig.noBanner },
                    set: { id in Task { await model.updateNoteProperties(forItemAt: path) { $0.banner = id } } })
                ) {
                    ForEach(images) { Text($0.name).tag($0.id) }
                    Text("None").tag(BaseConfig.noBanner)
                }
                if config.bannerField != nil {
                    Picker("Image Size", selection: Binding(
                        get: { config.bannerFills },
                        set: { fills in Task { await model.updateNoteProperties(forItemAt: path) { $0.bannerFills = fills } } })
                    ) {
                        Text("Whole Image").tag(false)
                        Text("Fill Width").tag(true)
                    }
                }
            } footer: {
                Text("The image across the top of every note of the base.")
            }
            .listRowBackground(Theme.card)
        }
    }

    /// The eye beside a property: a tap hides it from the base's notes, or
    /// shows it again.
    private func eye(_ id: String, isHidden: Bool) -> some View {
        let visibility: FieldVisibility = isHidden ? .never : .always
        return Button {
            Task { await model.updateNoteProperties(forItemAt: path) { $0.setHidden(!isHidden, id) } }
        } label: {
            Image(systemName: visibility.symbol)
                .foregroundStyle(isHidden ? Theme.tertiaryText : Theme.secondaryText)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 32, alignment: .trailing)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(visibility.actionTitle)
    }
}

extension FieldSupport {
    /// The open vault's, through the app's model.
    init(_ model: MobileModel) {
        self.init(
            tagColor: { model.tagColor($0) },
            imageURL: { model.imageURL(for: $0, in: $1) },
            importImage: { await model.importImage($0, extension: $1, into: $2) })
    }
}
