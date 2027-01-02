import SwiftUI
import VaultKit
import UniformTypeIdentifiers

// MARK: Buttons of a page

/// What a round tool button holds, on its Liquid Glass.
struct RoundLabel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .foregroundStyle(Color.primary)
            .frame(width: Theme.buttonSize, height: Theme.buttonSize)
            .glassEffect(.regular.interactive(), in: .circle)
            .contentShape(.circle)
    }
}

/// A round tool button with an SF Symbol.
struct RoundButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // As the buttons of the system's toolbars, whose symbols are large.
            RoundLabel {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .medium))
                    .imageScale(.large)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A choice of a `TabStrip`.
struct TabItem<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    var icon: IconChoice?
}

/// The app's one bar of tabs, for what changes the notes under it: a base's
/// views, the kinds of recent notes, Home's collections, what search looks
/// for. The tabs share one glass capsule, the open one on a lighter
/// capsule; what follows them (a +) is in its own glass, the two merging as
/// they come close. The bar scrolls sideways when its tabs don't fit, the
/// one picked coming into sight.
struct TabStrip<ID: Hashable, Tab: View, Accessory: View>: View {
    let items: [TabItem<ID>]
    let selection: ID
    /// From the screen's edges.
    var inset: CGFloat = Theme.margin
    /// Only the open one says its name, as the Mac's views.
    var namesOpenOnly = false
    let pick: (ID) -> Void
    /// A tab as its page needs it: held, dragged, or with a menu.
    @ViewBuilder let tab: (ID, CapsuleTab) -> Tab
    @ViewBuilder let accessory: Accessory
    @Namespace private var namespace
    /// All the tabs side by side: the glass is no wider.
    @State private var natural: CGFloat = .infinity
    /// Which edges still have tabs out of sight.
    @State private var fade = TabScrollFade()

    /// Width of the fade at an edge that still has tabs out of sight.
    private static var fadeWidth: CGFloat { 18 }
    /// Kept between the glass's top and the scroll view: one that touches
    /// the status bar's area, as Home's does once up, takes its height for
    /// an inset and pushes its tabs out of the glass.
    private static var clearance: CGFloat { 1 }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(items) { item in
                        tab(item.id, CapsuleTab(
                            title: item.title, icon: item.icon, isSelected: item.id == selection,
                            showsTitle: !namesOpenOnly || item.id == selection || item.icon == nil, namespace: namespace
                        ) {
                            // The spring the Mac's views move on.
                            withAnimation(Theme.motion) { pick(item.id) }
                        })
                        .id(item.id)
                    }
                    accessory
                }
                .padding([.horizontal, .bottom], 4)
                .padding(.top, 4 - Self.clearance)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
                    // The glass follows the name that opens.
                    withAnimation(natural == .infinity ? nil : Theme.motion) { natural = width }
                }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            // Under a page's top, the page blurs there, not its tabs.
            .scrollEdgeEffectHidden(true, for: .all)
            .onScrollGeometryChange(for: TabScrollFade.self) { geometry in
                let minX = -geometry.contentInsets.leading
                let maxX = geometry.contentSize.width + geometry.contentInsets.trailing - geometry.containerSize.width
                let overflows = geometry.containerSize.width > 0 && maxX - minX > 0.5
                return TabScrollFade(
                    leading: overflows && geometry.contentOffset.x - minX > 0.5,
                    trailing: overflows && maxX - geometry.contentOffset.x > 0.5)
            } action: { _, next in
                fade = next
            }
            .frame(maxWidth: natural)
            .padding(.top, Self.clearance)
            // Narrowed, it keeps the open tab in sight.
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { _ in proxy.scrollTo(selection) }
            // An edge with tabs still out of sight fades inside the glass.
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(
                        colors: [fade.leading ? .clear : .black, .black],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .frame(width: Self.fadeWidth)
                    Color.black
                    LinearGradient(
                        colors: [.black, fade.trailing ? .clear : .black],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .frame(width: Self.fadeWidth)
                }
            }
            // The tabs scroll within the glass, which keeps its place.
            .clipShape(.capsule)
            .glassEffect(.regular, in: .capsule)
            .modifier(TabsPlace())
            .padding(.horizontal, inset)
            .padding(.vertical, 4)
            .onChange(of: selection) { _, id in
                withAnimation(Theme.motion) { proxy.scrollTo(id) }
            }
        }
        .dynamicTypeSize(...Theme.controlTypeLimit)
    }
}

extension TabStrip where Tab == CapsuleTab, Accessory == EmptyView {
    init(_ items: [TabItem<ID>], selection: Binding<ID>, inset: CGFloat = Theme.margin) {
        self.init(
            items: items, selection: selection.wrappedValue, inset: inset, pick: { selection.wrappedValue = $0 },
            tab: { _, tab in tab }, accessory: { EmptyView() })
    }
}

extension EnvironmentValues {
    /// How far a page's tabs have gone from the left of the page, under its
    /// name, to the middle, between Back and its buttons: from 0 to 1.
    @Entry var tabsCentering: CGFloat = 0
}

/// Where a `TabStrip` or a `TabMenu` narrower than its room stands. Alone in
/// reading it, so the tabs are not made again as they move.
private struct TabsPlace: ViewModifier {
    @Environment(\.tabsCentering) private var centering

    func body(content: Content) -> some View {
        LeadingToCenter(progress: centering) { content }
    }
}

/// Its one view from the leading edge, at 0, to the middle, at 1.
private struct LeadingToCenter: Layout {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(proposal) ?? .zero
        guard let width = proposal.width, width.isFinite else { return size }
        return CGSize(width: max(width, size.width), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let view = subviews.first else { return }
        let size = view.sizeThatFits(ProposedViewSize(bounds.size))
        let room = max(0, bounds.width - size.width)
        view.place(at: CGPoint(x: bounds.minX + room / 2 * progress, y: bounds.minY), proposal: ProposedViewSize(size))
    }
}

/// Which horizontal edges of a `TabStrip` still have tabs out of sight.
private struct TabScrollFade: Equatable {
    var leading = false
    var trailing = false
}

/// A page's tabs while all of them fit across it, a menu under the open
/// one's name otherwise, or when the options ask for one; `.scroll` keeps
/// the tabs always, scrolling sideways past the width.
struct TabsOrMenu<ID: Hashable, Tabs: View, Choices: View>: View {
    let items: [TabItem<ID>]
    var inset: CGFloat = Theme.margin
    var namesOpenOnly = false
    let selection: ID
    var style = ViewTabsStyle.auto
    /// What comes after the tabs in their strip.
    var accessoryWidth: CGFloat = 0
    @ViewBuilder let tabs: Tabs
    @ViewBuilder let menu: Choices
    /// The tabs side by side, and the page: its widest, as the tabs narrow
    /// on their way up beside Back.
    @State private var natural: CGFloat = 0
    @State private var page: CGFloat = 0

    var body: some View {
        Group {
            if style == .menu || (style != .scroll && natural + accessoryWidth > page - inset * 2) {
                menu
            } else {
                tabs
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Narrower by more than their way up takes: the iPhone was turned.
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { page = page - $0 > 200 ? $0 : max(page, $0) }
        .background(alignment: .leading) { measure }
    }

    private var measure: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                CapsuleTab(
                    title: item.title, icon: item.icon, isSelected: false,
                    showsTitle: !namesOpenOnly || item.id == selection || item.icon == nil, action: {})
            }
        }
        .padding(4)
        .fixedSize()
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { natural = $0 }
        .dynamicTypeSize(...Theme.controlTypeLimit)
        .hidden()
        .accessibilityHidden(true)
    }
}

/// A menu in place of a `TabStrip`, on the same glass: its button says the
/// open tab's icon, if tabs have one, and its name.
struct TabMenu<Choices: View>: View {
    /// What the tabs are, for VoiceOver.
    let label: LocalizedStringKey
    let title: String
    var icon: IconChoice?
    var inset: CGFloat = Theme.margin
    @ViewBuilder let choices: Choices

    var body: some View {
        Menu { choices } label: { button }
            .menuOrder(.fixed)
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(title)
            // At the tabs' place.
            .modifier(TabsPlace())
            .padding(.horizontal, inset)
            .padding(.vertical, 4)
            .dynamicTypeSize(...Theme.controlTypeLimit)
    }

    private var button: some View {
        HStack(spacing: 6) {
            if let icon {
                IconGlyph(icon: icon)
                    .font(.caption)
            }
            Text(title)
                .font(.subheadline)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 16)
        .frame(height: Theme.buttonSize)
        .contentShape(.capsule)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// A tab of a `TabStrip`, as the Mac's view tabs: every name in the same
/// black, the open one on a gray capsule, which slides to the next.
struct CapsuleTab: View {
    let title: String
    let icon: IconChoice?
    let isSelected: Bool
    var showsTitle = true
    /// Where the gray capsule slides between the tabs.
    var namespace: Namespace.ID?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    IconGlyph(icon: icon)
                        .font(.caption)
                }
                if showsTitle {
                    Text(title)
                        .font(.subheadline)
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity.animation(Theme.quick))
                }
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 14)
            .frame(minHeight: Theme.buttonSize - 8)
            .background {
                if isSelected, let namespace {
                    Capsule().fill(Theme.barChosen)
                        .matchedGeometryEffect(id: "chosen", in: namespace)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// An emoji, or a symbol in the color around it, at the font around it.
struct IconGlyph: View {
    let icon: IconChoice

    var body: some View {
        switch icon {
        case .emoji(let emoji): Text(emoji)
        case .symbol(let name): Image(systemName: name)
        }
    }
}

/// A base in one of the system's menus, its emoji or its symbol beside its
/// name, as in the Mac's.
struct BaseMenuLabel: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        IconMenuLabel(
            title: node.name, icon: IconChoice(model.baseIcon(node)) ?? .baseDefault)
    }
}

/// A name after its emoji or its symbol, in one of the system's menus. Such
/// a menu keeps no color of ours but a picture's, and sets an emoji only
/// among the letters.
struct IconMenuLabel: View {
    let title: String
    let icon: IconChoice

    var body: some View {
        Label {
            Text(title)
        } icon: {
            if let picture = icon.menuPicture { Image(uiImage: picture) }
        }
    }
}

extension IconChoice {
    /// In one of the system's menus.
    @MainActor var menuPicture: UIImage? {
        switch self {
        case .symbol(let name):
            return UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(textStyle: .body))
        case .emoji(let emoji):
            let text = NSAttributedString(string: emoji, attributes: [.font: UIFont.preferredFont(forTextStyle: .body)])
            return UIGraphicsImageRenderer(size: text.size()).image { _ in text.draw(at: .zero) }
                .withRenderingMode(.alwaysOriginal)
        }
    }
}

/// The grey capsule of a secondary action.
struct SecondaryCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(Theme.fill, in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// The one main action of a screen, as a capsule of the accent across
/// the width, its text white.
struct PrimaryCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(Theme.accent, in: .capsule)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

// MARK: Name bar

extension View {
    /// Asks for a name in the bar the search opens on the keyboard: what is
    /// asked in gray until one types, the icon of what is named if it has
    /// one, the cross, then the round arrow in the accent once there is a
    /// name. A name to change arrives selected. In place of the system's
    /// alerts with a field. `submit` runs with the name typed, once it isn't
    /// empty, and the bar closes. `message` is one gray line under the
    /// field, when where the thing goes isn't obvious.
    func nameBar<Icon: View>(
        _ title: String, isPresented: Binding<Bool>, name: Binding<String>, action: String,
        message: String? = nil, @ViewBuilder icon: @escaping () -> Icon = { EmptyView() },
        submit: @escaping () -> Void
    ) -> some View {
        modifier(NameBarModifier(
            isPresented: isPresented, title: title, action: action, name: name,
            message: message, icon: icon, submit: submit))
    }
}

private struct NameBarModifier<Icon: View>: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    /// The arrow's name, for VoiceOver: Create, Rename.
    let action: String
    @Binding var name: String
    let message: String?
    @ViewBuilder let icon: () -> Icon
    let submit: () -> Void
    /// Follows `isPresented` without the cover's slide: the bar comes with
    /// the keyboard.
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $isShown) {
                NameBar(
                    title: title, action: action, name: $name, message: message,
                    icon: icon, submit: submit, close: { isPresented = false })
                    .presentationBackground(.clear)
            }
            .onChange(of: isPresented, initial: true) { _, presented in
                withTransaction(\.disablesAnimations, true) { isShown = presented }
            }
            .onChange(of: isShown) { _, shown in
                if !shown, isPresented { isPresented = false }
            }
    }
}

private struct NameBar<Icon: View>: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let action: String
    @Binding var name: String
    let message: String?
    let icon: () -> Icon
    let submit: () -> Void
    let close: () -> Void
    @State private var selection: TextSelection?
    @State private var isVisible = false
    @FocusState private var isFocused: Bool

    /// The round arrow's size, inside the field.
    private static var arrowSize: CGFloat { 34 }

    private var isValid: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ZStack(alignment: .bottom) {
            // The page darkens behind, as behind the chat; a tap on it
            // closes.
            Color.black.opacity(scheme == .dark ? 0.4 : 0.2)
                .ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                field
                if let message {
                    Text(message)
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .keyboardBand()
        }
        .opacity(isVisible ? 1 : 0)
        .onAppear {
            withAnimation(Theme.motion) { isVisible = true }
            isFocused = true
        }
        // The name to change, selected once the field has the focus: set
        // before, the field drops the selection as it takes it.
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            if !name.isEmpty { selection = TextSelection(range: name.startIndex..<name.endIndex) }
        }
        .accessibilityAction(.escape, close)
    }

    private var field: some View {
        HStack(spacing: 8) {
            icon()
            TextField(title, text: $name, selection: $selection)
                .focused($isFocused)
                .submitLabel(.done)
                // As the search's: no row of words over the keyboard.
                .keyboardType(.webSearch)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.sentences)
                .onSubmit(commit)
                .accessibilityLabel(title)
            HStack(spacing: 0) {
                BarCross(isEmpty: name.isEmpty, closes: Text("Cancel"), clear: { name = "" }, close: close)
                if isValid {
                    Button(action: commit) {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.onAccent)
                            .frame(width: Self.arrowSize, height: Self.arrowSize)
                            .background(Theme.accent, in: .circle)
                            .frame(width: Theme.buttonSize, height: Theme.buttonSize)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(action)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
        }
        .barField(isFilled: true)
        .onTapGesture { isFocused = true }
        .frame(height: SearchField.height)
        .animation(Theme.quick, value: isValid)
    }

    private func commit() {
        guard isValid else { return }
        submit()
        close()
    }
}

/// A field value drawn compactly, for rows, cards and the board.
struct FieldValueView: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.openURL) private var openURL
    let item: BaseItem
    let field: FieldDefinition

    var body: some View {
        if let value = ViewEngine.value(of: item, field: field.id) {
            if let line = value.nestedLine {
                Text(line)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            } else {
                content(value)
            }
        }
    }

    @ViewBuilder
    private func content(_ value: PropertyValue) -> some View {
        switch field.type {
        case .select:
            if let text = value.textValue { TagChip(tag: text, color: model.tagColor(text)) }
        case .multiSelect:
            HStack(spacing: 5) {
                ForEach(value.listValue.prefix(3), id: \.self) { text in
                    TagChip(tag: text, color: model.tagColor(text))
                }
            }
        case .rating:
            StarsView(value: value.stars, max: field.starCount, size: 11)
        case .checkbox:
            CheckBox(isOn: value.boolValue == true, size: 14)
        case .date:
            text(item.dateLabel(value.textValue ?? "", field: field.id))
        case .url:
            if let url = PropertyLink.url(for: value.textValue ?? "") {
                // Opens in Safari rather than the note: the tap is taken
                // before the row's or card's own.
                Text(PropertyLink.label(for: value.textValue ?? ""))
                    .font(.caption)
                    .foregroundStyle(Theme.accent)
                    .underline(color: Color(platform: MarkdownStyler.linkUnderlineColor))
                    .lineLimit(1)
                    .contentShape(.rect)
                    .highPriorityGesture(TapGesture().onEnded { openURL(url) })
                    .accessibilityAddTraits(.isLink)
            } else {
                text(value.textValue ?? "")
            }
        case .image:
            text(ImageSource.label(for: value.textValue ?? ""))
        case .text, .number, .link:
            text(value.textValue ?? "")
        }
    }

    /// Darker than its field's name, as on the Mac.
    private func text(_ string: String) -> some View {
        Text(string)
            .font(.caption)
            .foregroundStyle(Color.primary)
            .lineLimit(1)
    }
}

extension BaseItem {
    /// A date as the views say it: when the note was made or changed, or the
    /// one a field holds.
    @MainActor func dateLabel(_ text: String, field: String) -> String {
        switch field {
        case "created": created.compactLabel
        case "modified": modified.compactLabel
        default: DateParsing.parse(text)?.shortLabel ?? text
        }
    }
}

// MARK: Items

/// What can be done with a note, a PDF or an image, in the Mac's order: open,
/// then change, then its history and its export, then Lock, then Move to
/// Trash, last and apart. A swipe has Move to Trash first, so a full one
/// trashes, and Lock.
struct ItemActionButtons: View {
    @Environment(MobileModel.self) private var model
    let item: BaseItem
    /// In a row's swipe actions, which take buttons only: Move To and Use
    /// as Template are left to its menu.
    var isSwipe = false
    /// Whether copies kept by a conflict sit next to it, where that is known.
    var hasConflict = false
    /// Called once the action is done, to close a screen showing the item.
    var onDone: (() -> Void)?

    var body: some View {
        if !isSwipe {
            if onDone == nil {
                Button("Open in New Tab", systemImage: "plus.square.on.square") { model.openInNewTab(.note(item.id)) }
                Divider()
            }
            if !item.isClosed, !item.isLegacyLocked {
                Button("Rename…", systemImage: "pencil") { model.basePrompt = .renameNote(item) }
            }
            let targets = model.moveTargets(for: item)
            if !targets.isEmpty {
                Menu {
                    ForEach(targets) { node in
                        Button {
                            Task {
                                await model.move(item, to: node)
                                onDone?()
                            }
                        } label: {
                            BaseMenuLabel(node: node)
                        }
                    }
                } label: {
                    Label("Move To", systemImage: "arrow.right.square")
                }
            }
            if item.kind == .note, !item.isLocked, !item.isInLockedBase, model.homeBase(of: item) != nil {
                Button("Use as Template", systemImage: "doc.badge.gearshape") {
                    Task { await model.useAsTemplate(item) }
                }
            }
            if item.kind == .note, !item.isInLockedBase, !item.isClosed {
                Divider()
                Button("Version History", systemImage: "clock.arrow.circlepath") {
                    Task { await model.present(.history, at: item.url) }
                }
                if hasConflict {
                    Button("Resolve Conflict…", systemImage: "arrow.triangle.merge") {
                        Task { await model.present(.conflict, at: item.url) }
                    }
                }
                Menu("Export", systemImage: "square.and.arrow.up") {
                    ForEach(NoteExport.Format.allCases) { format in
                        Button(format.title) { Task { await model.export(item, as: format) } }
                    }
                }
            }
            Divider()
        }
        if isSwipe { moveToTrash }
        if item.isInLockedBase {
            Button("Lock Base Now", systemImage: "lock") {
                model.relock(item)
                onDone?()
            }
            .tint(isSwipe ? Color.gray : nil)
        } else {
            if item.isLocked {
                if item.isUnlocked {
                    Button("Lock Now", systemImage: "lock") { model.relock(item) }
                        .tint(isSwipe ? Color.gray : nil)
                } else {
                    Button("Unlock", systemImage: "lock.open") {
                        Task { await model.unlock(item) }
                    }
                    .tint(isSwipe ? Color.gray : nil)
                }
                Button("Remove Lock", systemImage: "lock.open") {
                    Task {
                        if await model.removeLock(from: item) { onDone?() }
                    }
                }
                .tint(isSwipe ? Color.gray : nil)
            } else {
                Button("Lock", systemImage: "lock") {
                    Task {
                        if await model.lock(item) { onDone?() }
                    }
                }
                .tint(isSwipe ? Color.gray : nil)
            }
        }
        if !isSwipe {
            Divider()
            moveToTrash
        }
    }

    private var moveToTrash: some View {
        Button("Move to Trash", systemImage: "trash", role: .destructive) {
            Task {
                await model.trash(item)
                onDone?()
            }
        }
    }
}

/// How far the vault is read, the first time it opens on this iPhone,
/// under Home's title: its folders are there already.
struct VaultReadingLine: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        let reading = model.session?.reading
        Group {
            if let reading {
                ReadingLine(done: reading.done, total: reading.total)
                    .padding(.top, 10)
                    .transition(.opacity)
            }
        }
        .animation(Theme.motion, value: reading == nil)
    }
}

/// The small "Downloading N files from iCloud" line, with how far the
/// download has gone.
struct SyncIndicator: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        let count = model.syncStatus.pending.count
        if count > 0 {
            HStack(spacing: 7) {
                ProgressView()
                    .controlSize(.mini)
                Image(systemName: "icloud.and.arrow.down")
                    .font(.caption.weight(.medium))
                Text(count == 1 ? "Downloading 1 file from iCloud" : "Downloading \(count) files from iCloud")
                    .font(.caption.weight(.medium))
                // How far it has gone, of the most that waited at once.
                if model.syncPeak > count {
                    ProgressView(value: Double(model.syncPeak - count), total: Double(model.syncPeak))
                        .progressViewStyle(.linear)
                        .frame(width: 44)
                        .tint(Theme.secondaryText)
                }
            }
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 12)
            .frame(minHeight: Theme.pillHeight)
            .background(Theme.fill, in: .capsule)
            .transition(.opacity)
        }
    }
}

// MARK: Dragging

/// Where something dragged in the app lands by moving, not copying: no
/// green + under the finger, and `isTargeted` while it is over the view,
/// to light it in `Theme.accentFill`. Takes the dragged text, such as a
/// note's path or `base:` and a base's id.
struct MoveDrop: DropDelegate {
    @Binding var isTargeted: Bool
    /// Whether what is dragged can land here: if not, the view stays unlit.
    var accepts: @MainActor () -> Bool = { true }
    let perform: @MainActor @Sendable (String) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.plainText]) && accepts()
    }

    func dropEntered(info: DropInfo) {
        withAnimation(Theme.quick) { isTargeted = true }
    }

    func dropExited(info: DropInfo) {
        withAnimation(Theme.quick) { isTargeted = false }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        let perform = perform
        for provider in info.itemProviders(for: [.plainText]) {
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let text = object as? NSString else { return }
                let string = String(text)
                Task { @MainActor in perform(string) }
            }
        }
        return true
    }
}
