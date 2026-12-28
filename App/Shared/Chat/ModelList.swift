import SwiftUI
import VaultKit

/// The models on one panel of glass over the robot: a search, a filter by
/// where they come from, the models, then how hard the one in use thinks.
/// A click or a tap picks a model and leaves the panel, for its effort;
/// Return picks it and closes.
struct ModelList: View {
    @Bindable var picker: ModelPicker
    let room: CGSize
    @Namespace private var namespace

    #if os(macOS)
    private static let mostHeight: CGFloat = 306
    #else
    private static let mostHeight: CGFloat = 330
    /// What is around the models: the search, the filter and the effort.
    private static let around = GlassRows.searchHeight + (GlassRows.rowHeight + GlassRows.padding) * 2 + GlassRows.padding * 3
    #endif

    /// Less over a keyboard.
    private var mostHeight: CGFloat {
        #if os(macOS)
        return Self.mostHeight
        #else
        return max(GlassRows.rowHeight * 2, min(Self.mostHeight, room.height - Self.around))
        #endif
    }

    var body: some View {
        let sections = picker.sections
        VStack(spacing: GlassRows.padding) {
            GlassSearch(prompt: String(localized: "Search Models"), text: $picker.query,
                        move: picker.move, pick: picker.pick, close: picker.close)
            filters
            list(sections)
            if let model = AISettings.shared.model, let info = AISettings.shared.info(of: model), info.efforts.count > 1 {
                EffortSlider(model: model, info: info)
            }
        }
        .glassMenuPanel(width: min(GlassRows.searchWidth, room.width), radius: GlassRows.searchRadius)
        #if os(macOS)
        .background(OutsideEvents(close: picker.close))
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Models"))
    }

    // MARK: Filter

    private var filters: some View {
        HStack(spacing: 2) {
            ForEach(ModelPicker.Filter.shown, id: \.self) { filter in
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
                .font(GlassRows.font)
                .foregroundStyle(Theme.tertiaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 80)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(sections) { section in
                            if let title = section.title {
                                Text(title).glassMenuTitle()
                            }
                            ForEach(section.options) { ModelRow(picker: picker, option: $0, isInFavorites: section.id == "favorites") }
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
                .frame(height: min(Self.height(of: sections), mostHeight))
                .onAppear {
                    if let reached = picker.reached { proxy.scrollTo(reached, anchor: .center) }
                }
                .onChange(of: picker.reached) {
                    if let reached = picker.reached { proxy.scrollTo(reached) }
                }
            }
        }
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
            height + CGFloat(section.options.count + (section.problem == nil ? 0 : 1)) * GlassRows.rowHeight
                + (section.title == nil ? 0 : GlassRows.titleHeight)
        }
    }
}

/// A model. On its own, so that the pointer over it draws the rows again,
/// not the list, which sorts every model.
private struct ModelRow: View {
    let picker: ModelPicker
    let option: ModelPicker.Option
    let isInFavorites: Bool

    var body: some View {
        let settings = AISettings.shared
        let isUsed = settings.model == option.id
        let isLit = option.id == picker.selection
        let isStarred = settings.favorites.contains(option.id)
        // Under Favorites, all of them have it.
        let showsStar = isLit || isStarred && !isInFavorites
        let star = isStarred ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites")
        HStack(spacing: 12) {
            ModelLogo(source: option.source, size: 20, showsKind: true)
            Text(option.info.name)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if showsStar {
                RowButton(symbol: isStarred ? "star.fill" : "star", help: star) {
                    withAnimation(Theme.quick) { settings.toggleFavorite(option.id) }
                }
            }
            if isUsed {
                Image(systemName: "checkmark")
                    .font(Theme.chatSmall.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .glassMenuRow(isLit: isLit, endsWithButton: !isUsed && showsStar)
        .onHover { if $0 { picker.selection = option.id } }
        .onTapGesture {
            settings.model = option.id
            picker.selection = option.id
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isUsed ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { settings.model = option.id }
        .accessibilityAction(named: Text(star)) { settings.toggleFavorite(option.id) }
    }
}

private struct FilterButton: View {
    let filter: ModelPicker.Filter
    let isOn: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var isHovered = false

    #if os(macOS)
    private static let height: CGFloat = 30
    private static let symbol: CGFloat = 19
    #else
    private static let height: CGFloat = 40
    private static let symbol: CGFloat = 23
    #endif

    var body: some View {
        Button(action: action) {
            Group {
                if let kind = filter.kind {
                    KindSymbol(kind: kind, size: Self.symbol, isLight: true)
                } else if filter == .favorites {
                    Image(systemName: "star")
                        .font(Theme.chat)
                } else {
                    Text(title)
                        .font(Theme.chatControl.weight(.medium))
                }
            }
            .foregroundStyle(isOn ? Color.primary : Theme.secondaryText)
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .background {
                let shape = RoundedRectangle(cornerRadius: GlassRows.radius - GlassRows.padding, style: .continuous)
                if isOn {
                    shape.fill(GlassRows.chosen).matchedGeometryEffect(id: "filter", in: namespace)
                } else if isHovered {
                    shape.fill(GlassRows.hover)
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
