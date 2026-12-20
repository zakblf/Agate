import Foundation
import Observation

/// The notes of one base, and what each of its views shows, computed once
/// per change of the notes or of the base's settings.
@MainActor
@Observable
public final class BaseContent {
    public let id: String
    public private(set) var items: [BaseItem] = []
    /// False until the notes were read once; an empty base is loaded too.
    public private(set) var isLoaded = false

    /// Bumped by every change, so a background read that started before a
    /// newer change does not undo it.
    @ObservationIgnored private(set) var stamp = 0
    /// The base's fields the cached results were made with: filters,
    /// sorts and groups read only the fields' types and options, so a
    /// column's width or a view's icon keeps them.
    @ObservationIgnored private var cacheFields: [FieldDefinition]?
    @ObservationIgnored private var visible: [Query: [BaseItem]] = [:]
    @ObservationIgnored private var grouped: [GroupKey: [ItemGroup]] = [:]

    /// What of a view its notes depend on.
    private struct Query: Hashable {
        var filter: [FilterRule]?
        var sort: [SortRule]?

        init(_ view: ViewConfig) {
            filter = view.filter
            sort = view.sort
        }
    }

    private struct GroupKey: Hashable {
        var query: Query
        var field: String
        var includeEmptyOptions: Bool
    }

    init(id: String) {
        self.id = id
    }

    /// The notes `view` shows: filtered and sorted.
    public func visibleItems(_ view: ViewConfig, config: BaseConfig?) -> [BaseItem] {
        let items = self.items
        resetCachesIfNeeded(config)
        let query = Query(view)
        if let cached = visible[query] { return cached }
        let result = Perf.measure("Apply view") { ViewEngine.apply(view, to: items, config: config) }
        visible[query] = result
        return result
    }

    /// The notes `view` shows, split by the value of `field`.
    public func groups(_ view: ViewConfig, by field: String, config: BaseConfig?, includeEmptyOptions: Bool = true) -> [ItemGroup] {
        let items = visibleItems(view, config: config)
        let key = GroupKey(query: Query(view), field: field, includeEmptyOptions: includeEmptyOptions)
        if let cached = grouped[key] { return cached }
        let result = Perf.measure("Group view") {
            ViewEngine.groups(items, by: field, config: config, includeEmptyOptions: includeEmptyOptions)
        }
        grouped[key] = result
        return result
    }

    func set(_ new: [BaseItem]) {
        stamp &+= 1
        if !isLoaded { isLoaded = true }
        guard new != items else { return }
        items = new
        clearCaches()
    }

    /// Puts a changed note in place, or adds it first; for a change the
    /// app makes itself and shows before the file is read back.
    public func replace(_ item: BaseItem) {
        stamp &+= 1
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            guard items[index] != item else { return }
            items[index] = item
        } else {
            items.insert(item, at: 0)
        }
        clearCaches()
    }

    /// Puts a renamed or moved note in the place of the one it was, so it
    /// keeps its row while the file is read back.
    func replace(_ id: String, with item: BaseItem) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return replace(item) }
        stamp &+= 1
        guard items[index] != item else { return }
        items[index] = item
        clearCaches()
    }

    func remove(id: String) {
        stamp &+= 1
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: index)
        clearCaches()
    }

    func clear() {
        stamp &+= 1
        items = []
        isLoaded = false
        clearCaches()
    }

    private func resetCachesIfNeeded(_ config: BaseConfig?) {
        let fields = config?.fields
        if fields != cacheFields {
            cacheFields = fields
            clearCaches()
        }
    }

    /// Lets go of the views worked out, memory and all; each is worked out
    /// again the next time it shows.
    func dropCaches() {
        visible = [:]
        grouped = [:]
    }

    private func clearCaches() {
        visible.removeAll(keepingCapacity: true)
        grouped.removeAll(keepingCapacity: true)
    }
}
