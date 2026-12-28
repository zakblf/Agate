import Foundation

/// Which fields a view shows besides the title, the same on the Mac and
/// the iPhone: the ones it lists, or what its layout shows by default.
public enum ShownFields {
    /// The start of a note's text, which cards show and move as a field.
    /// Its id is no property's: YAML gives none a name in "@".
    public static let content = FieldDefinition(id: "@content", name: L10n.string("Content"), type: .text)

    public static func ids(for view: ViewConfig, config: BaseConfig?) -> [String] {
        var ids: [String]
        if let show = view.show {
            ids = show
        } else {
            let own = (config?.fields ?? []).map(\.id)
            switch view.type {
            case .list:
                ids = ["modified"]
            case .table:
                // The cover is beside the title.
                let cover = view.cover ?? config?.firstImageField
                ids = own.filter { $0 != cover }
            case .cards:
                ids = Array(own.filter { $0 != view.cover && $0 != view.groupBy }.prefix(3))
            }
        }
        ids.removeAll { $0 == "title" }
        if view.type != .cards || view.showsContent == false {
            ids.removeAll { $0 == content.id }
        } else if !ids.contains(content.id) {
            // Right under the title until it is moved.
            ids.insert(content.id, at: 0)
        }
        return ids
    }

    public static func fields(for view: ViewConfig, config: BaseConfig?) -> [FieldDefinition] {
        ids(for: view, config: config).map { $0 == content.id ? content : ViewEngine.field($0, in: config) }
    }

    /// The fields a view hides, in the order it can show them: the text on
    /// cards, the base's own, then the creation and modification dates.
    public static func hidden(for view: ViewConfig, config: BaseConfig?) -> [FieldDefinition] {
        let shown = Set(ids(for: view, config: config))
        return ((view.type == .cards ? [content] : []) + ViewEngine.allFields(config))
            .filter { $0.id != "title" && !shown.contains($0.id) }
    }
}

extension ViewConfig {
    /// Shows a field in the view, or hides it.
    public mutating func toggleShown(_ field: String, config: BaseConfig?) {
        var ids = ShownFields.ids(for: self, config: config)
        if ids.contains(field) {
            ids.removeAll { $0 == field }
        } else {
            ids.append(field)
        }
        setShown(ids)
    }

    /// Shows these fields, in this order. Older builds know the text on
    /// cards by `showsContent` alone.
    public mutating func setShown(_ ids: [String]) {
        show = ids
        if type == .cards { showsContent = ids.contains(ShownFields.content.id) ? nil : false }
    }
}
