import AppKit
import Observation
import SwiftUI
import VaultKit

/// The toolbar of a main window, the same whatever it shows: the sidebar's
/// button, the vault switcher, then the window's tabs, Back and Forward
/// at the start of their bar; on the right, the open base's views, one click each,
/// then Options, whose bubble sets what the window shows, at the end of the
/// views' bar; New Note in a bar of its own; then
/// Search. Locking and unlocking
/// everything is in the vault switcher's menu.
///
/// It is AppKit's own toolbar, not SwiftUI's: AppKit narrows an item whose
/// width is given by constraints before it moves any item into the
/// overflow menu, which SwiftUI's toolbar items cannot ask for. The tabs
/// narrow first, then the views; nothing else goes into it. Each item
/// follows the window itself, so a click on a base or a view redraws the
/// items that change and lays nothing out again.
@MainActor
final class MainToolbar: NSObject, NSToolbarDelegate, NSPopoverDelegate, NSMenuDelegate {
    private static let sidebar = NSToolbarItem.Identifier("Agate.sidebar")
    private static let vault = NSToolbarItem.Identifier("Agate.vault")
    private static let navigation = NSToolbarItem.Identifier("Agate.navigation")
    private static let back = NSToolbarItem.Identifier("Agate.back")
    private static let forward = NSToolbarItem.Identifier("Agate.forward")
    private static let tabs = NSToolbarItem.Identifier("Agate.tabs")
    private static let views = NSToolbarItem.Identifier("Agate.views")
    private static let saveSort = NSToolbarItem.Identifier("Agate.saveSort")
    private static let webImages = NSToolbarItem.Identifier("Agate.webImages")
    private static let options = NSToolbarItem.Identifier("Agate.options")
    private static let newNote = NSToolbarItem.Identifier("Agate.newNote")
    private static let search = NSToolbarItem.Identifier("Agate.search")
    private static let chat = NSToolbarItem.Identifier("Agate.chat")

    let toolbar = NSToolbar(identifier: "Agate.main")
    private let windowModel: WindowModel
    private var model: AppModel { windowModel.app }
    private weak var window: NSWindow?
    private var toolbarObservation: NSKeyValueObservation?
    private var keyObserver: NSObjectProtocol?
    private var navigation: (back: NSToolbarItem, forward: NSToolbarItem)?
    /// Back and Forward on their own, for the welcome; with a vault open,
    /// they start the tabs' bar.
    private var navigationItem: NSToolbarItem?
    /// The items that act on a vault, hidden while none is open.
    private var sidebarItem: NSToolbarItem?
    /// The vault switcher.
    private var vaultItem: NSToolbarItem?
    private var tabsItem: NSToolbarItem?
    private var searchItem: NSToolbarItem?
    /// Shows the chat; not there while AI is off.
    private var chatItem: NSToolbarItem?
    private var newNote: NSToolbarItem?
    private var options: NSToolbarItem?
    private weak var tabsView: TabsToolbarView?
    private var views: NSToolbarItem?
    private var saveSort: NSToolbarItem?
    /// Offers web images when the view's covers are on the web.
    private var webImages: NSToolbarItem?
    private weak var viewsBar: ViewsToolbarView?
    private weak var optionsButton: OptionsButton?
    /// The bubble of Options, while it shows.
    private var optionsPopover: NSPopover?
    /// The press on the button that closed the bubble: its end must not
    /// open it again.
    private var optionsClosingPress: Int?

    init(window windowModel: WindowModel) {
        self.windowModel = windowModel
        super.init()
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
    }

    /// Puts the toolbar on the window, and back if SwiftUI puts its own:
    /// the split view's SwiftUI sets one up as the window first shows.
    func install(on window: NSWindow) {
        self.window = window
        window.toolbarStyle = .unified
        // The tab in front shows the title.
        window.titleVisibility = .hidden
        if window.toolbar !== toolbar { window.toolbar = toolbar }
        toolbarObservation = window.observe(\.toolbar) { [weak self] window, _ in
            MainActor.assumeIsolated {
                guard let self, window.toolbar !== self.toolbar else { return }
                window.toolbar = self.toolbar
            }
        }
        // The window's first key view is the sidebar's button, the
        // toolbar's first: with keyboard navigation on, it would open
        // with its focus ring. The window takes the keys instead.
        if keyObserver == nil {
            keyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.leaveToolbarUnfocused() }
            }
            DispatchQueue.main.async { [weak self] in self?.leaveToolbarUnfocused() }
        }
        followVault()
        followNavigation()
        followNewNote()
        followOptions()
        followViews()
        followWebImages()
        followChat()
    }

    /// Takes the toolbar off its closing window, which would otherwise
    /// keep it, and the window model it holds, after the window is gone.
    func uninstall() {
        toolbarObservation = nil
        if let keyObserver {
            NotificationCenter.default.removeObserver(keyObserver)
            self.keyObserver = nil
        }
        optionsPopover?.close()
        if let window, window.toolbar === toolbar { window.toolbar = nil }
    }

    /// Once, as the window first takes the keys.
    private func leaveToolbarUnfocused() {
        guard let window, window.isKeyWindow else { return }
        if let responder = window.firstResponder as? NSView, let content = window.contentView,
           !responder.isDescendant(of: content) {
            window.makeFirstResponder(nil)
        }
        if let keyObserver {
            NotificationCenter.default.removeObserver(keyObserver)
            self.keyObserver = nil
        }
    }

    // MARK: Items

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        // The tabs right after Back and Forward, as wide as they need;
        // the views on the right, Options right after them, which sets
        // them, so AppKit draws them in one bar; New Note in its own, the
        // main action; the chat and Search in theirs, Search at the end.
        [Self.sidebar, Self.vault, Self.navigation, Self.tabs, .flexibleSpace, Self.webImages, .space, Self.saveSort, Self.views,
         Self.options, .space, Self.newNote, .space, Self.chat, Self.search]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch identifier {
        case Self.sidebar:
            // Navigational, as Back and Forward, so all of them come
            // before the title, by the window's buttons: one bar across
            // the sidebar and the page, as they are one surface.
            let item = button(identifier, symbol: "sidebar.left", label: String(localized: "Sidebar"), help: String(localized: "Show or hide the sidebar (⌃⌘S)"), action: #selector(switchSidebar))
            item.isNavigational = true
            sidebarItem = item
            showVaultItems(model.isVaultOpen)
            return item
        case Self.vault:
            // As Safari's Tab Groups, by the sidebar's button.
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.label = String(localized: "Vaults")
            item.view = VaultToolbarButton(model: model)
            item.visibilityPriority = .high
            item.isNavigational = true
            vaultItem = item
            showVaultItems(model.isVaultOpen)
            return item
        case Self.navigation:
            // Back and Forward, as in Finder and Safari.
            let back = button(Self.back, symbol: "chevron.left", label: String(localized: "Back"), help: String(localized: "Back (⌘[)"), action: #selector(goBack))
            let forward = button(Self.forward, symbol: "chevron.right", label: String(localized: "Forward"), help: String(localized: "Forward (⌘])"), action: #selector(goForward))
            let group = NSToolbarItemGroup(itemIdentifier: identifier)
            group.subitems = [back, forward]
            group.controlRepresentation = .expanded
            group.selectionMode = .momentary
            group.isNavigational = true
            group.label = String(localized: "Back/Forward")
            navigation = (back, forward)
            navigationItem = group
            followNavigation()
            showVaultItems(model.isVaultOpen)
            return group
        case Self.tabs:
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.label = String(localized: "Tabs")
            let view = TabsToolbarView(window: windowModel)
            view.back.target = self
            view.back.action = #selector(goBack)
            view.forward.target = self
            view.forward.action = #selector(goForward)
            item.view = view
            item.visibilityPriority = .low
            tabsView = view
            tabsItem = item
            followNavigation()
            showVaultItems(model.isVaultOpen)
            return item
        case Self.views:
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.label = String(localized: "Views")
            let bar = ViewsToolbarView(window: windowModel)
            item.view = bar
            item.visibilityPriority = .high
            views = item
            viewsBar = bar
            followViews()
            return item
        case Self.saveSort:
            // Shown while the open view shows a sort tried in the table and
            // not saved: one bar, as the tabs and their +, with Update View
            // saving it to the view and the cross putting the saved one back.
            let bar = SaveSortBar()
            bar.update.target = self
            bar.update.action = #selector(saveViewSort)
            bar.revert.target = self
            bar.revert.action = #selector(revertViewSort)
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.label = String(localized: "Update View")
            item.view = bar
            item.visibilityPriority = .high
            saveSort = item
            followSaveSort()
            return item
        case Self.webImages:
            // A picture with an orange mark, apart before the views: the open
            // view's covers are on the web and this Mac does not load them.
            let item = button(identifier, symbol: "photo.badge.exclamationmark", label: String(localized: "Show Web Images"), help: String(localized: "Show Web Images"), action: #selector(offerWebImages))
            // In a palette, the first color paints the badge, the second
            // the picture.
            if let symbol = item.image?.withSymbolConfiguration(.init(paletteColors: [.systemOrange, .labelColor])) {
                // Drawn into an image of its own, not a template: the
                // toolbar paints a symbol image all in gray, its badge too.
                // Drawn each time, so the text color follows the appearance.
                let colored = NSImage(size: symbol.size, flipped: false) { rect in
                    symbol.draw(in: rect)
                    return true
                }
                colored.isTemplate = false
                colored.accessibilityDescription = symbol.accessibilityDescription
                item.image = colored
            }
            item.isHidden = true
            webImages = item
            followWebImages()
            return item
        case Self.options:
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.label = String(localized: "Options")
            let button = OptionsButton(window: windowModel)
            button.target = self
            button.action = #selector(toggleOptions)
            item.view = button
            item.visibilityPriority = .high
            optionsButton = button
            options = item
            showVaultItems(model.isVaultOpen)
            return item
        case Self.newNote:
            // A click makes a note from the default template, on Home in the
            // base shown last; held, its menu offers the base's other
            // templates, the other bases, and what else can be made. No
            // arrow for it.
            let item = NSMenuToolbarItem(itemIdentifier: identifier)
            item.image = Self.symbol("square.and.pencil", String(localized: "New Note"))
            item.label = String(localized: "New Note")
            item.toolTip = String(localized: "New note (⌘N)")
            item.isBordered = true
            item.autovalidates = false
            item.target = self
            item.action = #selector(createNote)
            item.visibilityPriority = .high
            item.showsIndicator = false
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            newNote = item
            followNewNote()
            showVaultItems(model.isVaultOpen)
            return item
        case Self.search:
            let item = button(identifier, symbol: "magnifyingglass", label: String(localized: "Search"), help: String(localized: "Search notes and commands (⌘K)"), action: #selector(showSearch))
            searchItem = item
            showVaultItems(model.isVaultOpen)
            return item
        case Self.chat:
            let item = button(identifier, symbol: "sparkles", label: String(localized: "Chat"), help: String(localized: "Show or hide the chat (⌘J)"), action: #selector(switchChat))
            chatItem = item
            followChat()
            return item
        default:
            return nil
        }
    }

    private func button(
        _ identifier: NSToolbarItem.Identifier, symbol: String, label: String, help: String, action: Selector
    ) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.image = Self.symbol(symbol, label)
        item.label = label
        item.toolTip = help
        item.isBordered = true
        item.autovalidates = false
        item.target = self
        item.action = action
        item.visibilityPriority = .high
        return item
    }

    private static func symbol(_ name: String, _ label: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: label) ?? NSImage()
    }

    // MARK: Actions

    @objc private func switchChat() {
        windowModel.isChatVisible.toggle()
    }

    @objc private func switchSidebar() {
        withAnimation(Theme.motion) { windowModel.isSidebarVisible.toggle() }
    }

    /// Back and Forward go through the welcome's steps while no vault is
    /// open, through the window's places otherwise.
    @objc private func goBack() {
        if model.isVaultOpen { windowModel.goBack() } else { model.welcomeSteps.back() }
    }

    @objc private func goForward() {
        if model.isVaultOpen { windowModel.goForward() } else { model.welcomeSteps.forward() }
    }

    @objc private func createNote() {
        model.createNote(in: model.newNoteBase)
    }

    @objc private func createNoteFromTemplate(_ sender: NSMenuItem) {
        model.createNote(in: model.newNoteBase, templateID: sender.representedObject as? String)
    }

    @objc private func createNoteInBase(_ sender: NSMenuItem) {
        guard let base = (sender.representedObject as? String).flatMap(model.base(id:)) else { return }
        model.createNote(in: base)
    }

    @objc private func createBase() {
        windowModel.sheet = .name(.newBase(in: nil))
    }

    @objc private func createCollection() {
        windowModel.sheet = .name(.newCategory)
    }

    /// New Note's menu: the base it writes to, with that base's templates
    /// when it has several, the other bases, the favorites first, then New
    /// Base and New Collection.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ image: NSImage?, _ action: Selector?, _ value: String? = nil, to menu: NSMenu) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.image = image
            menu.addItem(item)
            return item
        }
        func symbol(_ name: String) -> NSImage? { NSImage(systemSymbolName: name, accessibilityDescription: nil) }
        if let base = model.newNoteBase {
            _ = add(String(localized: "New Note in \(base.name)"), symbol("square.and.pencil"), #selector(createNote), to: menu)
            let templates = base.config?.templates ?? []
            if templates.count > 1 {
                for template in templates {
                    _ = add(template.name, symbol("doc.text"), #selector(createNoteFromTemplate(_:)), template.id, to: menu)
                }
            }
            let others = model.openBases.filter { $0.id != base.id }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if !others.isEmpty {
                let bases = NSMenu()
                let favorites = others.filter(model.isFavorite)
                for group in [favorites, others.filter { !model.isFavorite($0) }] where !group.isEmpty {
                    if !bases.items.isEmpty { bases.addItem(.separator()) }
                    for other in group {
                        _ = add(other.name, MenuIcon.base(other), #selector(createNoteInBase(_:)), other.id, to: bases)
                    }
                }
                add(String(localized: "New Note In…"), symbol("square.stack"), nil, to: menu).submenu = bases
            }
            menu.addItem(.separator())
        }
        _ = add(String(localized: "New Base…"), symbol("square.stack"), #selector(createBase), to: menu)
        _ = add(String(localized: "New Collection…"), symbol("rectangle.stack.badge.plus"), #selector(createCollection), to: menu)
    }

    @objc private func saveViewSort() {
        guard let base = windowModel.pageBase, let view = windowModel.currentView else { return }
        model.saveSort(of: view.id, in: base)
    }

    @objc private func revertViewSort() {
        guard let base = windowModel.pageBase, let view = windowModel.currentView else { return }
        model.revertSort(of: view.id, in: base.id)
    }

    /// What loading web images means, before it is done; Not Now leaves
    /// the button, Don't Show Again takes it away for good.
    @objc private func offerWebImages() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Show Web Images?")
        alert.informativeText = String(localized: "The covers of this view are pictures on the web. To show them, Agate downloads them from their sites, which can then see when a note is shown, and from where. You can change this at any time in Settings.")
        alert.addButton(withTitle: String(localized: "Show Images"))
        // Not now, also on Escape: the button stays.
        alert.addButton(withTitle: String(localized: "Not Now")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: String(localized: "Don’t Show Again"))
        alert.beginSheetModal(for: window) { response in
            MainActor.assumeIsolated {
                switch response {
                case .alertFirstButtonReturn: WebImagesOffer.shared.turnOn()
                case .alertThirdButtonReturn: WebImagesOffer.shared.decline()
                default: break
                }
            }
        }
    }

    @objc private func showSearch() {
        windowModel.isSearchPresented = true
    }

    @objc private func toggleOptions() {
        let press = NSApp.currentEvent.flatMap { $0.type == .leftMouseUp ? $0.eventNumber : nil }
        defer { optionsClosingPress = nil }
        if optionsPopover != nil {
            windowModel.optionsPath = []
        } else if press == nil || press != optionsClosingPress {
            windowModel.optionsPath = [.root]
        }
    }

    // MARK: Following the window

    /// With no vault open, the welcome shows Back and Forward alone: the
    /// sidebar's button, the vault switcher, the tabs, Options and Search
    /// act on a vault.
    private func followVault() {
        let isOpen = withObservationTracking {
            model.isVaultOpen
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followVault() }
        }
        if !toolbar.isVisible { toolbar.isVisible = true }
        showVaultItems(isOpen)
    }

    private func showVaultItems(_ isOpen: Bool) {
        for item in [sidebarItem, vaultItem, tabsItem, options, newNote, searchItem].compactMap(\.self) where item.isHidden == isOpen {
            item.isHidden = !isOpen
        }
        // Options close with the vault they were for.
        if !isOpen, !windowModel.optionsPath.isEmpty { windowModel.optionsPath = [] }
        // With a vault open, Back and Forward are in the tabs' bar.
        if let navigationItem, navigationItem.isHidden != isOpen { navigationItem.isHidden = isOpen }
    }

    private func followNavigation() {
        let (back, forward) = withObservationTracking {
            model.isVaultOpen
                ? (windowModel.canGoBack, windowModel.canGoForward)
                : (model.welcomeSteps.canGoBack, model.welcomeSteps.canGoForward)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followNavigation() }
        }
        navigation?.back.isEnabled = back
        navigation?.forward.isEnabled = forward
        tabsView?.back.isEnabled = back
        tabsView?.forward.isEnabled = forward
    }

    /// Shows the window's place at once, before the tasks that follow it
    /// run: the window shows first, and its items would change as it
    /// shows.
    func update() {
        tabsView?.bar.update()
        viewsBar?.update()
        showViews(isViewsShown)
    }

    /// The views show on a base, the kinds of notes on Recent, and on Home
    /// the collections, if there are any.
    private var isViewsShown: Bool {
        if windowModel.selectedBaseID == nil {
            return model.isVaultOpen && (windowModel.isRecentOpen || model.homeFilters.count > 1)
        }
        return windowModel.showsViews && !windowModel.viewNames.isEmpty
    }

    private func followViews() {
        let isShown = withObservationTracking {
            isViewsShown
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followViews() }
        }
        showViews(isShown)
    }

    /// The web images button, while the open view's covers are on the
    /// web and the offer is open.
    private func followWebImages() {
        let isShown = withObservationTracking {
            guard WebImagesOffer.shared.isOpen, windowModel.selectedBaseID != nil,
                  let base = windowModel.pageBase, let view = windowModel.currentView, let field = view.coverField(in: base.config)
            else { return false }
            return windowModel.items.prefix(24).contains { item in
                CoverSource.url(for: item, field: field, base: base, model: model).map { !$0.isFileURL } ?? false
            }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followWebImages() }
        }
        if let webImages, webImages.isHidden == isShown { webImages.isHidden = !isShown }
        // In its own glass, apart from the views: the space after it goes
        // with it.
        if let webImages, let index = toolbar.items.firstIndex(of: webImages), index + 1 < toolbar.items.count {
            let space = toolbar.items[index + 1]
            if space.itemIdentifier == .space, space.isHidden == isShown { space.isHidden = !isShown }
        }
    }

    /// Update View, while the open view's sort is not saved to it.
    private func followSaveSort() {
        let isShown = withObservationTracking {
            guard windowModel.selectedBaseID != nil, let base = windowModel.pageBase, let view = windowModel.currentView
            else { return false }
            return model.hasUnsavedSort(view.id, in: base.id)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followSaveSort() }
        }
        if let saveSort, saveSort.isHidden == isShown { saveSort.isHidden = !isShown }
    }

    private func showViews(_ isShown: Bool) {
        if let views, views.isHidden == isShown { views.isHidden = !isShown }
    }

    /// The chat's button, with a vault open and AI on.
    private func followChat() {
        let isShown = withObservationTracking {
            model.isVaultOpen && AISettings.shared.isOn
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followChat() }
        }
        if let chatItem, chatItem.isHidden == isShown { chatItem.isHidden = !isShown }
    }

    private func followNewNote() {
        let isOn = withObservationTracking {
            windowModel.canCreateNote
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followNewNote() }
        }
        newNote?.isEnabled = isOn
    }

    /// The bubble of Options, under its button, at the page the window keeps.
    private func followOptions() {
        let isOpen = withObservationTracking {
            !windowModel.optionsPath.isEmpty
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followOptions() }
        }
        if isOpen {
            showOptions(tries: 10)
        } else {
            optionsPopover?.close()
        }
    }

    /// Shows the bubble once its button is in the window: a menu item can
    /// open it as it opens a vault or a window, before the button is there.
    private func showOptions(tries: Int) {
        guard !windowModel.optionsPath.isEmpty, optionsPopover == nil else { return }
        guard let button = optionsButton, let window = button.window, options?.isHidden == false else {
            if tries > 0 {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(50))
                    self?.showOptions(tries: tries - 1)
                }
            } else {
                windowModel.optionsPath = []
            }
            return
        }
        // No taller than the room under the button, on the screen.
        let bottom = window.screen?.visibleFrame.minY ?? window.frame.minY
        let top = window.convertToScreen(button.convert(button.bounds, to: nil)).minY
        let room = max(240, top - bottom - Self.optionsMargin)
        let content = OptionsController(model: model, window: windowModel, room: room)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = content
        popover.delegate = self
        optionsPopover = popover
        // Under the button, whose own top is up or down as it is flipped.
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: button.isFlipped ? .maxY : .minY)
        // Nothing to type in takes the focus as the bubble opens, but the
        // icons' search, meant to be typed in at once.
        if windowModel.optionsPath.last != .icon { content.view.window?.makeFirstResponder(nil) }
    }

    /// What the bubble leaves under it and takes for its title.
    private static let optionsMargin: CGFloat = 70

    /// As it starts to close, so a click on the button opens a new one
    /// without waiting for the last to be gone.
    func popoverWillClose(_ notification: Notification) {
        guard notification.object as? NSPopover === optionsPopover else { return }
        optionsPopover = nil
        optionsClosingPress = NSApp.currentEvent.flatMap { $0.type == .leftMouseDown ? $0.eventNumber : nil }
        if !windowModel.optionsPath.isEmpty { windowModel.optionsPath = [] }
    }
}

/// A toolbar button that follows the window itself and is disabled on
/// Home, as light as SwiftUI draws a disabled button: AppKit draws a
/// toolbar button's image alike either way.
@MainActor
private protocol ToolbarFollower: NSControl {
    /// Whether the window lets the button act, as last read. SwiftUI sets
    /// `isEnabled` again as it updates the button, so each button keeps
    /// it from coming back on while this is off.
    var isOn: Bool { get set }
}

extension ToolbarFollower {
    func turn(_ isOn: Bool) {
        guard self.isOn != isOn else { return }
        self.isOn = isOn
        isEnabled = isOn
        alphaValue = isOn ? 1 : 0.36
    }
}

/// The Options button, disabled on Home, as light as SwiftUI draws a
/// disabled button. It follows the window itself, so going Home and back
/// lays nothing out again.
private final class OptionsButton: NSButton, ToolbarFollower {
    private let windowModel: WindowModel
    var isOn = true

    override var isEnabled: Bool {
        get { super.isEnabled }
        set { super.isEnabled = newValue && isOn }
    }

    init(window: WindowModel) {
        self.windowModel = window
        super.init(frame: .zero)
        image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: String(localized: "Options"))
        imagePosition = .imageOnly
        bezelStyle = .toolbar
        setButtonType(.momentaryPushIn)
        toolTip = String(localized: "Options")
        setAccessibilityLabel(String(localized: "Options"))
        // Read once SwiftUI is done making the button, so the window is
        // followed here alone.
        Task { [weak self] in self?.followBase() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func followBase() {
        let isOn = withObservationTracking {
            // On Home, Home's own settings.
            windowModel.hasBaseMenu || windowModel.selectedBaseID == nil
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followBase() }
        }
        turn(isOn)
    }
}

/// Update View and the cross in one bar of the toolbar, as the tabs and
/// their +: each its own button, lit under the pointer.
private final class SaveSortBar: NSView {
    let update = HoverTextButton(title: String(localized: "Update View"))
    let revert = HoverButton(symbol: "xmark", label: String(localized: "Revert Sort"))

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        update.toolTip = String(localized: "Save this sort to the view")
        revert.toolTip = String(localized: "Put the view's saved sort back")
        for button in [update, revert] {
            button.translatesAutoresizingMaskIntoConstraints = false
            addSubview(button)
        }
        let inset = TabsToolbarView.inset
        let side = TabsToolbarView.tabHeight
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: side),
            update.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            update.topAnchor.constraint(equalTo: topAnchor),
            update.bottomAnchor.constraint(equalTo: bottomAnchor),
            revert.leadingAnchor.constraint(equalTo: update.trailingAnchor, constant: 2),
            revert.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            revert.centerYAnchor.constraint(equalTo: centerYAnchor),
            revert.widthAnchor.constraint(equalToConstant: side),
            revert.heightAnchor.constraint(equalToConstant: side),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

/// A button of text on a bar, lit by a capsule under the pointer, as a
/// `HoverButton` by its circle.
private final class HoverTextButton: NSButton {
    private let capsule = CALayer()
    private var isHovered = false { didSet { restyle() } }
    private var tracking: NSTrackingArea?

    init(title: String) {
        super.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium),
            .foregroundColor: NSColor.labelColor,
        ])
        wantsLayer = true
        capsule.cornerCurve = .continuous
        layer?.insertSublayer(capsule, at: 0)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: size.width + 20, height: TabsToolbarView.tabHeight)
    }

    override func layout() {
        super.layout()
        capsule.frame = bounds
        capsule.cornerRadius = bounds.height / 2
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        let fill = isHovered ? effectiveAppearance.resolved(CellDrawing.hover) : .clear
        capsule.backgroundColor = fill.cgColor
    }
}
