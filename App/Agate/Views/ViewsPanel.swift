import SwiftUI
import VaultKit

/// The views of the open base, as the rows of a menu, in Options › Views,
/// or under the toolbar's views as one is renamed or its options open
/// from a command: each lights under the pointer; a click opens a view;
/// the arrow at its end opens its options in the panel, with its pages;
/// held a moment, or dragged at once, it lifts and follows the pointer,
/// the others sliding aside;
/// a right click renames, duplicates or deletes it, and New View adds one,
/// its name typed at once.
struct ViewsPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    /// Shown as a page of the Options panel: a click on a view, or its
    /// arrow, opens its options on the next page, and no check marks the
    /// open one, which the toolbar shows.
    var inOptions = false
    /// Closes the panel, once a view is picked.
    let close: () -> Void
    /// The view whose name is typed in place.
    @State private var renamingID: String?
    @State private var name = ""
    @FocusState private var isNameFocused: Bool
    @State private var reorder = PanelReorder()
    /// The row the pointer went down on, whether it moved before the
    /// row lifted, and the wait for it to lift.
    @State private var pressedID: String?
    @State private var pressMoved = false
    @State private var holdTask: Task<Void, Never>?
    /// Whether the page that makes a new view shows, in place of the list.
    @State private var isAdding = false

    static let rowHeight: CGFloat = 28
    static let width: CGFloat = 240
    /// As wide as the Options panel's pages.
    private static let optionsWidth: CGFloat = 300
    private static let spacing: CGFloat = 2
    private static let maxRows = 10

    private var views: [ViewConfig] {
        window.selectedBase?.config?.views ?? [.defaultList]
    }

    /// The views in the order shown: as dragged while a row is.
    private var shownViews: [ViewConfig] {
        guard reorder.id != nil else { return views }
        return reorder.order.compactMap { id in views.first { $0.id == id } }
    }

    var body: some View {
        Group {
            if window.optionsInViews, !window.optionsPath.isEmpty, let base = window.selectedBase {
                options(base)
            } else if isAdding {
                NewViewPage(cancel: { isAdding = false }) { type, name in
                    isAdding = false
                    model.addView(type, named: name)
                    close()
                }
            } else {
                list
            }
        }
        .onAppear(perform: followRenaming)
        .onChange(of: window.renamingViewID) { followRenaming() }
    }

    /// The open view's options, as the Options panel shows them, with a
    /// way back to the views.
    private func options(_ base: SidebarNode) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if window.optionsPath.count == 1 {
                InspectorBackHeader(title: String(localized: "Views")) {
                    window.optionsPath = []
                    window.optionsInViews = false
                }
                .padding(.top, 6)
            }
            OptionsInspector()
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical) {
                VStack(spacing: Self.spacing) {
                    ForEach(shownViews) { view in
                        row(view)
                    }
                }
            }
            .scrollDisabled(views.count <= Self.maxRows)
            .scrollBounceBehavior(.basedOnSize)
            .scrollEdgeEffectHidden(true, for: .all)
            .frame(height: CGFloat(min(views.count, Self.maxRows)) * (Self.rowHeight + Self.spacing) - Self.spacing)
            Divider()
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
            NewViewRow(showsCheck: !inOptions) {
                endRenaming(keep: true)
                // In Options, the page that makes a view is the panel's
                // next page, under its one header; in the menu, it takes
                // the list's place.
                if inOptions {
                    window.optionsPath.append(.newView)
                } else {
                    isAdding = true
                }
            }
        }
        .padding(6)
        .frame(width: inOptions ? Self.optionsWidth : Self.width)
    }

    private func row(_ view: ViewConfig) -> some View {
        let isDragged = reorder.id == view.id
        return ViewRow(
            view: view, isOpen: window.currentView?.id == view.id, showsCheck: !inOptions, isDragged: isDragged,
            name: renamingID == view.id ? $name : nil, isNameFocused: $isNameFocused,
            endRenaming: endRenaming,
            showOptions: { showOptions(of: view) },
            // A click opens the view, or its options in Options; held a
            // moment, the row lifts and follows the pointer. In the
            // window's space: the row moves.
            press: DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { press(view.id, $0) }
                .onEnded { release(view, $0) }
        )
        // Return opens the view, → its options, as a click and its arrow.
        .menuItem(open: { showOptions(of: view) }) { pick(view) }
        .panelReorderPosition(view.id, drag: reorder)
        .contextMenu {
            MenuEntriesView(entries: model.viewMenu(for: view, views: views))
        }
    }

    /// The view's options, in the panel: the view opens first, so they
    /// are about the view shown.
    private func showOptions(of view: ViewConfig) {
        endRenaming(keep: true)
        if window.currentView?.id != view.id { window.selectView(view.id) }
        if inOptions {
            window.optionsPath.append(.view)
        } else {
            window.showViewOptions()
        }
    }

    // MARK: Clicking and dragging a view

    private func press(_ id: String, _ value: DragGesture.Value) {
        guard renamingID == nil else { return }
        if pressedID != id {
            pressedID = id
            pressMoved = false
            holdTask?.cancel()
            holdTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, pressedID == id, !pressMoved, views.count > 1 else { return }
                lift(id)
            }
        }
        if reorder.id == nil, hypot(value.translation.width, value.translation.height) > 4 {
            // Moved before the hold: the row lifts at once, no click.
            pressMoved = true
            holdTask?.cancel()
            if views.count > 1 { lift(id) }
        }
        if reorder.id == id {
            reorder.update(translation: value.translation.height, step: Self.rowHeight + Self.spacing)
        }
    }

    private func release(_ view: ViewConfig, _ value: DragGesture.Value) {
        holdTask?.cancel()
        holdTask = nil
        pressedID = nil
        if reorder.id != nil {
            drop()
        } else if !pressMoved, renamingID == nil {
            pick(view)
        }
    }

    /// A view clicked, or lit and Return pressed: it opens, or, in
    /// Options, its options do.
    private func pick(_ view: ViewConfig) {
        if inOptions {
            showOptions(of: view)
        } else {
            window.selectView(view.id)
            close()
        }
    }

    /// The row held long enough lifts, ready to be dragged.
    private func lift(_ id: String) {
        withAnimation(Theme.quick) { reorder.begin(id, in: views.map(\.id)) }
    }

    /// The row settles in its place, and the base keeps the new order.
    private func drop() {
        if reorder.didMove, let id = reorder.id, let index = reorder.order.firstIndex(of: id) {
            let below = reorder.order.dropFirst(index + 1).first
            model.moveView(id, before: below)
        }
        withAnimation(Theme.motion) { reorder = PanelReorder() }
    }

    // MARK: Renaming

    /// A view just added, or picked for Rename, has its name typed here.
    private func followRenaming() {
        guard let id = window.renamingViewID, let view = views.first(where: { $0.id == id }) else { return }
        window.renamingViewID = nil
        renamingID = id
        name = view.name
        DispatchQueue.main.async { isNameFocused = true }
    }

    private func endRenaming(keep: Bool) {
        guard let id = renamingID else { return }
        renamingID = nil
        let typed = name.trimmingCharacters(in: .whitespaces)
        guard keep, !typed.isEmpty, let view = views.first(where: { $0.id == id }), view.name != typed else { return }
        model.renameView(view, to: typed)
    }
}

/// A row of the panel, lit under the pointer as a menu's item is, with
/// the arrow to its options at its end; it lifts while dragged.
private struct ViewRow<Press: Gesture>: View {
    let view: ViewConfig
    let isOpen: Bool
    /// Whether a check marks the open view.
    let showsCheck: Bool
    let isDragged: Bool
    /// The name being typed, while the view is renamed.
    let name: Binding<String>?
    var isNameFocused: FocusState<Bool>.Binding
    let endRenaming: (Bool) -> Void
    let showOptions: () -> Void
    /// Clicks and drags on the row, but on its arrow.
    let press: Press
    @Environment(\.menuItemLit) private var lit

    var body: some View {
        HStack(spacing: 0) {
            label
                .contentShape(.rect)
                .gesture(press, isEnabled: name == nil)
            if name == nil {
                OptionsArrow(action: showOptions)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 3)
        .frame(height: ViewsPanel.rowHeight)
        .background {
            Theme.rowShape
                .fill(isDragged ? AnyShapeStyle(.background) : AnyShapeStyle(lit == true && name == nil ? Theme.fill : .clear))
                .shadow(color: .black.opacity(isDragged ? 0.18 : 0), radius: 6, y: 2)
        }
        .scaleEffect(isDragged ? 1.02 : 1)
        .animation(Theme.quick, value: lit)
    }

    private var label: some View {
        HStack(spacing: 8) {
            if showsCheck {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .opacity(isOpen ? 1 : 0)
                    .frame(width: 14)
            }
            IconImage(icon: view.iconChoice, style: isOpen ? view.iconStyle(.primary) : view.iconStyle(.secondary))
                .font(.system(size: 13))
                .frame(width: 18)
            if let name {
                TextField("View Name", text: name)
                    .textFieldStyle(.gray)
                    .controlSize(.small)
                    .focused(isNameFocused)
                    .onSubmit { endRenaming(true) }
                    .onExitCommand { endRenaming(false) }
            } else {
                Text(view.name)
                    .fontWeight(isOpen ? .semibold : .regular)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
        }
        .frame(maxHeight: .infinity)
    }
}

/// The arrow at a view's end, lit under the pointer, opening its options.
private struct OptionsArrow: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isHovered ? .primary : .tertiary)
                .frame(width: 22, height: 22)
                .background(Circle().fill(isHovered ? Theme.hover : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("View Options")
        .accessibilityLabel("View Options")
        .animation(Theme.quick, value: isHovered)
    }
}

/// New View, as the panel's last row: it opens the page that makes one.
private struct NewViewRow: View {
    /// Whether the rows keep room for the open view's check, to line up
    /// with them.
    let showsCheck: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if showsCheck {
                    Color.clear.frame(width: 14, height: 1)
                }
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 18)
                Text("New View")
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(height: ViewsPanel.rowHeight)
            .modifier(RowFill())
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .menuItem(opensPage: true, action)
    }
}

/// New View's fill, lit by the pointer or the keys.
private struct RowFill: ViewModifier {
    @Environment(\.menuItemLit) private var lit

    func body(content: Content) -> some View {
        content
            .background(Theme.rowShape.fill(lit == true ? Theme.hover : .clear))
            .animation(Theme.quick, value: lit)
    }
}

/// The page that makes a view: its name, then the three layouts, each
/// drawn as the view it makes, then Create. The name follows the layout
/// picked until it is typed over.
struct NewViewPage: View {
    /// Whether the page draws its own way back: not in Options, whose
    /// header already leads back to the views.
    var showsHeader = true
    let cancel: () -> Void
    let create: (ViewType, String) -> Void
    @State private var type: ViewType = .list
    @State private var name = ViewType.list.defaultName
    @State private var isNameTyped = false
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsHeader {
                PanelHeader(back: String(localized: "Views"), title: String(localized: "New View"), goBack: cancel)
                    .padding(.horizontal, -8)
                    .padding(.top, -8)
            }
            TextField("View Name", text: $name)
                .textFieldStyle(.gray)
                .controlSize(.large)
                .focused($isNameFocused)
                .onSubmit { create(type, name) }
                .onChange(of: name) { _, typed in
                    if typed != type.defaultName { isNameTyped = true }
                }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(ViewType.layouts, id: \.self) { layout in
                    LayoutTile(type: layout, isOn: layout == type) {
                        type = layout
                        if !isNameTyped || name.trimmingCharacters(in: .whitespaces).isEmpty {
                            name = layout.defaultName
                            isNameTyped = false
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Create") { create(type, name) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .accentTint()
            }
            .controlSize(.large)
        }
        .panelPage()
        .padding(.bottom, 2)
        .onAppear { DispatchQueue.main.async { isNameFocused = true } }
    }
}

/// A layout to pick: its drawing and its name, outlined in the accent when
/// picked.
private struct LayoutTile: View {
    let type: ViewType
    let isOn: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 6) {
                LayoutDrawing(type: type)
                    .frame(height: 58)
                    .background(Theme.page, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).strokeBorder(.quaternary, lineWidth: 0.5))
                Text(type.defaultName)
                    .font(.subheadline.weight(.semibold))
            }
            .padding(6)
        }
        .buttonStyle(.tile(chosen: isOn))
        .accessibilityLabel(type.defaultName)
    }
}

/// A view drawn small, as Agate shows it: the list's rows with their
/// cover, the table's columns, the cards' covers.
private struct LayoutDrawing: View {
    let type: ViewType
    private let ink = Color.primary.opacity(0.16)
    private let faint = Color.primary.opacity(0.07)

    var body: some View {
        Group {
            switch type {
            case .list: list
            case .table: table
            case .cards: cards
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func line(_ width: CGFloat, _ color: Color? = nil) -> some View {
        GeometryReader { proxy in
            Capsule().fill(color ?? ink).frame(width: proxy.size.width * width)
        }
        .frame(height: 3)
    }

    private var list: some View {
        VStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2.5).fill(ink).frame(width: 11, height: 11)
                    VStack(spacing: 2) {
                        line(0.85)
                        line(0.5, faint)
                    }
                }
            }
        }
    }

    private var table: some View {
        GeometryReader { proxy in
            let widths = [0.42, 0.29, 0.29].map { proxy.size.width * $0 }
            VStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<3, id: \.self) { column in
                            line(row == 0 ? 0.55 : [0.75, 0.6, 0.45][column], row == 0 ? Color.primary.opacity(0.3) : ink)
                                .padding(.horizontal, 3)
                                .frame(width: widths[column], height: 11)
                                .overlay(alignment: .trailing) {
                                    if column < 2 { Rectangle().fill(faint).frame(width: 0.5) }
                                }
                        }
                    }
                    .background(row == 0 ? faint : .clear)
                    .overlay(alignment: .bottom) { Rectangle().fill(faint).frame(height: 0.5) }
                }
            }
            .clipShape(.rect(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(faint, lineWidth: 0.5))
        }
    }

    private var cards: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
            ForEach(0..<4, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 2) {
                    Rectangle().fill(ink).frame(height: 12)
                    line(0.6, Color.primary.opacity(0.28))
                        .padding(.horizontal, 3)
                        .padding(.bottom, 3)
                }
                .clipShape(.rect(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(faint, lineWidth: 0.5))
            }
        }
    }
}
