import AppKit
import SwiftUI
import VaultKit

/// One window of Agate, which is also one of its tabs: the system's split
/// view with the sidebar and the page this window shows, under the unified
/// toolbar. A tab in the background keeps its page, so coming back to it
/// draws nothing new. Nothing here reads which base or view is shown, so a
/// click on one redraws the page alone.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    @Environment(\.openWindow) private var openWindow
    @Environment(\.undoManager) private var undoManager

    private var showsChat: Bool { window.isChatVisible && AISettings.shared.isOn }

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        Group {
            if model.isVaultOpen {
                // The sidebar and the page on one surface, the page's own
                // color, under the toolbar too: no panel and no line part
                // them. The sidebar is laid out here rather than by the
                // system's split view, whose sidebar is a panel of its own.
                HStack(spacing: 0) {
                    if window.isSidebarVisible {
                        SidebarColumn()
                            .transition(.move(edge: .leading))
                    }
                    PageView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(alignment: .bottom) {
                            if isFront, let toast = model.toast {
                                ToastView(toast: toast)
                                    .padding(.bottom, 24)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                        .animation(Theme.motion, value: model.toast)
                        // Open as Page: the chat over the page, which stays
                        // where it is (its kept hosting views with it).
                        .overlay {
                            if showsChat && window.isChatWide {
                                ChatPage()
                                    .transition(.opacity)
                            }
                        }
                    if showsChat && !window.isChatWide {
                        ChatColumn()
                            .transition(.move(edge: .trailing))
                    }
                }
                .animation(Theme.slide, value: showsChat)
                .animation(Theme.slide, value: window.isChatWide)
                .background(Theme.page.ignoresSafeArea())
                // One blur under the toolbar, across the sidebar and the
                // page alike, so the bar over each is the same bar.
                .overlay(alignment: .top) {
                    GeometryReader { proxy in
                        BlurBackdrop(radius: 12, shade: 0.35)
                            .frame(height: proxy.safeAreaInsets.top)
                            .offset(y: -proxy.safeAreaInsets.top)
                    }
                    .allowsHitTesting(false)
                }
                .overlay {
                    if window.isSearchPresented {
                        ZStack(alignment: .top) {
                            // The page behind, blurred and veiled.
                            BlurBackdrop(radius: 6, shade: 0.4)
                                .ignoresSafeArea()
                            Color.black.opacity(0.001)
                                .contentShape(.rect)
                                .onTapGesture { window.isSearchPresented = false }
                            CommandPalette()
                                .padding(.top, 84)
                        }
                        .transition(Theme.arrival)
                    }
                }
                .animation(Theme.settle, value: window.isSearchPresented)
            } else {
                WelcomeView()
            }
        }
        .background(WindowTitle())
        .onAppear {
            model.openNoteWindow = { [openWindow, model] id in
                openWindow(id: "note", value: NoteWindowRef(vault: model.store?.root.standardizedFileURL.path ?? "", path: id))
            }
            if isFront || model.undoManager == nil { model.undoManager = undoManager }
            model.installKeyMonitor()
        }
        .onChange(of: undoManager) { _, manager in
            if isFront { model.undoManager = manager }
        }
        .onChange(of: isFront) { _, isFront in
            if isFront { model.undoManager = undoManager }
        }
        .overlay {
            if model.isAppLocked {
                AppLockView()
            }
        }
        // A floating window, as ⌘K: over the page blurred and veiled,
        // under the toolbar; a click beside it closes it. Nothing behind it
        // answers the pointer: the veil takes the clicks, and the app's
        // pointer monitor drops the moves (`pointsUnderFloatingWindow`).
        // Not `allowsHitTesting` on the page: SwiftUI would move the pages
        // kept in their own hosting views (`KeptHost`) into a container of
        // its own, where they lose the toolbar's inset and Home jumps up.
        .overlay {
            if let sheet = window.sheet {
                ZStack(alignment: .top) {
                    BlurBackdrop(radius: 6, shade: 0.4)
                        .ignoresSafeArea()
                    Color.black.opacity(0.001)
                        .contentShape(.rect)
                        .onTapGesture { window.closeSheet() }
                    AppSheetView(sheet: sheet)
                        .background(FloatingFrameReader())
                        .id(sheet.id)
                        .padding(.top, 84)
                        .padding(.bottom, 32)
                        .padding(.horizontal, 24)
                }
                .keyboardFocusRings()
                .transition(Theme.arrival)
            }
        }
        .animation(Theme.settle, value: window.sheet?.id)
        .alert("Kept both versions", isPresented: frontOnly(Binding(
            get: { model.conflictNotice != nil },
            set: { if !$0 { model.conflictNotice = nil } }
        ))) {
            if let note = model.conflictCopy.flatMap(model.conflictedNote) {
                Button("Compare…") { window.sheet = .conflict(note) }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("A note had two different versions. Agate kept both; the other one is now:\n\(model.conflictNotice ?? "")")
        }
        .alert("Something went wrong", isPresented: frontOnly(Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        ))) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    /// Whether this window is the one in front. Messages for the whole app
    /// show only there, not in every window of the tab bar.
    private var isFront: Bool {
        model.activeWindow === window
    }

    private func frontOnly(_ binding: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { isFront && binding.wrappedValue }, set: { binding.wrappedValue = $0 })
    }
}

/// The sidebar, at the width the window keeps. Its trailing edge, which
/// draws nothing, is dragged to resize it.
private struct SidebarColumn: View {
    @Environment(WindowModel.self) private var window
    @State private var dragStart: CGFloat?

    private var showsChat: Bool { window.isChatVisible && AISettings.shared.isOn }

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        SidebarView()
            .frame(width: window.sidebarWidth)
            .frame(maxHeight: .infinity)
            .overlay(alignment: .trailing) {
                Color.clear
                    .frame(width: 8)
                    .contentShape(.rect)
                    .pointerStyle(.columnResize)
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { drag in
                                let start = dragStart ?? window.sidebarWidth
                                dragStart = start
                                let range = WindowModel.sidebarWidths
                                window.sidebarWidth = min(max(start + drag.translation.width, range.lowerBound), range.upperBound)
                            }
                            .onEnded { _ in
                                dragStart = nil
                                WindowModel.savedSidebarWidth = window.sidebarWidth
                            })
                    .offset(x: 4)
            }
            .zIndex(1)
    }
}

/// What the window shows: Home, a base, or the padlock of a locked base,
/// in one container. The window's toolbar hangs on this page, and SwiftUI
/// makes a toolbar afresh, every item removed and added back, when the view
/// at the root of what it hangs on changes.
///
/// Once shown, Home stays made under the bases, hidden: going back to it
/// shows it as it was, where SwiftUI took a tenth of a second to make it.
/// The base shown last stays made under Home the same way.
private struct PageView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var keepsHome = false
    @State private var fullPageNote: BaseItem?
    @State private var noteOrigin = Place.home
    @State private var coversPage = false
    @State private var expansion = 1.0
    @State private var isClosingNote = false
    @State private var transitionID = 0

    private var requestedNote: BaseItem? {
        guard window.isNoteExpanded, window.selectedBase?.isOpen == true, !model.isAppLocked else { return nil }
        return window.selectedItem
    }

    private var showsChat: Bool { window.isChatVisible && AISettings.shared.isOn }

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        let isHome = window.selectedBaseID == nil
        let comesFromHome = requestedNote != nil && window.isNoteFromHome
        let showsHome = isHome || comesFromHome
        let sourceExpansion = fullPageNote != nil && !reduceMotion ? expansion : 0
        ZStack {
            if isHome || keepsHome {
                KeptHost(isShown: showsHome && !coversPage) {
                    HomeView()
                        .environment(model)
                        .environment(window)
                }
                .modifier(NoteSourceSlide(expansion: sourceExpansion))
                // Under the toolbar too, so Home scrolls beneath it.
                .ignoresSafeArea(.container, edges: .top)
                .onAppear { keepsHome = true }
            }
            if window.pageBase != nil {
                KeptHost(isShown: !showsHome && !coversPage) {
                    BasePage()
                        .environment(model)
                        .environment(window)
                }
                .modifier(NoteSourceSlide(expansion: sourceExpansion))
                // Under the toolbar too, so the views scroll beneath it.
                .ignoresSafeArea(.container, edges: .top)
            }
            // Keep the note's title and controls below the window toolbar.
            GeometryReader { _ in
                if let item = fullPageNote {
                    ItemDetailView(item: item)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(.rect)
                        .modifier(NotePageTransition(expansion: expansion))
                        .task(id: transitionID) {
                            await beginOpening(item)
                        }
                        .zIndex(1)
                }
            }
            .zIndex(1)
        }
        .onChange(of: requestedNote, initial: true) { _, item in
            showNote(item)
        }
    }

    private func showNote(_ item: BaseItem?) {
        if fullPageNote?.id == item?.id, !isClosingNote {
            fullPageNote = item
            return
        }
        transitionID += 1
        let id = transitionID
        if let item {
            noteOrigin = window.isNoteFromHome ? .home : window.place
            if reduceMotion || (fullPageNote != nil && !isClosingNote) {
                fullPageNote = item
                expansion = 1
                coversPage = true
                return
            }
            expansion = 0
            isClosingNote = false
            fullPageNote = item
        } else {
            coversPage = false
            if reduceMotion || model.isAppLocked || !returnsToSourcePage {
                fullPageNote = nil
                isClosingNote = false
                return
            }
            isClosingNote = true
            withAnimation(NotePageTransition.animation) {
                expansion = 0
            } completion: {
                guard transitionID == id else { return }
                fullPageNote = nil
                isClosingNote = false
            }
        }
    }

    private func beginOpening(_ item: BaseItem) async {
        guard expansion == 0, !isClosingNote, requestedNote?.id == item.id else { return }
        let id = transitionID
        // Establish the hidden editor before starting the transition.
        do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
        guard transitionID == id else { return }
        withAnimation(NotePageTransition.animation) {
            expansion = 1
        } completion: {
            if transitionID == id { coversPage = true }
        }
    }

    private var returnsToSourcePage: Bool {
        noteOrigin.baseID == window.selectedBaseID
            && (noteOrigin.viewID == nil || noteOrigin.viewID == window.currentView?.id)
    }
}

/// The base the window holds, or the padlock of a locked one.
private struct BasePage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window

    private var showsChat: Bool { window.isChatVisible && AISettings.shared.isOn }

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        if let base = window.pageBase, !base.isOpen {
            LockedPlaceholder(message: String(localized: "“\(base.name)” is locked.")) { model.unlock(base) }
        } else {
            BaseView()
        }
    }
}

/// Keeps the window's title and subtitle, which are also its tab's label,
/// in step with what it shows.
private struct WindowTitle: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window

    private var showsChat: Bool { window.isChatVisible && AISettings.shared.isOn }

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        let text = model.isVaultOpen ? [window.title, window.subtitle] : [String(localized: "Agate"), ""]
        Color.clear
            .onChange(of: text, initial: true) { _, text in
                window.setWindowTitle(text[0], subtitle: text[1])
            }
    }
}

/// What is behind it in the window, blurred as one, under a light veil of
/// the page's color: black in dark mode, white in light mode. Under the
/// toolbar, from the sidebar to the window's far edge, it stands for the
/// system's own blur, which each scroll view draws for itself and which is
/// taken off (`NSView.tuneScrollEdge`), so the bar over the sidebar and the
/// bar over the page cannot differ. Behind the search, it covers the page.
private struct BlurBackdrop: NSViewRepresentable {
    let radius: CGFloat
    /// How much of the page's color veils the blur.
    let shade: Double

    func makeNSView(context: Context) -> Backdrop { Backdrop(radius: radius, shade: shade) }
    func updateNSView(_ view: Backdrop, context: Context) {}

    final class Backdrop: NSView {
        /// A layer that blurs what is behind it, under the veil; none, so
        /// only the veil shows, should the system make no such layer. A
        /// layer of its own: the view sets its backing layer's filters.
        private let blur: CALayer?
        private let veil = CALayer()
        private let veilOpacity: Double

        init(radius: CGFloat, shade: Double) {
            blur = Backdrop.makeBlur(radius: radius)
            veilOpacity = shade
            super.init(frame: .zero)
            wantsLayer = true
            if let blur { layer?.addSublayer(blur) }
            layer?.addSublayer(veil)
            updateShade()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        private static func makeBlur(radius: CGFloat) -> CALayer? {
            guard let backdrop = NSClassFromString("CABackdropLayer") as? CALayer.Type else { return nil }
            let layer = backdrop.init()
            // The system's own filter, as its blur uses: a backdrop layer
            // takes no Core Image one.
            let make = NSSelectorFromString("filterWithType:")
            guard let filters: AnyObject = NSClassFromString("CAFilter"), filters.responds(to: make),
                  let gaussian = filters.perform(make, with: "gaussianBlur")?.takeUnretainedValue() as? NSObject
            else { return nil }
            gaussian.setValue(radius, forKey: "inputRadius")
            // Without it the blur fades at the layer's edges, which reach
            // past the bar: the top and bottom of the bar would be sharper
            // than its middle.
            gaussian.setValue(true, forKey: "inputNormalizeEdges")
            layer.filters = [gaussian]
            // Blurred at a quarter of its size, as the system's own.
            if layer.responds(to: NSSelectorFromString("setScale:")) {
                layer.setValue(0.25, forKey: "scale")
            }
            return layer
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            blur?.frame = bounds
            veil.frame = bounds
            CATransaction.commit()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateShade()
        }

        /// Drawn again when Boring Mode or the accent changes (the windows
        /// are redrawn, `AccentChoice.redrawWindows`): the veil takes the
        /// new page, the blur stays.
        override var wantsUpdateLayer: Bool { true }
        override func updateLayer() { updateShade() }

        private func updateShade() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                veil.backgroundColor = Palette.page.withAlphaComponent(veilOpacity).cgColor
            }
        }
    }
}

/// Measures the floating window it sits behind, in its window's
/// coordinates, so the pointer over the page can be told from the pointer
/// over the glass.
struct FloatingFrameReader: NSViewRepresentable {
    func makeNSView(context: Context) -> Reader { Reader() }
    func updateNSView(_ view: Reader, context: Context) { view.report() }

    final class Reader: NSView {
        override func layout() {
            super.layout()
            report()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            report()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func report() {
            guard let window, window.isUnderFloatingWindow else { return }
            window.floatingFrame = convert(bounds, to: nil)
        }
    }
}
