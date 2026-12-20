import SwiftUI
import VaultKit

/// A base page: the open view and the note panel on the right.
/// The note panel sits below the
/// window's toolbar, so nothing in it moves when a note opens. On Home, it
/// keeps the base shown last, hidden.
///
/// It takes nothing from the page around, which SwiftUI works out again on
/// each click, and keeps no stored setting, so that page leaves it alone:
/// it is worked out once, when what it reads here changes.
struct BaseView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        ZStack {
            if let base = window.pageBase {
                page(of: base)
            }
        }
        .background(Theme.well)
    }

    @ViewBuilder
    private func page(of base: SidebarNode) -> some View {
        let view = window.currentView ?? .defaultList
        // Every view has the same layout, so a switch swaps the content
        // alone: a view with a layout of its own made SwiftUI rebuild the
        // window's toolbar each time it came or went.
        GeometryReader { proxy in
            HStack(spacing: 0) {
                content(base, view)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                NotePanel(
                    item: window.isNoteExpanded ? nil : window.selectedItem,
                    totalWidth: proxy.size.width,
                    baseID: base.id,
                    baseWidth: base.config?.notePanelWidth)
            }
        }
    }

    // MARK: Layout

    @ViewBuilder
    private func content(_ base: SidebarNode, _ view: ViewConfig) -> some View {
        if showsEmptyState(base, view) {
            emptyState(base, view)
        } else {
            NotesView()
        }
    }

    // MARK: Empty states

    /// Every view says why it is empty, the same way, with the button
    /// that starts it again.
    private func showsEmptyState(_ base: SidebarNode, _ view: ViewConfig) -> Bool {
        window.loadedBaseID == base.id && window.visibleItems.isEmpty
    }

    @ViewBuilder
    private func emptyState(_ base: SidebarNode, _ view: ViewConfig) -> some View {
        if window.items.isEmpty {
            EmptyState(
                systemImage: "doc",
                message: String(localized: "No notes yet."),
                actionTitle: String(localized: "New Note")
            ) {
                model.createNote(in: base)
            }
        } else {
            EmptyState(
                systemImage: "line.3.horizontal.decrease",
                message: String(localized: "No notes match these filters."),
                actionTitle: String(localized: "Clear Filters")
            ) {
                var cleared = view
                cleared.filter = nil
                model.updateView(cleared)
            }
        }
    }
}

/// The open note on the right of the other views. Its edge is dragged
/// to resize it; the view keeps at least 320 points. Each base keeps its
/// own width, in its `base.json`; a base never resized takes the width
/// dragged last in any base. The page hands over the base's id and width
/// alone, so the panel is worked out again only when they change.
///
/// Closed, the panel takes no room and keeps the note shown last past the
/// window's edge, hidden, so the next note opens in the same editor rather
/// than one made afresh, as it does while a note is open. A locked note is
/// let go, so it leaves memory once closed, and so is a PDF or an image,
/// which has a view of its own each time.
private struct NotePanel: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    /// The note open; nil once the panel is closed.
    let item: BaseItem?
    let totalWidth: CGFloat
    /// The base shown, and the width its `base.json` keeps for the panel.
    let baseID: String
    let baseWidth: Double?
    /// The width dragged last in any base, for a base that keeps none.
    @AppStorage("notePanelWidth") private var savedPanelWidth = 480.0
    /// The width while the panel's edge is dragged, and when the drag began.
    @State private var dragPanelWidth: Double?
    @State private var dragStartWidth: Double?
    /// The note shown last, which the closed panel keeps.
    @State private var kept: BaseItem?
    /// Whether the panel is in its room. The room is taken at once as the
    /// note opens, so the view is laid out once, its cards gliding to
    /// their places, and the panel slides into it from the right on
    /// `Theme.slide`, as a note opening over the page does; it slides out
    /// on `Theme.slideBack` before the room is given back.
    @State private var isIn = false
    /// The note the panel showed as it closes, until it is shut.
    @State private var closing: BaseItem?
    /// The note open last, to show as the panel closes.
    @State private var lastShown: BaseItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        let maxWidth = max(320, min(900, Double(totalWidth) - 320))
        let width = min(max(dragPanelWidth ?? baseWidth ?? savedPanelWidth, 320), maxWidth)
        let isOpen = item != nil
        HStack(spacing: 0) {
            if isOpen || closing != nil {
                SplitDivider { delta in
                    let start = dragStartWidth ?? width
                    dragStartWidth = start
                    dragPanelWidth = min(max(start - Double(delta), 320), maxWidth)
                } onEnd: {
                    if let dragPanelWidth { save(dragPanelWidth.rounded()) }
                    dragPanelWidth = nil
                    dragStartWidth = nil
                }
            }
            if let note = item ?? closing ?? kept {
                KeptHost(value: note, isShown: isOpen || closing != nil, onEscape: { window.selectedItemID = nil }) { note in
                    ItemDetailView(item: note)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .environment(model)
                        .environment(window)
                        .environment(\.isNotePanel, true)
                }
                .frame(width: width)
                .frame(maxHeight: .infinity)
            }
        }
        .offset(x: isIn ? 0 : width + 2)
        .frame(width: isOpen || closing != nil ? nil : 0, alignment: .leading)
        .clipped()
        .onChange(of: isOpen, initial: true) { wasOpen, isOpen in
            guard wasOpen != isOpen, !reduceMotion else {
                isIn = isOpen
                closing = nil
                return
            }
            if isOpen {
                closing = nil
                withAnimation(Theme.slide) { isIn = true }
            } else {
                closing = kept ?? lastShown
                // Away on the same path backwards, its room given back as
                // it has left.
                withAnimation(Theme.slideBack) {
                    isIn = false
                } completion: {
                    if !isIn { closing = nil }
                }
            }
        }
        .onChange(of: item?.id, initial: true) {
            if let item { lastShown = item }
            if let item {
                kept = item.kind == .note && !item.isSealedWhole ? item : nil
            } else if let kept {
                // What was typed in the note is written as it closes.
                model.session?.document(at: kept.url)?.save()
            }
        }
    }
}

extension NotePanel {
    /// Keeps the width in the base's `base.json`, and as the one a base
    /// never resized starts from.
    fileprivate func save(_ width: Double) {
        savedPanelWidth = width
        guard width != baseWidth, let base = model.base(id: baseID) else { return }
        model.updateConfig(of: base) { $0.notePanelWidth = width }
    }
}

/// The line between the view and the note panel. Dragging it resizes the
/// panel; `onDrag` gets the distance from where the drag started.
private struct SplitDivider: View {
    let onDrag: (CGFloat) -> Void
    let onEnd: () -> Void

    var body: some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(width: 8)
                    .contentShape(.rect)
                    .pointerStyle(.columnResize)
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { onDrag($0.translation.width) }
                            .onEnded { _ in onEnd() })
            }
            .zIndex(1)
    }
}
