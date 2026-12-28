import SwiftUI
import VaultKit

/// The tabs side by side, as Safari's: each as its page was left, a ✕ in its
/// top right corner, its name centered under it. A tap opens one, or, once
/// Select is on, chooses it to be closed with others. The bar holds their
/// search (`TabSearchField`). The page in front goes to its card as they
/// show, and the one picked comes out of its own.
struct TabsPage: View {
    @Environment(MobileModel.self) private var model
    @State private var width: CGFloat = 402

    /// A card's shape: the page's width, and as much of its height as leaves
    /// the bar out.
    static let aspect: CGFloat = 0.76
    static let radius: CGFloat = 22
    private static let spacing: CGFloat = 14

    var body: some View {
        let pages = model.pages
        let tabs = shown
        let column = max(0, ((width - Theme.margin * 2 - Self.spacing) / 2).rounded(.down))
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(tabs)
                    LazyVGrid(
                        columns: [GridItem(.fixed(column), spacing: Self.spacing), GridItem(.fixed(column))],
                        alignment: .leading, spacing: 20
                    ) {
                        ForEach(tabs) { tab in
                            TabCard(
                                tab: tab, width: column, isActive: tab.id == pages.activeID,
                                isAway: pages.flight?.tab == tab.id)
                                .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                    if tabs.isEmpty {
                        EmptyState(systemImage: "magnifyingglass", message: String(localized: "No Results"))
                            .padding(.top, 60)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .animation(Theme.motion, value: tabs.map(\.id))
            .animation(Theme.motion, value: pages.chosen)
            .onAppear { reader.scrollTo(pages.activeID) }
        }
        .background(Theme.page)
        // The page's own width, not the cards', which follow it.
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// Those whose name, or whose base's, holds every word looked for.
    private var shown: [PageTab] {
        let words = model.pages.search.split(separator: " ")
        guard !words.isEmpty else { return model.pages.all }
        return model.pages.all.filter { tab in
            let route = tab.router.path.last
            let names = [model.name(of: route), model.base(of: route).map(\.name) ?? ""].joined(separator: " ")
            return words.allSatisfy { names.localizedStandardContains($0) }
        }
    }

    private func header(_ tabs: [PageTab]) -> some View {
        let pages = model.pages
        return HStack(spacing: Theme.barSpacing) {
            Text(pages.chosen.map { String(localized: "\($0.count) Selected") } ?? Counts.tabs(tabs.count))
                .font(Theme.pageTitle)
                .contentTransition(.numericText(value: Double(pages.chosen?.count ?? tabs.count)))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 8)
            if let chosen = pages.chosen {
                let ids = Set(tabs.map(\.id))
                let isAll = !ids.isEmpty && ids.isSubset(of: chosen)
                HeaderButton(title: isAll ? String(localized: "Deselect All") : String(localized: "Select All")) {
                    pages.chosen = isAll ? chosen.subtracting(ids) : chosen.union(ids)
                }
                HeaderButton(title: String(localized: "Done"), isMain: true) { pages.chosen = nil }
            } else {
                HeaderButton(title: String(localized: "Select")) {
                    UIApplication.hideKeyboard()
                    pages.chosen = []
                }
                .disabled(tabs.isEmpty)
            }
        }
        .padding(.leading, 4)
        .dynamicTypeSize(...Theme.controlTypeLimit)
    }
}

/// A word on glass at the top of the tabs; the one that ends what is under
/// way in the accent.
private struct HeaderButton: View {
    let title: String
    var isMain = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isMain ? Theme.onAccent : Color.primary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(minHeight: Theme.buttonSize)
                .contentShape(.capsule)
                .glassEffect(isMain ? .regular.tint(Theme.accent).interactive() : .regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

/// The tabs' search, in the bar while they show: the cards left are those
/// it finds.
struct TabSearchField: View {
    @Bindable var pages: PageTabs
    let isFilled: Bool

    var body: some View {
        BarField(
            prompt: String(localized: "Search Tabs"), text: $pages.search, isEmpty: pages.search.isEmpty,
            isFilled: isFilled, isReady: false, onFocus: { pages.isTyping = $0 },
            clear: { pages.search = "" }, close: { UIApplication.hideKeyboard() }
        ) {
            if !isFilled {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityHidden(true)
            }
        } after: {
            EmptyView()
        }
        .onDisappear { pages.isTyping = false }
    }
}

/// In the bar's place while tabs are chosen: closes them.
struct CloseTabsButton: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        let chosen = model.pages.chosen ?? []
        Button {
            // None left, Home opens in a new one.
            let isAll = model.pages.all.allSatisfy { chosen.contains($0.id) }
            withAnimation(Theme.motion) {
                model.pages.close(chosen)
                model.pages.chosen = nil
            }
            if isAll { model.show(model.pages.active) }
        } label: {
            Text(title(chosen.count))
                .font(.body.weight(.semibold))
                .foregroundStyle(chosen.isEmpty ? Theme.secondaryText : .white)
                .contentTransition(.numericText(value: Double(chosen.count)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.red.opacity(chosen.isEmpty ? 0 : 1))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(chosen.isEmpty)
        .dynamicTypeSize(...Theme.controlTypeLimit)
        .animation(Theme.quick, value: chosen)
    }

    private func title(_ count: Int) -> String {
        switch count {
        case 0: String(localized: "Close Tabs")
        case 1: String(localized: "Close 1 Tab")
        default: String(localized: "Close \(count) Tabs")
        }
    }
}

/// A tab's page in small, outlined when it is the one in front.
private struct TabCard: View {
    @Environment(MobileModel.self) private var model
    let tab: PageTab
    let width: CGFloat
    let isActive: Bool
    /// Its page is on its way: only the place it leaves shows.
    let isAway: Bool

    var body: some View {
        let height = width / TabsPage.aspect
        let shape = RoundedRectangle(cornerRadius: TabsPage.radius, style: .continuous)
        VStack(spacing: 4) {
            Button { isChosen == nil ? model.show(tab) : choose() } label: {
                Group {
                    if let picture = tab.picture {
                        PageCrop(page: .card(picture), size: CGSize(width: width, height: height))
                    } else {
                        TabStandIn(route: tab.router.path.last)
                            .frame(width: width, height: height)
                    }
                }
                .clipShape(shape)
                .overlay { shape.strokeBorder(Theme.border, lineWidth: Theme.lineWidth) }
                .opacity(isAway ? 0 : 1)
                .overlay {
                    if isActive, isChosen == nil {
                        RoundedRectangle(cornerRadius: TabsPage.radius + 4, style: .continuous)
                            .strokeBorder(Theme.accent, lineWidth: 2)
                            .padding(-4)
                            // Around the page once it is there.
                            .opacity(isAway ? 0 : 1)
                            .animation(Theme.quick, value: isAway)
                    }
                }
                .contentShape(shape)
            }
            .buttonStyle(.pressable)
            .contentShape(.contextMenuPreview, shape)
            .contextMenu {
                // None while they are chosen.
                if isChosen == nil {
                    Button("Close Tab", systemImage: "xmark", action: close)
                }
                if isChosen == nil, model.pages.all.count > 1 {
                    Button("Close Other Tabs", systemImage: "xmark.square") {
                        withAnimation(Theme.motion) { model.pages.closeOthers(than: tab.id) }
                    }
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.pages.cards[tab.id] = $0 }
            .overlay(alignment: .topTrailing) {
                if let isChosen {
                    mark(isChosen)
                } else {
                    closeButton
                        .opacity(isAway ? 0 : 1)
                        .animation(Theme.quick, value: isAway)
                }
            }
            name
                .frame(maxWidth: .infinity, minHeight: 24)
                .padding(.horizontal, 6)
                .opacity(isAway ? 0 : 1)
                .animation(Theme.quick, value: isAway)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.name(of: tab.router.path.last))
        .accessibilityAddTraits(isChosen ?? isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Close Tab", close)
    }

    private var name: some View {
        HStack(spacing: 6) {
            if let base = model.base(of: tab.router.path.last) {
                BaseIcon(icon: model.baseIcon(base), size: 14)
            } else {
                Image(systemName: tab.router.path.last.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
            }
            Text(model.name(of: tab.router.path.last))
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
        }
    }

    /// Whether it is among those chosen; nil while none is being chosen.
    private var isChosen: Bool? { model.pages.chosen?.contains(tab.id) }

    private func choose() {
        model.pages.chosen?.formSymmetricDifference([tab.id])
    }

    /// Over any picture, light or dark.
    private func mark(_ isOn: Bool) -> some View {
        Image(systemName: "checkmark")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Theme.onAccent)
            .opacity(isOn ? 1 : 0)
            .frame(width: 24, height: 24)
            .background(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.black.opacity(0.25)), in: .circle)
            .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            .padding(6)
            .allowsHitTesting(false)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    /// On a disc, to be read over any page; the finger has more than it.
    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 24, height: 24)
                .background(.regularMaterial, in: .circle)
                .overlay { Circle().strokeBorder(Theme.border, lineWidth: Theme.lineWidth) }
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                // The disc 6 points from the corner, where Select puts its mark.
                .padding([.top, .trailing], -4)
        }
        .buttonStyle(.plain)
        .transition(.opacity)
    }

    /// The last one leaves nothing to look at here: Home opens.
    private func close() {
        let isLast = model.pages.all.count == 1
        withAnimation(Theme.motion) { model.pages.close(tab.id) }
        if isLast { model.show(model.pages.active) }
    }
}

/// The top of a page, under the status bar.
private struct PageCrop: View {
    let page: PageTabs.Flight.Page
    let size: CGSize
    /// What of its top is left out, as a share of its width.
    var top: CGFloat = PageCrop.statusBar

    var body: some View {
        let whole = switch page {
        case .screen(_, let size): size
        case .card(let picture): picture.size
        }
        let height = size.width * whole.height / max(1, whole.width)
        Group {
            switch page {
            case .screen(let view, _): PageView(view: view)
            case .card(let picture): Image(uiImage: picture).resizable()
            }
        }
        .frame(width: size.width, height: height)
        .offset(y: -size.width * top)
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
    }

    static var statusBar: CGFloat {
        guard let window = AppAppearance.windows.first(where: \.isKeyWindow), window.bounds.width > 0 else { return 0 }
        return window.safeAreaInsets.top / window.bounds.width
    }
}

/// A page as it was on screen, stretched to its frame.
private struct PageView: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ view: UIView, context: Context) {}
}

/// The page between the whole screen and its card, over both.
struct FlyingPage: View {
    @Environment(MobileModel.self) private var model
    let flight: PageTabs.Flight

    var body: some View {
        GeometryReader { proxy in
            let screen = CGRect(origin: .zero, size: proxy.size)
            // Its card may be under the edge of the list, or not laid out.
            let rect = flight.isInCard ? model.pages.cards[flight.tab] ?? screen.insetBy(dx: screen.width * 0.25, dy: screen.height * 0.25) : screen
            let shape = RoundedRectangle(cornerRadius: flight.isInCard ? TabsPage.radius : 48, style: .continuous)
            PageCrop(page: flight.page, size: rect.size, top: flight.isInCard ? PageCrop.statusBar : 0)
                .clipShape(shape)
                // Its edge shows over a page of the same color, as its card's.
                .overlay { shape.strokeBorder(Theme.border, lineWidth: Theme.lineWidth) }
                .position(x: rect.midX, y: rect.midY)
        }
        .ignoresSafeArea()
        .opacity(flight.hasLanded ? 0 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            // Once the cards are laid out.
            try? await Task.sleep(for: .milliseconds(30))
            withAnimation(Theme.motion) {
                model.pages.flight?.isInCard.toggle()
            } completion: {
                guard let landed = model.pages.flight, landed.id == flight.id else { return }
                if landed.isInCard {
                    model.landPage()
                } else {
                    // The page itself is sharper than its picture.
                    withAnimation(Theme.quick) {
                        model.pages.flight?.hasLanded = true
                    } completion: {
                        if model.pages.flight?.id == flight.id { model.pages.flight = nil }
                    }
                }
            }
        }
    }
}

/// A tab not shown since the app opened: what its page is about.
private struct TabStandIn: View {
    @Environment(MobileModel.self) private var model
    let route: Route?

    var body: some View {
        if case .note(let path) = route, let item = model.item(atPath: path) {
            VStack(spacing: 0) {
                // The close button's line. The gray lets the page through, so
                // it is never laid twice.
                Theme.card.frame(height: 28)
                NotePageArt(item: item)
            }
        } else {
            Group {
                if let base = model.base(of: route) {
                    BaseIcon(icon: model.baseIcon(base), size: 34)
                } else {
                    Image(systemName: route.symbol)
                        .font(.system(size: 30))
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.card)
        }
    }
}

// MARK: What a tab shows

private extension Route? {
    var symbol: String {
        switch self {
        case nil: "house"
        case .recent: "clock"
        case .base: "square.stack"
        case .note: "doc.text"
        }
    }
}

private extension MobileModel {
    /// The base a page is about: its own, or that of its note.
    func base(of route: Route?) -> SidebarNode? {
        switch route {
        case .base(let id): node(id: id)
        case .note(let path): node(id: (movedPath(path) as NSString).deletingLastPathComponent)
        case .recent, nil: nil
        }
    }

    func name(of route: Route?) -> String {
        switch route {
        case nil: return String(localized: "Home")
        case .recent: return String(localized: "Recent")
        case .base(let id): return base(of: route).map(\.name) ?? id
        case .note(let path):
            let path = movedPath(path)
            // A note of a locked base is named inside its sealed file.
            if let item = item(atPath: path) { return item.title }
            if path.hasSuffix("." + VaultLayout.lockedNoteExtension) { return String(localized: "Locked Note") }
            return ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        }
    }
}

/// A note as a page: its title, then the start of its text, or of its
/// checklist, cut where the page ends.
private struct NotePageArt: View {
    let item: BaseItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                // A note locked on its own, open for now, says so.
                KindMark(item: item)
            }
            Group {
                if let rows = Self.checklist(item.excerpt) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(rows.prefix(4).enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 8) {
                                Image(systemName: row.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(Theme.tertiaryText)
                                Text(row.text)
                                    .strikethrough(row.done)
                                    .lineLimit(1)
                            }
                        }
                    }
                } else {
                    Text(item.plainExcerpt)
                        .lineSpacing(3)
                        .lineLimit(6)
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.card)
    }

    /// The text's checklist, when it holds two items or more.
    private static func checklist(_ text: String) -> [(text: String, done: Bool)]? {
        var rows: [(text: String, done: Bool)] = []
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()
            if trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("* [ ] ") {
                rows.append((String(trimmed.dropFirst(6)), false))
            } else if lower.hasPrefix("- [x] ") || lower.hasPrefix("* [x] ") {
                rows.append((String(trimmed.dropFirst(6)), true))
            }
        }
        return rows.count >= 2 ? rows : nil
    }
}
