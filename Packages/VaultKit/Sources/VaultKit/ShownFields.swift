import Foundation

/// Which fields a view shows besides the title, the same on the Mac and
/// the iPhone: the ones it lists, or what its layout shows by default.
public enum ShownFields {
    public static func ids(for view: ViewConfig, config: BaseConfig?) -> [String] {
        let ids: [String]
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
        return ids.filter { $0 != "title" }
    }

    public static func fields(for view: ViewConfig, config: BaseConfig?) -> [FieldDefinition] {
        ids(for: view, config: config).map { ViewEngine.field($0, in: config) }
    }

    /// The fields a view can show: the base's own, then the creation and
    /// modification dates.
    public static func candidates(config: BaseConfig?) -> [FieldDefinition] {
        ViewEngine.allFields(config).filter { $0.id != "title" }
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
        show = ids
    }
}
