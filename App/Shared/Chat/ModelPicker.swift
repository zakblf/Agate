import Foundation
import Observation
import VaultKit

/// The models the robot lists: what the chat's apps and providers offer,
/// those the filter and the search keep, and the row the arrows are on.
@MainActor
@Observable
final class ModelPicker {
    struct Option: Identifiable {
        let source: ModelSource
        let info: ChatModelInfo
        var id: ChatModelRef { ChatModelRef(provider: source.id, model: info.id) }
    }

    /// Options under one name: the starred ones, or those of a source.
    struct Section: Identifiable {
        let id: String
        var title: String?
        var options: [Option] = []
        /// Why the source could not tell its models.
        var problem: (source: ModelSource, why: String)?
    }

    enum Filter: CaseIterable {
        case all, favorites, app, api, local

        /// On iPhone, no app answers for another.
        #if os(macOS)
        static let shown = allCases
        #else
        static let shown = allCases.filter { $0 != .app }
        #endif

        var kind: ModelSource.Kind? {
            switch self {
            case .all, .favorites: nil
            case .app: .app
            case .api: .api
            case .local: .local
            }
        }
    }

    private(set) var isShown = false
    var query = "" {
        didSet { if query != oldValue { selectFirst() } }
    }
    var filter = Filter.all {
        didSet { if filter != oldValue { selectFirst() } }
    }
    /// The row lit: under the pointer, or where the arrows are.
    var selection: ChatModelRef?
    /// The row the arrows went to last, for the list to scroll to it.
    private(set) var reached: ChatModelRef?

    /// The starred ones first, then the others under what offers them.
    var sections: [Section] {
        let settings = AISettings.shared
        let text = query.trimmingCharacters(in: .whitespaces)
        var sources = settings.sources
        if let kind = filter.kind { sources.removeAll { $0.kind != kind } }
        var sections = sources.map { source in
            let isNamed = text.isEmpty || source.name.localizedStandardContains(text)
            let options = (settings.models[source.id] ?? [])
                .filter { isNamed || $0.name.localizedStandardContains(text) }
                .map { Option(source: source, info: $0) }
            let why = text.isEmpty && options.isEmpty ? settings.modelErrors[source.id] : nil
            return Section(id: source.id, title: source.name, options: options, problem: why.map { (source: source, why: $0) })
        }
        if filter.kind == nil {
            let known = Dictionary(sections.flatMap(\.options).map { ($0.id, $0) }) { first, _ in first }
            let starred = settings.favorites.compactMap { known[$0] }
            let favorites = Section(id: "favorites", title: filter == .all ? String(localized: "Favorites") : nil, options: starred)
            if filter == .favorites { return starred.isEmpty ? [] : [favorites] }
            let taken = Set(starred.map(\.id))
            for index in sections.indices { sections[index].options.removeAll { taken.contains($0.id) } }
            sections.insert(favorites, at: 0)
        }
        return sections.filter { !$0.options.isEmpty || $0.problem != nil }
    }

    func toggle() {
        if isShown {
            close()
        } else {
            query = ""
            filter = .all
            selection = AISettings.shared.model
            reached = selection
            isShown = true
        }
    }

    func close() {
        if isShown { isShown = false }
    }

    func move(_ step: Int) {
        selection = sections.flatMap(\.options).map(\.id).stepped(step, from: selection)
        reached = selection
    }

    /// The chat answers with the row the arrows are on.
    func pick() {
        if let selection, sections.contains(where: { $0.options.contains { $0.id == selection } }) {
            AISettings.shared.model = selection
        }
        close()
    }

    /// What was typed takes the first it finds; a filter alone, none.
    private func selectFirst() {
        selection = query.isEmpty ? nil : sections.first?.options.first?.id
        reached = selection
    }

    /// `xhigh` is the APIs' word, not the person's.
    static func title(ofEffort effort: String) -> String {
        switch effort {
        case "none": String(localized: "Off")
        case "minimal": String(localized: "Minimal")
        case "low": String(localized: "Low")
        case "medium": String(localized: "Medium")
        case "high": String(localized: "High")
        case "xhigh": String(localized: "Extra")
        case "max": String(localized: "Max")
        case "ultra": String(localized: "Ultra")
        default: effort.capitalized
        }
    }
}

extension Array where Element: Equatable {
    /// The one the arrows go to from `current`, past the last to the first;
    /// with none, the first or the last.
    func stepped(_ step: Int, from current: Element?) -> Element? {
        guard let current, let index = firstIndex(of: current) else { return step > 0 ? first : last }
        return self[(index + step + count) % count]
    }
}
