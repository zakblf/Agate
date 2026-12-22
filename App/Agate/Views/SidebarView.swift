import AppKit
import SwiftUI
import VaultKit

/// What the sidebar can select.
enum SidebarItem: Hashable {
    case home
    case base(String)
    /// A base's row under Favorites, so only the row clicked is selected,
    /// not its twin in the base's category.
    case favorite(String)
    /// A view of a base, in the list unfolded under it, under Favorites
    /// or not.
    case view(base: String, view: String, favorite: Bool)
}

/// The system's sidebar: Home, the favorite bases, the bases in no
/// category, each category as a section that folds, and at the bottom the
/// open vault with a + to make a base, a category or a vault.
struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    @State private var collapsed: Set<String> = []
    /// Whether the open base was picked under Favorites.
    @State private var isFavoriteSelected = false
    /// The rows whose views are unfolded under them, kept between launches.
    @State private var unfolded = UnfoldedRows()

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        // The footer under the list, not over it: no edge effect is drawn
        // under a bar here, so rows scrolled under one showed through, and
        // a material behind the footer read as a band.
        VStack(spacing: 0) {
            list
                .id(model.currentSpaceID)
            SidebarFooter()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var list: some View {
        // Read once for all the rows.
        let selected = selection.wrappedValue
        return List(selection: selection) {
            Label("Home", systemImage: "house")
                .tag(SidebarItem.home)
                .listRowBackground(SelectionPill(isOn: window.selectedBaseID == nil))
                .background(ListTuner())

            if !model.favoriteBases.isEmpty {
                Section("Favorites", isExpanded: expanded("★")) {
                    let entries = favoriteEntries
                    ForEach(entries) { entry in
                        row(for: entry, selected: selected)
                    }
                    .onMove { source, destination in
                        BaseDrag.end()
                        moveFavorite(entries, from: source, to: destination)
                    }
                }
            }

            groups(selected: selected)

            if AISettings.shared.isOn, let chats = model.chats, !chats.conversations.isEmpty {
                Section("Chats", isExpanded: expanded("💬")) {
                    ChatRows(chats: chats)
                }
            }
        }
        .listStyle(.sidebar)
        // On the page's color, as the page around it.
        .scrollContentBackground(.hidden)
        // Rows scrolled under the toolbar are blurred as the page's are,
        // so the bar reads as one across the window, not cut off over the
        // sidebar as a sidebar's own would be.
        .scrollEdgeEffectStyle(.soft, for: .top)
        .contextMenu { NewInSidebarMenu() }
    }

    /// The bases in no category, then each category's, as one list under
    /// their titles, so the list moves a base as Finder's sidebar does: a
    /// dragged row leaves a gap where it will go, the rows slide to make
    /// room, and a base dropped among another category's goes there.
    private func groups(selected: SidebarItem?) -> some View {
        let entries = groupEntries
        return ForEach(entries) { entry in
            if case .group(let category) = entry {
                GroupTitle(category: category, isExpanded: expanded(category?.id ?? "·"))
                    .moveDisabled(category == nil)
            } else {
                row(for: entry, selected: selected)
            }
        }
        .onMove { source, destination in
            BaseDrag.end()
            move(entries, from: source, to: destination)
        }
    }

    /// The titles and the bases under them, but those of a folded title.
    private var groupEntries: [SidebarEntry] {
        var entries: [SidebarEntry] = []
        let loose = model.sidebar.filter { $0.kind != .category }
        if !loose.isEmpty {
            entries.append(.group(nil))
            if !collapsed.contains("·") { entries += loose.flatMap { rows(of: $0, favorite: false) } }
        }
        for category in model.sidebar where category.kind == .category {
            entries.append(.group(category))
            if !collapsed.contains(category.id) { entries += category.children.flatMap { rows(of: $0, favorite: false) } }
        }
        return entries
    }

    /// The favorites, each followed by its views when it is unfolded.
    private var favoriteEntries: [SidebarEntry] {
        model.favoriteBases.flatMap { rows(of: $0, favorite: true) }
    }

    /// A base's row, then its views' if it is unfolded.
    private func rows(of base: SidebarNode, favorite: Bool) -> [SidebarEntry] {
        let row = SidebarEntry.base(base, favorite: favorite)
        guard unfolded.contains(row.id) else { return [row] }
        return [row] + base.unfoldedViews.map { .view(base, $0, favorite: favorite) }
    }

    @ViewBuilder
    private func row(for entry: SidebarEntry, selected: SidebarItem?) -> some View {
        switch entry {
        case .base(let base, let favorite):
            BaseRow(base: base, isFavoriteRow: favorite, isSelected: entry.item == selected, isUnfolded: isUnfolded(entry, of: base))
        case .view(let base, let view, let favorite):
            ViewRow(base: base, view: view, isFavoriteRow: favorite, isSelected: entry.item == selected)
        case .group:
            EmptyView()
        }
    }

    /// Whether a base's views show under its row; nil when it has none to
    /// show, as a locked base, so the row draws no arrow.
    private func isUnfolded(_ row: SidebarEntry, of base: SidebarNode) -> Binding<Bool>? {
        guard !base.unfoldedViews.isEmpty else { return nil }
        return Binding(
            get: { unfolded.contains(row.id) },
            set: { unfolded.set(row.id, $0) })
    }

    /// A base goes in the category of the title above where it is dropped,
    /// before the base below it; a category goes before the next one.
    private func move(_ entries: [SidebarEntry], from source: IndexSet, to destination: Int) {
        guard let from = source.first, entries.indices.contains(from) else { return }
        var others = entries
        let moved = others.remove(at: from)
        let to = destination > from ? destination - 1 : destination
        guard to != from else { return }
        switch moved {
        case .base(let base, _):
            guard let title = others[..<to].last(where: \.isGroup), case .group(let category) = title else { return }
            // Dropped between a base and its views, it goes before the
            // next base, past them.
            let below = others[to...].first { !$0.isView }?.base
            withAnimation(Theme.motion) { model.move(base, to: category?.name, before: below) }
        case .group(let category?):
            let next = others[to...].first { $0.isGroup && $0.category != nil }?.category
            withAnimation(Theme.motion) { model.moveCategory(category.name, before: next?.name) }
        case .view(let base, let view, _):
            moveView(view, of: base, entries, from: from, to: destination)
        case .group(nil):
            break
        }
    }

    /// A view moves among its base's views only: dropped anywhere else,
    /// it stays where it was.
    private func moveView(_ view: ViewConfig, of base: SidebarNode, _ entries: [SidebarEntry], from: Int, to destination: Int) {
        var others = entries
        others.remove(at: from)
        let to = destination > from ? destination - 1 : destination
        guard to > 0, others[to - 1].base?.id == base.id || others[to - 1].view(of: base) != nil else { return }
        let below = to < others.count ? others[to].view(of: base) : nil
        withAnimation(Theme.motion) { model.moveView(view.id, before: below?.id, in: base) }
    }

    /// The list moves the rows of Favorites, the views under a favorite
    /// among them; the favorites are moved by their own order. A favorite
    /// dropped between a base and its views goes after them.
    private func moveFavorite(_ entries: [SidebarEntry], from source: IndexSet, to destination: Int) {
        guard let from = source.first, entries.indices.contains(from) else { return }
        if case .view(let base, let view, _) = entries[from] {
            moveView(view, of: base, entries, from: from, to: destination)
            return
        }
        let bases = entries.filter { !$0.isView }
        guard let index = bases.firstIndex(where: { $0.id == entries[from].id }) else { return }
        let to = entries[..<min(destination, entries.count)].filter { !$0.isView }.count
        withAnimation(Theme.motion) { model.moveFavorites(from: [index], to: to) }
    }

    /// Home is shown when no base is. A base is selected under Favorites
    /// or in its category, as it was picked; once unfolded, its open view.
    private var selection: Binding<SidebarItem?> {
        Binding(
            get: {
                guard let id = window.selectedBaseID else { return .home }
                let favorite = isFavoriteSelected && model.favoriteBases.contains { $0.id == id }
                if let base = model.base(id: id), unfolded.contains(SidebarEntry.base(base, favorite: favorite).id),
                   !base.unfoldedViews.isEmpty, let view = window.currentView {
                    return .view(base: id, view: view.id, favorite: favorite)
                }
                return favorite ? .favorite(id) : .base(id)
            },
            set: { item in
                switch item {
                case .home:
                    window.selectedBaseID = nil
                case .base(let id):
                    isFavoriteSelected = false
                    window.selectedBaseID = id
                case .favorite(let id):
                    isFavoriteSelected = true
                    window.selectedBaseID = id
                case .view(let id, let view, let favorite):
                    isFavoriteSelected = favorite
                    window.selectedBaseID = id
                    window.selectView(view)
                case nil:
                    break
                }
            })
    }

    private func expanded(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !collapsed.contains(id) },
            set: { isExpanded in
                if isExpanded { collapsed.remove(id) } else { collapsed.insert(id) }
            })
    }
}

/// A row of the sidebar's list of bases: a title, a base under it, or a
/// view of an unfolded base under the base. A favorite's rows are told
/// from their twins in the base's category.
private enum SidebarEntry: Identifiable {
    /// A category's title, or nil for the bases in none.
    case group(SidebarNode?)
    case base(SidebarNode, favorite: Bool)
    case view(SidebarNode, ViewConfig, favorite: Bool)

    var id: String {
        switch self {
        case .group(let category): "group:" + (category?.id ?? "·")
        case .base(let base, let favorite): (favorite ? "★" : "") + "base:" + base.id
        case .view(let base, let view, let favorite): (favorite ? "★" : "") + "view:" + base.id + "/" + view.id
        }
    }

    /// What the list selects with the row.
    var item: SidebarItem? {
        switch self {
        case .group: nil
        case .base(let base, let favorite): favorite ? .favorite(base.id) : .base(base.id)
        case .view(let base, let view, let favorite): .view(base: base.id, view: view.id, favorite: favorite)
        }
    }

    var isGroup: Bool {
        if case .group = self { true } else { false }
    }

    var isView: Bool {
        if case .view = self { true } else { false }
    }

    var category: SidebarNode? {
        if case .group(let category) = self { category } else { nil }
    }

    var base: SidebarNode? {
        if case .base(let base, _) = self { base } else { nil }
    }

    /// The view of `base` this row shows, if it is one.
    func view(of base: SidebarNode) -> ViewConfig? {
        if case .view(let other, let view, _) = self, other.id == base.id { view } else { nil }
    }
}

/// The rows whose views are unfolded, by their ids, kept in the defaults
/// as one line each and read once.
private struct UnfoldedRows {
    private static let key = "Sidebar.unfoldedBases"
    private var ids = Set(UserDefaults.standard.string(forKey: UnfoldedRows.key)?.split(separator: "\n").map(String.init) ?? [])

    func contains(_ id: String) -> Bool { ids.contains(id) }

    mutating func set(_ id: String, _ isOn: Bool) {
        guard isOn != ids.contains(id) else { return }
        if isOn { ids.insert(id) } else { ids.remove(id) }
        UserDefaults.standard.set(ids.sorted().joined(separator: "\n"), forKey: Self.key)
    }
}

extension SidebarNode {
    /// The views a base's row unfolds: none while its notes are locked.
    fileprivate var unfoldedViews: [ViewConfig] {
        guard isOpen, kind == .base || kind == .lockedBase else { return [] }
        return config?.views ?? [.defaultList]
    }
}

/// A title over bases, drawn as the list's own section titles are, with
/// the chevron that folds them under the pointer. A category's title has
/// its menu and moves as its bases do.
private struct GroupTitle: View {
    let category: SidebarNode?
    @Binding var isExpanded: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Text(category?.name ?? String(localized: "Bases"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .padding(.leading, -4)
            Spacer(minLength: 0)
            Button {
                withAnimation(Theme.motion) { isExpanded.toggle() }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 16, height: 16)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .opacity(isHovered || !isExpanded ? 1 : 0)
            .help(isExpanded ? String(localized: "Hide") : String(localized: "Show"))
        }
        .padding(.top, 11)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .selectionDisabled()
        .listRowBackground(Color.clear)
        .contextMenu {
            if let category { CategoryMenu(name: category.name) }
        }
    }
}

/// A base: its icon, its name, a padlock if it is locked, and its count.
/// The list drags it to reorder it or to another category; notes dropped
/// on it move there.
private struct BaseRow: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    var isFavoriteRow = false
    var isSelected = false
    /// Whether its views show under it; nil when it has none to show.
    var isUnfolded: Binding<Bool>?
    @State private var isHovered = false

    var body: some View {
        Label {
            HStack(spacing: 4) {
                Text(base.name)
                LockMark(base: base)
            }
        } icon: {
            BaseIcon(base: base)
                .opacity(isUnfolded != nil && isHovered ? 0 : 1)
                .overlay {
                    if let isUnfolded, isHovered { UnfoldArrow(isUnfolded: isUnfolded) }
                }
        }
        .badge(base.isOpen ? model.noteCount(of: base) : 0)
        .tag(isFavoriteRow ? SidebarItem.favorite(base.id) : .base(base.id))
        .sidebarRow(base: base, isFavoriteRow: isFavoriteRow, isSelected: isSelected, isHovered: $isHovered)
        // What other categories, and Favorites, are given when it is
        // dragged there.
        .itemProvider {
            BaseDrag.begin()
            let provider = NSItemProvider(object: DragPayload.node(base.id).text as NSString)
            provider.registerDataRepresentation(forTypeIdentifier: BaseRow.nodeDrag, visibility: .ownProcess) { done in
                done(Data(base.id.utf8), nil)
                return nil
            }
            return provider
        }
        .contextMenu { BaseMenu(base: base, anchor: isFavoriteRow ? .favorites : .sidebar) }
        .iconPicker(for: base.id, at: isFavoriteRow ? .favorites : .sidebar)
    }

    /// The type a dragged base carries besides its text, so a row tells
    /// it from a note before reading it.
    static let nodeDrag = "com.zakblf.agate.base"
}

/// In place of a base's icon while the pointer is over its row: an arrow
/// on a gray circle, darker than the row's, pointing right, then down
/// once a click unfolds the base's views under it. A click on the name
/// still opens the base.
private struct UnfoldArrow: View {
    @Binding var isUnfolded: Bool
    static let size: CGFloat = 20
    /// From the icon's center to that of the row's rounded end.
    static let shift: CGFloat = -4

    var body: some View {
        Button {
            withAnimation(Theme.motion) { isUnfolded.toggle() }
        } label: {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isUnfolded ? 90 : 0))
                .frame(width: Self.size, height: Self.size)
                .background(Circle().fill(Theme.hover))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        // Set in from the row's capsule as much on the left as above and
        // below: on the center of the capsule's rounded end.
        .offset(x: Self.shift)
        .help(isUnfolded ? String(localized: "Hide Views") : String(localized: "Show Views"))
    }
}

/// A view of an unfolded base, under it: its icon and its name, set in
/// past the base's icon. A click opens the base on it; the list drags it
/// among the base's views; notes dropped on it go into the base.
private struct ViewRow: View {
    let base: SidebarNode
    let view: ViewConfig
    var isFavoriteRow = false
    var isSelected = false
    @State private var isHovered = false

    var body: some View {
        Label {
            Text(view.name)
                .foregroundStyle(isSelected ? .primary : .secondary)
        } icon: {
            IconImage(icon: view.iconChoice, style: view.iconStyle(.secondary), size: 14)
        }
        .padding(.leading, 22)
        .tag(SidebarItem.view(base: base.id, view: view.id, favorite: isFavoriteRow))
        .sidebarRow(base: base, isFavoriteRow: isFavoriteRow, isSelected: isSelected, isHovered: $isHovered)
    }
}

extension View {
    /// What a base's and a view's rows share: the pointer followed across
    /// the whole row, the capsule behind it, and notes dropped on it going
    /// into the base, the row lit while they are held over it.
    fileprivate func sidebarRow(base: SidebarNode, isFavoriteRow: Bool, isSelected: Bool, isHovered: Binding<Bool>) -> some View {
        modifier(SidebarRowChrome(base: base, isFavoriteRow: isFavoriteRow, isSelected: isSelected, isHovered: isHovered))
    }
}

private struct SidebarRowChrome: ViewModifier {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    let isFavoriteRow: Bool
    let isSelected: Bool
    @Binding var isHovered: Bool
    @State private var isDropTarget = false

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
            .listRowBackground(SelectionPill(isOn: isSelected, isHovered: isHovered))
            .background {
                // A note held over the row lights it, as a folder in Finder.
                Theme.rowShape
                    .fill(isDropTarget ? Theme.accentFill : .clear)
                    .padding(.horizontal, -6)
                    .animation(Theme.quick, value: isDropTarget)
            }
            .onDrop(of: BaseDrag.shared.isOn ? [] : [.plainText, .fileURL], delegate: NoteDrop(base: base, isFavoriteRow: isFavoriteRow, model: model, isTargeted: $isDropTarget))
    }
}

/// Whether a base of the sidebar is being dragged: the list moves it, in
/// its category or into another, so the rows stop taking drops meanwhile,
/// which would hold it over them instead of opening a gap between them.
/// The drag is over by the next click, key or scroll, which ends it here.
@MainActor
@Observable
final class BaseDrag {
    static let shared = BaseDrag()
    private(set) var isOn = false
    @ObservationIgnored private var monitor: Any?

    static var isOn: Bool { shared.isOn }

    static func begin() {
        if !shared.isOn { shared.isOn = true }
        guard shared.monitor == nil else { return }
        shared.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { event in
            MainActor.assumeIsolated { BaseDrag.end() }
            return event
        }
    }

    static func end() {
        if shared.isOn { shared.isOn = false }
        if let monitor = shared.monitor { NSEvent.removeMonitor(monitor) }
        shared.monitor = nil
    }
}

/// Notes dropped on a base move into it; notes, PDFs and images dropped
/// from the Finder are copied into it. A base dragged over a row is the
/// list's to move: the row lets it through.
private struct NoteDrop: DropDelegate {
    let base: SidebarNode
    let isFavoriteRow: Bool
    let model: AppModel
    @Binding var isTargeted: Bool

    func validateDrop(info: DropInfo) -> Bool {
        guard !BaseDrag.isOn else { return false }
        if info.hasItemsConforming(to: FileDrop.types) {
            return base.kind == .base || base.kind == .lockedBase
        }
        guard base.kind == .base, let provider = info.itemProviders(for: [.plainText]).first else { return false }
        return !provider.hasItemConformingToTypeIdentifier(BaseRow.nodeDrag)
    }

    func dropEntered(info: DropInfo) {
        isTargeted = validateDrop(info: info)
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        guard validateDrop(info: info) else { return false }
        if info.hasItemsConforming(to: FileDrop.types) {
            let base = base
            FileDrop.load(info.itemProviders(for: FileDrop.types)) { files in
                guard let base = model.base(id: base.id) else { return }
                model.addFiles(files, to: base)
            }
            return true
        }
        guard let provider = info.itemProviders(for: [.plainText]).first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { text, _ in
            guard let text = text as? String, let payload = try? DragPayload(text: text), payload.kind == .item else { return }
            Task { @MainActor in
                guard let item = model.item(atPath: payload.id), let base = model.base(id: base.id) else { return }
                model.move(item, to: base)
            }
        }
        return true
    }
}

/// The bottom of the sidebar: iCloud downloads while there are some. The
/// vault switcher is in the toolbar.
private struct SidebarFooter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.syncStatus.isDownloading {
            Label(
                model.syncStatus.pending.count == 1
                    ? String(localized: "Downloading 1 file from iCloud")
                    : String(localized: "Downloading \(model.syncStatus.pending.count) files from iCloud"),
                systemImage: "icloud.and.arrow.down")
                .font(Theme.small)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
        }
    }
}

/// Behind the selected row, in place of the system's highlight, which
/// the list draws no more: the flat gray of `Theme.hover`, as Notion's;
/// a row under the pointer takes the same gray, fainter.
struct SelectionPill: View {
    let isOn: Bool
    var isHovered = false

    var body: some View {
        Theme.rowShape
            .fill(Theme.hover)
            .opacity(isOn ? 1 : (isHovered ? 0.6 : 0))
            .padding(.horizontal, 10)
            .padding(.vertical, 1)
    }
}

/// Inside the list: the rows keep their selection, for the keys, without
/// the system's highlight, and the line the system draws under the
/// toolbar, over rows scrolled beneath it, is taken off.
struct ListTuner: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Tuner() }
    func updateNSView(_ view: NSView, context: Context) {}

    final class Tuner: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let scrollView = enclosingScrollView { ScrollEdgeFollower.attach(to: scrollView) }
            tune()
            DispatchQueue.main.async { [weak self] in self?.tune() }
            // The list's blur under the toolbar is set as it first draws.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.tune() }
        }

        override func layout() {
            super.layout()
            tune()
        }

        private func tune() {
            var view = superview
            while let current = view, !(current is NSTableView) { view = current.superview }
            if let table = view as? NSTableView, table.selectionHighlightStyle != .none {
                table.selectionHighlightStyle = .none
            }
            enclosingScrollView?.tuneScrollEdges()
        }
    }
}

/// The chats kept for this vault, newest first: the last five, then all of
/// them once asked. A click opens one in the chat column.
private struct ChatRows: View {
    @Environment(WindowModel.self) private var window
    let chats: ChatLibrary
    @State private var showsAll = false

    var body: some View {
        let all = chats.conversations
        ForEach(showsAll ? all : Array(all.prefix(5))) { conversation in
            Button {
                window.chat.open(conversation)
                window.isChatVisible = true
            } label: {
                Label(conversation.displayTitle, systemImage: "bubble.left")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .listRowBackground(SelectionPill(isOn: window.isChatVisible && window.chat.conversation.id == conversation.id))
            .contextMenu {
                Button("Delete Chat", role: .destructive) {
                    if window.chat.conversation.id == conversation.id { window.chat.startNew() }
                    chats.delete(conversation.id)
                }
            }
        }
        if all.count > 5 {
            Button(showsAll ? String(localized: "Show Fewer") : String(localized: "All Chats")) {
                withAnimation(Theme.motion) { showsAll.toggle() }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.secondaryText)
        }
    }
}
