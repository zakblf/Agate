import SwiftUI
import VaultKit

/// The tabs side by side, as Safari's: each as its page was left, its name
/// under it. A tap opens one, ✕ closes it. The page in front goes to its
/// card as they show, and the one picked comes out of its own.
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
        let column = max(0, ((width - Theme.margin * 2 - Self.spacing) / 2).rounded(.down))
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(count: pages.all.count)
                    LazyVGrid(
                        columns: [GridItem(.fixed(column), spacing: Self.spacing), GridItem(.fixed(column))],
                        alignment: .leading, spacing: 20
                    ) {
                        ForEach(pages.all) { tab in
                            TabCard(
                                tab: tab, width: column, isActive: tab.id == pages.activeID,
                                isAway: pages.flight?.tab == tab.id)
                                .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 24)
            }
            .onAppear { reader.scrollTo(pages.activeID) }
        }
        .background(Theme.page)
        // The page's own width, not the cards', which follow it.
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func header(count: Int) -> some View {
        HStack(spacing: Theme.barSpacing) {
            Text(Counts.tabs(count))
                .font(Theme.pageTitle)
                .contentTransition(.numericText(value: Double(count)))
            Spacer(minLength: 8)
            Button {
                model.pages.open([])
                model.tab = .home
            } label: {
                Label("New Tab", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: Theme.buttonSize)
                    .contentShape(.capsule)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...Theme.controlTypeLimit)
        }
        .padding(.leading, 4)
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
        VStack(alignment: .leading, spacing: 8) {
            Button { model.show(tab) } label: {
                Group {
                    if let picture = tab.picture {
                        PagePicture(picture: picture, size: CGSize(width: width, height: height))
                    } else {
                        TabStandIn(route: tab.router.path.last)
                            .frame(width: width, height: height)
                    }
                }
                .clipShape(shape)
                .overlay { shape.strokeBorder(Theme.border, lineWidth: Theme.hairline) }
                .opacity(isAway ? 0 : 1)
                .overlay {
                    if isActive {
                        RoundedRectangle(cornerRadius: TabsPage.radius + 4, style: .continuous)
                            .strokeBorder(Theme.accent, lineWidth: 2)
                            .padding(-4)
                    }
                }
                .contentShape(shape)
            }
            .buttonStyle(.pressable)
            .contentShape(.contextMenuPreview, shape)
            .contextMenu {
                Button("Close Tab", systemImage: "xmark", action: close)
                if model.pages.all.count > 1 {
                    Button("Close Other Tabs", systemImage: "xmark.square") {
                        withAnimation(Theme.motion) { model.pages.closeOthers(than: tab.id) }
                    }
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.pages.cards[tab.id] = $0 }
            .overlay(alignment: .topTrailing) { closeButton }
            name
                .padding(.horizontal, 6)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.name(of: tab.router.path.last))
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Close Tab", close)
    }

    private var name: some View {
        HStack(spacing: 6) {
            if let base = model.base(of: tab.router.path.last) {
                BaseIcon(color: model.baseColor(base), icon: model.baseIcon(base), size: 14)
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

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                // Over any picture, light or dark.
                .background(.black.opacity(0.45), in: .circle)
                .padding(9)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func close() {
        withAnimation(Theme.motion) { model.pages.close(tab.id) }
    }
}

/// The top of a page's picture, under the status bar.
private struct PagePicture: View {
    let picture: UIImage
    let size: CGSize
    /// What of its top is left out, as a share of its width.
    var top: CGFloat = PagePicture.statusBar

    var body: some View {
        let height = size.width * picture.size.height / max(1, picture.size.width)
        Image(uiImage: picture)
            .resizable()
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

/// The page between the whole screen and its card, over both.
struct FlyingPage: View {
    @Environment(MobileModel.self) private var model
    let flight: PageTabs.Flight

    var body: some View {
        GeometryReader { proxy in
            let screen = CGRect(origin: .zero, size: proxy.size)
            // Its card may be under the edge of the list, or not laid out.
            let rect = flight.isInCard ? model.pages.cards[flight.tab] ?? screen.insetBy(dx: screen.width * 0.25, dy: screen.height * 0.25) : screen
            PagePicture(picture: flight.picture, size: rect.size, top: flight.isInCard ? PagePicture.statusBar : 0)
                .clipShape(.rect(cornerRadius: flight.isInCard ? TabsPage.radius : 48, style: .continuous))
                .position(x: rect.midX, y: rect.midY)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            // Once the cards are laid out.
            try? await Task.sleep(for: .milliseconds(30))
            withAnimation(Theme.motion) {
                model.pages.flight?.isInCard.toggle()
            } completion: {
                guard let landed = model.pages.flight, landed.id == flight.id else { return }
                // Its card is the same picture; the page itself is sharper.
                withAnimation(landed.isInCard ? nil : Theme.quick) { model.pages.flight = nil }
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
                WallPageArt(item: item, prefs: HomePrefs(), isCompact: true, isCut: true) { EmptyView() }
            }
        } else {
            Group {
                if let base = model.base(of: route) {
                    BaseIcon(color: model.baseColor(base), icon: model.baseIcon(base), size: 34)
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

/// The tabs' symbol in the bar: two pages, the count on the one in front.
struct TabsGlyph: View {
    let count: Int

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // The page behind, where the one in front leaves it.
            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                .trim(from: 0.12, to: 0.63)
                .stroke(style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
                .rotationEffect(.degrees(180))
                .frame(width: 16, height: 16)
                .frame(width: 21, height: 21, alignment: .topTrailing)
            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                .strokeBorder(lineWidth: 1.9)
                .frame(width: 17, height: 17)
                .overlay {
                    Text(count > 99 ? "∞" : "\(count)")
                        .font(.system(size: count > 9 ? 8 : 10, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText(value: Double(count)))
                }
        }
        .frame(width: 21, height: 21)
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
        case .base(let id): return base(of: route).map(displayName) ?? id
        case .note(let path):
            let path = movedPath(path)
            // A note of a locked base is named inside its sealed file.
            if let item = item(atPath: path) { return item.title }
            if path.hasSuffix("." + VaultLayout.lockedNoteExtension) { return String(localized: "Locked Note") }
            return ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        }
    }
}
