import AppKit
import SwiftUI
import VaultKit

// The bubble under the toolbar's Options button, as the iPhone's sheet of
// options: a base's settings, those of Home or of Recent. A line with a
// chevron opens its own page, which the chevron at the top leaves. The
// window keeps the pages open, so a menu item or a command can open the
// bubble at one of them.

/// A page of Options.
enum OptionsPage: Hashable {
    /// The base's settings; on Home and on Recent, theirs.
    case root
    /// The base's views, to open, move or add one.
    case views
    /// The open view's settings.
    case view
    /// The fields the view shows, in order, then the base's others.
    case fields
    case filter
    case sort
    case viewIcon
    /// The base's fields, to open one or make a new one.
    case baseFields
    /// One field of the base, by id: its name, type and options.
    case baseField(String)
    /// What new notes of the base can start from.
    case template
    /// One template of the base, by id.
    case templateEditor(String)
    case icon
    /// What a line can be.
    case choice(OptionsChoice)

    /// The page's name, at its top.
    @MainActor
    func title(in window: WindowModel) -> String {
        let base = window.selectedBase
        switch self {
        case .root: return String(localized: "Options")
        case .views: return String(localized: "Views")
        case .view: return window.currentView?.name ?? String(localized: "View")
        case .fields: return String(localized: "Visible Fields")
        case .filter: return String(localized: "Filter")
        case .sort: return String(localized: "Sort")
        case .viewIcon, .icon: return String(localized: "Icon")
        case .baseFields: return String(localized: "Fields")
        case .choice(let choice): return choice.title
        case .baseField(let id): return base?.config?.field(id)?.name ?? String(localized: "Field")
        case .template: return String(localized: "Note Templates")
        case .templateEditor(let id):
            return base?.config?.templates.first { $0.id == id }?.name ?? String(localized: "Template")
        }
    }

    /// The pages from the first one to this one.
    var path: [OptionsPage] {
        switch self {
        case .root: [.root]
        case .fields, .filter, .sort, .viewIcon: [.root, .view, self]
        case .baseField: [.root, .baseFields, self]
        case .templateEditor: [.root, .template, self]
        default: [.root, self]
        }
    }
}

extension AppModel {
    /// Opens Options at a page, about a base: the active window shows the
    /// base first, so the bubble has its button to hang from.
    func showOptions(_ page: OptionsPage, of base: SidebarNode) {
        guard let window = activeWindow else { return }
        if window.selectedBaseID != base.id { window.selectedBaseID = base.id }
        window.optionsPath = page.path
    }
}

/// The measures of the bubble.
enum OptionsPanel {
    static let width: CGFloat = 320
    /// Around a page's groups.
    static let margin: CGFloat = 12
}

/// What the bubble holds: the window's page of Options. A page opened
/// pushes the one before aside, as in the system's own, and one gone back
/// to comes from the left. Each page is laid out once, at its own height,
/// and the bubble alone grows or shrinks to it, on the system's animation:
/// laid out by SwiftUI at each step of it, the lines lagged behind.
@MainActor
final class OptionsController: NSViewController {
    private let model: AppModel
    private let window: WindowModel
    private let room: CGFloat
    /// The pages of the path, kept as they are until left for good.
    private var pages: [OptionsPage: NSHostingController<OptionsPageView>] = [:]
    private var shown: (page: OptionsPage, controller: NSHostingController<OptionsPageView>)?
    private var heights: [OptionsPage: CGFloat] = [:]
    private var isSliding = false
    private static let slideDuration: TimeInterval = 0.3

    init(model: AppModel, window: WindowModel, room: CGFloat) {
        self.model = model
        self.window = window
        self.room = room
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        // Nothing behind the pages but the system's own bubble.
        view = OptionsSurface(frame: NSRect(x: 0, y: 0, width: OptionsPanel.width, height: 100))
        view.clipsToBounds = true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        follow()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        fitBubble()
        if !isSliding { placeShown() }
    }

    private func follow() {
        let path = withObservationTracking {
            window.optionsPath
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.follow() }
        }
        // The bubble closes on the page it has.
        guard let page = path.last else { return }
        pages = pages.filter { path.contains($0.key) }
        if page != shown?.page { show(page, isFirst: path.count == 1) }
    }

    private func show(_ page: OptionsPage, isFirst: Bool) {
        let next = pages[page] ?? NSHostingController(rootView: OptionsPageView(
            page: page, isFirst: isFirst, room: room, model: model, window: window,
            resized: { [weak self] height in self?.resized(page, to: height) }))
        // Its ideal height, whatever the bubble's.
        next.sizingOptions = .intrinsicContentSize
        // The bubble's content is all the page's.
        next.safeAreaRegions = []
        pages[page] = next
        let leaving = shown?.controller
        shown = (page, next)
        addChild(next)
        view.addSubview(next.view)
        heights[page] = next.view.intrinsicContentSize.height
        let slides = leaving != nil && view.window != nil
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        fitBubble(sliding: slides)
        guard let leaving, slides else {
            if let leaving { remove(leaving) }
            placeShown()
            return
        }
        let side: CGFloat = window.optionsWentBack ? -1 : 1
        let end = shownFrame
        next.view.frame = end.offsetBy(dx: side * OptionsPanel.width, dy: 0)
        isSliding = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.slideDuration
            context.timingFunction = Theme.slideTiming
            next.view.animator().setFrameOrigin(end.origin)
            leaving.view.animator().setFrameOrigin(NSPoint(x: -side * OptionsPanel.width, y: leaving.view.frame.minY))
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if leaving !== self.shown?.controller { self.remove(leaving) }
                // Another page may be on its way since.
                guard next === self.shown?.controller else { return }
                self.isSliding = false
                self.placeShown()
            }
        }
    }

    private func remove(_ page: NSViewController) {
        page.view.removeFromSuperview()
        page.removeFromParent()
    }

    /// Lines came or went on a page.
    private func resized(_ page: OptionsPage, to height: CGFloat) {
        guard heights[page] != height else { return }
        heights[page] = height
        guard page == shown?.page else { return }
        fitBubble()
        if !isSliding { placeShown() }
    }

    /// The bubble's height on its way to another page's: the popover
    /// takes a new size at once, so it is given one at each step.
    private var growth: Timer?

    private func fitBubble(sliding: Bool = false) {
        let from = preferredContentSize.height
        guard sliding, from > 0 else {
            if growth == nil { setHeight(shownFrame.height) }
            return
        }
        growth?.invalidate()
        let start = Date()
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let time = min(1, Date().timeIntervalSince(start) / Self.slideDuration)
                self.setHeight(from + (self.shownFrame.height - from) * Theme.slideCurve.value(at: time))
                if time == 1 { self.stopGrowth() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        growth = timer
    }

    private func setHeight(_ height: CGFloat) {
        let size = NSSize(width: OptionsPanel.width, height: height.rounded(.up))
        if preferredContentSize != size { preferredContentSize = size }
    }

    private func stopGrowth() {
        growth?.invalidate()
        growth = nil
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        stopGrowth()
    }

    /// The page in the bubble.
    private var shownFrame: NSRect {
        let height = shown.flatMap { heights[$0.page] } ?? 100
        return NSRect(x: 0, y: 0, width: OptionsPanel.width, height: height)
    }

    private func placeShown() {
        guard let shown, shown.controller.view.frame != shownFrame else { return }
        shown.controller.view.frame = shownFrame
    }
}

/// Its pages are laid out from its top.
private final class OptionsSurface: NSView {
    override var isFlipped: Bool { true }
}

/// One page, under its title and the way back once it is not the first.
struct OptionsPageView: View {
    let page: OptionsPage
    let isFirst: Bool
    let room: CGFloat
    let model: AppModel
    let window: WindowModel
    let resized: (CGFloat) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if !isFirst {
                OptionsHeader(title: page.title(in: window)) {
                    if window.optionsPath.count > 1 { window.optionsPath.removeLast() }
                }
            }
            OptionsPageContent(page: page)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resized($0) }
        // At the top while the bubble grows or shrinks to it.
        .frame(maxHeight: .infinity, alignment: .top)
        .accentTint()
        .environment(\.optionsRoom, room)
        .environment(model)
        .environment(window)
    }
}

/// A page's top: back to the page before, and the page's name.
private struct OptionsHeader: View {
    let title: String
    let goBack: () -> Void

    var body: some View {
        Text(title)
            .font(Theme.bodySemibold)
            .lineLimit(1)
            .padding(.horizontal, 44)
            .frame(maxWidth: .infinity)
            .frame(height: 22)
            .overlay(alignment: .leading) {
                Button(action: goBack) {
                    Image(systemName: "chevron.left")
                        .fontWeight(.semibold)
                        // Wider than the chevron, to be easy to click.
                        .frame(width: 32, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("[", modifiers: .command)
                .help("Back")
                .accessibilityLabel("Back")
                .padding(.leading, 6)
            }
            .padding(.top, 11)
    }
}

/// One page, about what the window shows.
private struct OptionsPageContent: View {
    @Environment(WindowModel.self) private var window
    let page: OptionsPage

    var body: some View {
        if let base = window.selectedBase {
            if base.isOpen, let view = window.currentView {
                content(base, view)
            } else {
                // One behind a padlock can only be unlocked or put away.
                BasePage(base: base)
            }
        } else if case .choice(let choice) = page {
            HomeChoicePage(choice: choice)
        } else if window.isRecentOpen {
            RecentOptionsPage()
        } else {
            HomeOptionsPage()
        }
    }

    @ViewBuilder
    private func content(_ base: SidebarNode, _ view: ViewConfig) -> some View {
        switch page {
        case .root: BasePage(base: base)
        case .views: ViewsPage(base: base)
        case .view: ViewPage(base: base, view: view)
        case .fields: FieldsPage(base: base, view: view)
        case .filter: FilterEditor(base: base, view: view)
        case .sort: SortPage(base: base, view: view)
        case .viewIcon: ViewIconPage(base: base, view: view)
        case .baseFields: BaseFieldsPage(base: base)
        case .baseField(let id):
            if let field = base.config?.field(id) { FieldPage(base: base, field: field) } else { PageGone() }
        case .template: TemplatesPage(base: base)
        case .templateEditor(let id):
            if base.config?.templates.contains(where: { $0.id == id }) == true {
                TemplateEditorPage(base: base, id: id)
            } else {
                PageGone()
            }
        case .icon: BaseIconPicker(baseID: base.id)
        case .choice(let choice): ChoicePage(choice: choice, base: base, view: view)
        }
    }
}
