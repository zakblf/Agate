import SwiftUI
import VaultKit

// The Options, as on the Mac: a panel of glass under the button that
// opens it, one line for each setting, the pages sliding inside. A tap
// beside it closes it.

/// The panel over the whole app, open while `model.options` has a
/// subject. It hangs from the Options button, or from the view's tab held.
struct OptionsPanelHost: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// From the screen's edges.
    private static let margin: CGFloat = 12
    /// Under what it hangs from.
    private static let gap: CGFloat = 6
    private static let mostHeight: CGFloat = 560

    var body: some View {
        let options = model.options
        GeometryReader { screen in
            // Shorter with the keyboard up, which the safe area counts.
            let area = screen.frame(in: .global)
            let width = min(PanelLook.width, area.width - Self.margin * 2)
            let left = options.tab.map { min(max($0.minX - area.minX, Self.margin), area.width - width - Self.margin) }
                ?? area.width - width - Self.margin
            let top = options.tab.map { $0.maxY - area.minY + Self.gap } ?? Theme.buttonSize + Self.gap
            // It grows out of what it hangs from.
            let anchor = options.tab.map { UnitPoint(x: min(max(($0.midX - area.minX - left) / width, 0), 1), y: 0) } ?? .topTrailing
            ZStack(alignment: .topLeading) {
                if let subject = options.subject {
                    // Clear, it would let the taps through.
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture { options.close() }
                        .accessibilityLabel("Close")
                        .accessibilityAddTraits(.isButton)
                    OptionsPanelView(subject: subject, most: min(Self.mostHeight, area.height - top - Self.margin))
                        .frame(width: width)
                        .alignmentGuide(.leading) { _ in -left }
                        .alignmentGuide(.top) { _ in -top }
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.3, anchor: anchor)))
                }
            }
            .frame(width: area.width, height: area.height, alignment: .topLeading)
            .animation(options.isOpen ? Theme.motion : Theme.settle, value: options.subject)
        }
    }
}

/// The glass, and the page the panel is at.
private struct OptionsPanelView: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let subject: OptionsPanel.Subject
    /// As tall as it can get.
    let most: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PanelLook.radius, style: .continuous)
        // One page over the other while one slides in.
        ZStack(alignment: .topLeading) {
            switch subject {
            case .home:
                PanelPage(most: most) { HomeOptions() }
            case .base(let id):
                basePage(id)
            }
        }
        .animation(reduceMotion ? nil : Theme.slide, value: model.options.path)
        .font(PanelLook.font)
        .dynamicTypeSize(...Theme.cardTypeLimit)
        .clipShape(shape)
        // A veil of the page, so what is behind does not cross the words.
        .background(Theme.page.opacity(0.45), in: shape)
        .glassEffect(.regular, in: shape)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { model.options.close() }
    }

    @ViewBuilder
    private func basePage(_ id: String) -> some View {
        let options = model.options
        if let node = model.node(id: id) {
            // One behind a padlock can only be unlocked or thrown away.
            let path = model.canOpen(node) ? options.path : [.root]
            let page = path.last ?? .root
            PanelPage(back: path.count > 1 ? title(of: page, in: node) : nil, most: most, scrolls: page != .icon && page != .viewIcon) {
                OptionsPageContent(node: node, page: page)
            }
            .id(page)
            // The page left goes at once, not faded: one fading kept its
            // controls over the top of the page come in.
            .transition(.asymmetric(
                insertion: .offset(x: options.wentBack ? -Theme.slideDistance : Theme.slideDistance).combined(with: .opacity),
                removal: .identity))
        } else {
            // Moved or deleted meanwhile.
            Color.clear
                .frame(height: PanelLook.lineHeight)
                .onAppear { options.close() }
        }
    }

    private func title(of page: OptionsPage, in node: SidebarNode) -> String {
        let config = model.config(of: node)
        return switch page {
        case .root: String(localized: "Options")
        case .views: String(localized: "Views")
        case .newView: String(localized: "New View")
        case .view: model.currentView(of: node).name
        case .viewIcon: String(localized: "Icon")
        case .layout: String(localized: "Layout")
        case .coverFormat: String(localized: "Cover Format")
        case .fieldStyle: String(localized: "Field Style")
        case .fields: String(localized: "Visible Fields")
        case .filter: String(localized: "Filter")
        case .filterRule: String(localized: "Filter By")
        case .filterField: String(localized: "Field")
        case .sort: String(localized: "Sort")
        case .sortRule: String(localized: "Sort By")
        case .choice(let choice): choice.title
        case .baseFields: String(localized: "Fields")
        case .field(let id): config?.field(id)?.name ?? String(localized: "Field")
        case .fieldType: String(localized: "Type")
        case .template: String(localized: "Templates")
        case .templateEditor(let id): config?.templates.first { $0.id == id }?.name ?? String(localized: "Template")
        case .category: String(localized: "Collection")
        case .icon: String(localized: "Icon & Color")
        }
    }
}

/// A page: its way back and its name, once past the first, then its
/// lines, which scroll when there are too many.
private struct PanelPage<Content: View>: View {
    @Environment(MobileModel.self) private var model
    /// The page's name, when there is a page before it.
    var back: String?
    let most: CGFloat
    /// The icons scroll on their own, under their search.
    var scrolls = true
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let back {
                PanelBackHeader(title: back) { model.options.back() }
                    .padding(.top, PanelLook.inset)
            }
            let room = max(most - (back == nil ? 0 : PanelLook.lineHeight + PanelLook.inset), PanelLook.lineHeight)
            if scrolls {
                HugsContent(most: room) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) { content }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, back == nil ? PanelLook.inset : 0)
                            .padding(.bottom, PanelLook.inset)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollEdgeEffectHidden(true, for: .all)
                    .scrollDismissesKeyboard(.interactively)
                }
            } else {
                content
                    .frame(height: min(room, 460))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// A scroll view as tall as what it holds, up to `most`.
private struct HugsContent: Layout {
    let most: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let size = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? size.width, height: min(size.height, most))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// A page's lines, about the base and its open view as they are.
private struct OptionsPageContent: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let page: OptionsPage

    var body: some View {
        let view = model.currentView(of: node)
        let config = model.config(of: node)
        switch page {
        case .root: BaseOptions(node: node)
        case .views: ViewsPage(node: node)
        case .newView: NewViewPage(node: node)
        case .view: ViewPage(node: node, view: view)
        case .viewIcon: ViewIconPage(node: node, view: view)
        case .layout: LayoutPage(node: node, view: view)
        case .coverFormat: CoverFormatPage(node: node, view: view)
        case .fieldStyle: FieldStylePage(node: node, view: view)
        case .fields: FieldsPage(node: node, view: view)
        case .filter: FilterPage(node: node, view: view)
        case .filterRule(let index): FilterRulePage(node: node, view: view, index: index)
        case .filterField(let index): FilterFieldPage(node: node, view: view, index: index)
        case .sort: SortPage(node: node, view: view)
        case .sortRule(let index): SortRulePage(node: node, view: view, index: index)
        case .choice(let choice): ChoicePage(node: node, view: view, choice: choice)
        case .baseFields: BaseFieldsPage(node: node)
        case .field(let id):
            if let field = config?.field(id) {
                FieldPage(node: node, field: field)
            } else {
                PanelGone()
            }
        case .fieldType(let id):
            if let field = config?.field(id) {
                FieldTypePage(node: node, field: field)
            } else {
                PanelGone()
            }
        case .template: TemplatesPage(node: node)
        case .templateEditor(let id):
            if config?.templates.contains(where: { $0.id == id }) == true {
                TemplateEditorPage(node: node, id: id)
            } else {
                PanelGone()
            }
        case .category: CategoryPage(node: node)
        case .icon: BaseIconPicker(baseID: node.id, isInPanel: true)
        }
    }
}

/// What a page was about was removed meanwhile, here or elsewhere: back to
/// the page before.
struct PanelGone: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        Color.clear
            .frame(height: 1)
            .onAppear { model.options.back() }
    }
}
