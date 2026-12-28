import AppKit
import Foundation
import VaultKit

/// Where a tab is: a base, its view and its open note, Recent, or Home.
struct Place: Codable, Hashable {
    var baseID: String?
    var viewID: String?
    var itemID: String?
    /// Whether the note fills the view; nil lets the view decide.
    var isExpanded: Bool?
    /// Whether it is the recent notes' page, in no base.
    var isRecent: Bool?

    static let home = Place()
    static let recent = Place(isRecent: true)
}

/// A tab as it is saved for the next launch, with its back and forward
/// history.
struct BrowserTab: Codable, Hashable, Identifiable {
    var id = UUID()
    var place: Place
    /// The tab's label.
    var title: String
    var back: [Place] = []
    var forward: [Place] = []
}

private struct SavedTabs: Codable {
    var tabs: [BrowserTab]
    var active: UUID?
}

// Opening places, in the front window or in a new tab, and saving the
// tabs for the next launch. Agate draws its tabs in the window's toolbar:
// a tab is a place and its history, so opening one takes no new window.
// Menus and the palette act on the front window; a window's own views
// call its model directly.
extension AppModel {
    /// A tab's icon: Home's house, Recent's clock, or its base's.
    func icon(for place: Place) -> IconChoice {
        guard let baseID = place.baseID else { return .symbol(place.isRecent == true ? "clock" : "house") }
        return base(id: baseID)?.config?.iconChoice ?? .baseDefault
    }

    /// A place's title: the note's when it fills the page, else the base's,
    /// so the title does not change with each note picked in a view.
    func title(for place: Place) -> String {
        guard let baseID = place.baseID else {
            return place.isRecent == true ? String(localized: "Recent") : String(localized: "Home")
        }
        if let itemID = place.itemID, place.isExpanded == true {
            if let item = session?.content(of: baseID).items.first(where: { $0.id == itemID }) {
                return item.isLegacyLocked ? String(localized: "Locked Note") : item.title
            }
            return ((itemID as NSString).lastPathComponent as NSString).deletingPathExtension
        }
        if let node = base(id: baseID) {
            return node.name
        }
        return (baseID as NSString).lastPathComponent
    }

    /// A place's title as the preferences keep it: a base or note locked
    /// the first builds' way, whose name is sealed, is named only as locked.
    private func savedTitle(for place: Place) -> String {
        if let baseID = place.baseID, let node = base(id: baseID), node.kind == .lockedBase, node.lock == nil {
            return String(localized: "Locked Base")
        }
        if place.isExpanded == true, let itemID = place.itemID,
           (itemID as NSString).pathExtension == VaultLayout.lockedNoteExtension {
            return String(localized: "Locked Note")
        }
        return title(for: place)
    }

    // MARK: Opening

    /// ⌘ held during a click opens in a new tab.
    var wantsNewTab: Bool {
        NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command)
    }

    /// Opens an item from a view, a search or a link; with ⌘, in a new tab.
    /// A note in no base has no page to open beside: it takes a window.
    func open(_ item: BaseItem, inNewTab: Bool? = nil) {
        if baseID(of: item).isEmpty {
            openInNewWindow(item)
        } else if inNewTab ?? wantsNewTab {
            flush(item)
            openInNewTab(Place(baseID: baseID(of: item), itemID: item.id))
        } else {
            activeWindow?.reveal(item)
        }
    }

    func openBase(_ id: String, inNewTab: Bool? = nil) {
        if inNewTab ?? wantsNewTab {
            openInNewTab(Place(baseID: id))
        } else {
            activeWindow?.selectedBaseID = id
        }
    }

    func openHome(inNewTab: Bool? = nil) {
        if inNewTab ?? wantsNewTab {
            openInNewTab(.home)
        } else {
            activeWindow?.openHome()
        }
    }

    func openRecent() {
        if wantsNewTab {
            openInNewTab(.recent)
        } else {
            activeWindow?.openRecent()
        }
    }

    /// Opens a note in a window of its own.
    func openInNewWindow(_ item: BaseItem) {
        flush(item)
        openNoteWindow(item.id)
    }

    /// The base an item is in, by its path.
    func baseID(of item: BaseItem) -> String {
        (item.id as NSString).deletingLastPathComponent
    }

    // MARK: Tabs

    func newTab() {
        openInNewTab(.home)
    }

    /// Opens a new tab just after the one in front, showing `place`.
    func openInNewTab(_ place: Place) {
        activeWindow?.openTab(place)
    }

    /// ⌘1 to ⌘8 pick a tab by position; ⌘9 picks the last one, as in
    /// Safari.
    func selectTab(at position: Int) {
        guard let window = activeWindow, !window.tabs.isEmpty else { return }
        let index = position >= 8 ? window.tabs.count - 1 : position
        guard window.tabs.indices.contains(index) else { return }
        window.selectTab(window.tabs[index].id)
    }

    /// The next or previous tab, around from the last to the first.
    func selectAdjacentTab(_ offset: Int) {
        guard let window = activeWindow, window.tabs.count > 1,
              let index = window.tabs.firstIndex(where: { $0.id == window.activeTabID })
        else { return }
        let next = (index + offset + window.tabs.count) % window.tabs.count
        window.selectTab(window.tabs[next].id)
    }

    /// Whether the front window has another tab to show once this one closes.
    var canCloseTab: Bool { (activeWindow?.tabs.count ?? 0) > 1 }

    /// Closes the tab in front. The last tab stays.
    func closeActiveTab() {
        guard let window = activeWindow else { return }
        window.closeTab(window.activeTabID)
    }

    func goBack() { activeWindow?.goBack() }
    func goForward() { activeWindow?.goForward() }
    var canGoBack: Bool { activeWindow?.canGoBack ?? false }
    var canGoForward: Bool { activeWindow?.canGoForward ?? false }

    // MARK: Saving tabs

    private var tabsKey: String? {
        store.map { "tabs:" + $0.root.path }
    }

    private var restoresTabsKey: String? {
        store.map { "restoresTabs:" + $0.root.path }
    }

    /// Writes the vault's choice, and forgets its tabs when it no longer
    /// wants them back.
    func setRestoresTabs(_ restores: Bool) {
        guard let key = restoresTabsKey else { return }
        restoresTabs = restores
        UserDefaults.standard.set(restores, forKey: key)
        if restores {
            saveTabs()
        } else if let tabsKey {
            UserDefaults.standard.removeObject(forKey: tabsKey)
        }
    }

    /// Saves the tabs a little later, once a burst of changes is over, so
    /// a click never waits for the preferences file.
    func windowPlacesChanged() {
        guard !ScriptedRun.isActive, store != nil else { return }
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            saveTabs()
        }
    }

    /// Writes the tabs and the views picked in each base now.
    func saveTabs() {
        saveTask?.cancel()
        guard !ScriptedRun.isActive else { return }
        UserDefaults.standard.set(preferredViewIDs, forKey: "selectedViews")
        guard restoresTabs, let key = tabsKey, let window = activeWindow ?? windows.first else { return }
        // What a locked base or note hides is never written to the
        // preferences, even while it is unlocked.
        let tabs = window.tabBar.map { tab in
            var tab = tab
            tab.title = savedTitle(for: tab.place)
            return tab
        }
        let saved = SavedTabs(tabs: tabs, active: window.activeTabID)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Reopens the tabs of the vault's last session in the front window,
    /// unless the vault opens on Home.
    func restoreTabs() {
        restoresTabs = restoresTabsKey.flatMap { UserDefaults.standard.object(forKey: $0) as? Bool } ?? true
        var saved: SavedTabs?
        if restoresTabs, !ScriptedRun.isActive, let key = tabsKey, let data = UserDefaults.standard.data(forKey: key) {
            saved = try? JSONDecoder().decode(SavedTabs.self, from: data)
        }
        guard let saved, let window = activeWindow ?? windows.first else { return }
        window.restoreTabs(saved.tabs, active: saved.active)
    }

    /// Keeps tabs and the views picked in each base pointing at a base or a
    /// note after it is renamed or moved. VaultKit keeps `vault.json`
    /// naming a renamed base itself.
    func remapPaths(from old: String, to new: String) {
        guard old != new else { return }
        func mapPath(_ path: String) -> String {
            if path == old { return new }
            if path.hasPrefix(old + "/") { return new + path.dropFirst(old.count) }
            return path
        }
        for window in windows { window.remapPaths(mapPath) }
        movedNotes[old] = new
        movedNotes[new] = nil
        ChatShortcuts.shared.remapPaths(mapPath)
        unsavedSorts = Dictionary(
            unsavedSorts.map { (UnsavedSortKey(baseID: mapPath($0.key.baseID), viewID: $0.key.viewID), $0.value) },
            uniquingKeysWith: { first, _ in first })
        preferredViewIDs = Dictionary(preferredViewIDs.map { (mapPath($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
        windowPlacesChanged()
    }

    // MARK: Keyboard

    /// ⌘1 to ⌘9 switch tabs, as in Safari, and ⌘W closes a tab before
    /// it closes the window.
    func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            (MainActor.assumeIsolated { self?.handlesTabKey(event) ?? false }) ? nil : event
        }
        // Under a floating window the page lights nothing up: the pointer's
        // moves and entries over it don't reach its views, hosted or
        // AppKit's own. Exits still do, so a hover from before ends.
        pointerMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .mouseEntered]) { event in
            MainActor.assumeIsolated { event.window?.pointsUnderFloatingWindow(event) == true } ? nil : event
        }
    }

    private func handlesTabKey(_ event: NSEvent) -> Bool {
        guard let window = event.window, windows.contains(where: { $0.window === window }), isVaultOpen,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let characters = event.charactersIgnoringModifiers
        else { return false }
        if characters == "w" {
            guard canCloseTab else { return false }
            closeActiveTab()
            return true
        }
        guard let digit = Int(characters), (1...9).contains(digit) else { return false }
        selectTab(at: digit - 1)
        return true
    }
}

extension WindowModel {
    /// Opens an item found in search, on Home or through a link: selects
    /// its base, then the item.
    func reveal(_ item: BaseItem) {
        let baseID = app.baseID(of: item)
        if selectedBaseID != baseID {
            selectedBaseID = baseID
        }
        if selectedContent?.isLoaded == true {
            selectedItemID = item.id
        } else {
            show(Place(baseID: baseID, itemID: item.id))
        }
    }
}
