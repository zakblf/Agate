import SwiftUI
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
        let ids = sections.flatMap(\.options).map(\.id)
        guard !ids.isEmpty else { return }
        if let index = selection.flatMap({ ids.firstIndex(of: $0) }) {
            selection = ids[(index + step + ids.count) % ids.count]
        } else {
            selection = step > 0 ? ids.first : ids.last
        }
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
}

/// The models on one panel of glass over the robot: a search, a filter by
/// where they come from, the models, then how hard the one in use thinks.
/// A click picks a model and leaves the panel, for its effort; Return picks
/// it and closes.
struct ModelList: View {
    @Bindable var picker: ModelPicker
    var width: CGFloat = ModelList.width
    @Namespace private var namespace

    static let width: CGFloat = 336
    private static let radius = GlassSearch.height / 2 + GlassMenu.padding
    private static let rowHeight = GlassMenu.rowHeight
    private static let titleHeight: CGFloat = 28
    private static let mostHeight: CGFloat = 306

    var body: some View {
        let sections = picker.sections
        VStack(spacing: GlassMenu.padding) {
            GlassSearch(prompt: String(localized: "Search Models"), text: $picker.query,
                        move: picker.move, pick: picker.pick, close: picker.close)
            filters
            list(sections)
            if let model = AISettings.shared.model, let info = AISettings.shared.info(of: model), !info.efforts.isEmpty {
                EffortPicker(model: model, info: info)
            }
        }
        .glassMenuPanel(width: width, radius: Self.radius)
        .background(OutsideEvents(close: picker.close))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Models"))
    }

    // MARK: Filter

    private var filters: some View {
        HStack(spacing: 2) {
            ForEach(ModelPicker.Filter.allCases, id: \.self) { filter in
                FilterButton(filter: filter, isOn: picker.filter == filter, namespace: namespace) {
                    withAnimation(Theme.motion) { picker.filter = filter }
                }
            }
        }
    }

    // MARK: Models

    @ViewBuilder
    private func list(_ sections: [ModelPicker.Section]) -> some View {
        if sections.isEmpty {
            Text(emptiness)
                .font(.system(size: 13))
                .foregroundStyle(Theme.tertiaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 80)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(sections) { section in
                            if let title = section.title {
                                Text(title)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Theme.tertiaryText)
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 4)
                                    .frame(height: Self.titleHeight, alignment: .bottomLeading)
                            }
                            ForEach(section.options) { row($0, isInFavorites: section.id == "favorites") }
                            if let problem = section.problem {
                                HStack(spacing: 12) {
                                    ModelLogo(source: problem.source, size: 20, showsKind: true)
                                    Text("Can't Reach \(problem.source.name)")
                                        .foregroundStyle(Theme.tertiaryText)
                                }
                                .glassMenuRow(isLit: false)
                                .help(problem.why)
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(Self.height(of: sections), Self.mostHeight))
                .onAppear {
                    if let reached = picker.reached { proxy.scrollTo(reached, anchor: .center) }
                }
                .onChange(of: picker.reached) {
                    if let reached = picker.reached { proxy.scrollTo(reached) }
                }
            }
        }
    }

    private func row(_ option: ModelPicker.Option, isInFavorites: Bool) -> some View {
        let settings = AISettings.shared
        let isUsed = settings.model == option.id
        let isLit = option.id == picker.selection
        let isStarred = settings.favorites.contains(option.id)
        let star = isStarred ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites")
        return HStack(spacing: 12) {
            ModelLogo(source: option.source, size: 20, showsKind: true)
            Text(option.info.name)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            // Under Favorites, all of them have it.
            if isLit || isStarred && !isInFavorites {
                Button {
                    withAnimation(Theme.quick) { settings.toggleFavorite(option.id) }
                } label: {
                    Image(systemName: isStarred ? "star.fill" : "star")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 22, height: 26)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(star)
            }
            if isUsed {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .glassMenuRow(isLit: isLit)
        .onHover { if $0 { picker.selection = option.id } }
        .onTapGesture { settings.model = option.id }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isUsed ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { settings.model = option.id }
        .accessibilityAction(named: Text(star)) { settings.toggleFavorite(option.id) }
        .id(option.id)
    }

    private var emptiness: String {
        if !picker.query.isEmpty { return String(localized: "No Results") }
        return switch picker.filter {
        case .favorites: String(localized: "Star a Model to Find It Here")
        case .app: String(localized: "No Apps. Add One in Settings › AI.")
        case .api: String(localized: "No API Keys. Add One in Settings › AI.")
        case .local: String(localized: "No Local Models. Add a Server in Settings › AI.")
        case .all: String(localized: "No Models")
        }
    }

    private static func height(of sections: [ModelPicker.Section]) -> CGFloat {
        sections.reduce(0) { height, section in
            height + CGFloat(section.options.count + (section.problem == nil ? 0 : 1)) * rowHeight + (section.title == nil ? 0 : titleHeight)
        }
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

private struct FilterButton: View {
    let filter: ModelPicker.Filter
    let isOn: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Group {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 13.5))
                } else {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                }
            }
            .foregroundStyle(isOn ? .primary : .secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background {
                let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                if isOn {
                    shape.fill(Theme.fill).matchedGeometryEffect(id: "filter", in: namespace)
                } else if isHovered {
                    shape.fill(Theme.fill.opacity(0.5))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var symbol: String? {
        switch filter {
        case .all: nil
        case .favorites: "star"
        case .app: "apple.terminal"
        case .api: "key"
        case .local: "cpu"
        }
    }

    private var title: String {
        switch filter {
        case .all: String(localized: "All")
        case .favorites: String(localized: "Favorites")
        case .app: String(localized: "Apps on This Mac")
        case .api: String(localized: "API Keys")
        case .local: String(localized: "Local Models")
        }
    }
}

/// How hard the model in use thinks, all its levels side by side. None is
/// chosen until the person picks one, unless the model says its own; the
/// one picked, clicked again, goes back to that.
private struct EffortPicker: View {
    let model: ChatModelRef
    let info: ChatModelInfo
    @Namespace private var namespace

    var body: some View {
        let settings = AISettings.shared
        let picked = settings.effort(of: model)
        let shown = picked ?? info.defaultEffort
        SegmentLayout {
            ForEach(info.efforts, id: \.self) { effort in
                let isOn = effort == shown
                Button {
                    withAnimation(Theme.motion) { settings.setEffort(effort == picked ? nil : effort, of: model) }
                } label: {
                    Text(ModelList.title(ofEffort: effort))
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                        .foregroundStyle(isOn ? .primary : .secondary)
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .frame(height: 28)
                        .background {
                            if isOn { ChosenPill().matchedGeometryEffect(id: "effort", in: namespace) }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.fill, in: .capsule)
        .help(String(localized: "How hard \(info.name) thinks before it answers"))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Effort"))
        // Another model has its own levels: they don't slide to its.
        .id(model)
    }
}

/// Segments in a row, all as wide while their names fit; else each as wide
/// as its name, with an equal share of what is left. Codex has up to seven.
private struct SegmentLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = sizes.reduce(0) { $0 + $1.width }
        return CGSize(width: proposal.width ?? width, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        guard let widest = widths.max() else { return }
        let share = bounds.width / CGFloat(widths.count)
        if widest <= share {
            widths = widths.map { _ in share }
        } else {
            let rest = (bounds.width - widths.reduce(0, +)) / CGFloat(widths.count)
            widths = widths.map { max(0, $0 + rest) }
        }
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width
        }
    }
}
