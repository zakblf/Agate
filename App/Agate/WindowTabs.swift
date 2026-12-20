import AppKit
import SwiftUI

// Agate draws its tabs in each main window's toolbar (see `WindowModel`):
// the system's window tabs are off. Every window has its own model; the
// window in front is the one the menus and the palette act on.
extension AppModel {
    /// Adds a main window.
    func register(_ window: WindowModel) {
        guard !windows.contains(where: { $0 === window }) else { return }
        windows.append(window)
        Vaults.shared.windowShown(for: self)
        window.start()
        if activeWindow == nil || activeWindow?.window?.isVisible == false {
            activeWindow = window
        }
        // A vault asked for in a new window opens now that it is there.
        if let open = openOnceShown {
            openOnceShown = nil
            open()
        }
    }

    /// The window in front, which menu commands act on.
    func activate(_ window: WindowModel) {
        Vaults.shared.activate(self)
        guard activeWindow !== window else { return }
        activeWindow = window
        windowPlacesChanged()
    }

    /// Forgets a window that closed. While the app quits, the tabs are
    /// kept, so they open again next time.
    func windowClosed(_ window: WindowModel) {
        if isTerminating { return }
        // The vault's last window: its tabs are written while it has them.
        if windows.count == 1, windows.first === window { saveTabs() }
        // The kept pages and the toolbar hold their window model.
        window.pages.removeAll()
        window.windowWillClose()
        windows.removeAll { $0 === window }
        if activeWindow === window {
            activeWindow = windows.first { $0.window?.isKeyWindow == true } ?? windows.last
        }
        windowPlacesChanged()
        if windows.isEmpty { Vaults.shared.lastWindowClosed(of: self) }
    }
}

/// The root of a main window: it gives the window its own model.
struct MainWindowRoot: View {
    @Environment(AppModel.self) private var model
    /// A model made beforehand, for screenshots.
    var window: WindowModel?

    var body: some View {
        MainWindowContent(model: model, given: window)
    }
}

private struct MainWindowContent: View {
    let model: AppModel
    @State private var window: WindowModel

    init(model: AppModel, given: WindowModel?) {
        self.model = model
        _window = State(initialValue: given ?? WindowModel(app: model))
    }

    var body: some View {
        RootView()
            .environment(window)
            .background(MainWindowLink(model: model, windowModel: window))
            .onAppear { model.register(window) }
    }
}

/// Follows a main window: makes its model the active one when it comes to
/// the front, and forgets it when it closes.
struct MainWindowLink: NSViewRepresentable {
    let model: AppModel
    let windowModel: WindowModel

    func makeNSView(context: Context) -> Probe {
        Probe(model: model, windowModel: windowModel)
    }

    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        let model: AppModel
        let windowModel: WindowModel
        private var observers: [NSObjectProtocol] = []
        private var titleObservations: [NSKeyValueObservation] = []

        init(model: AppModel, windowModel: WindowModel) {
            self.model = model
            self.windowModel = windowModel
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers = []
            titleObservations = []
            guard let window else { return }
            windowModel.window = window
            // The window model sets the title; SwiftUI may put its own back.
            let restore: @Sendable (NSWindow, NSKeyValueObservedChange<String>) -> Void = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.windowModel.applyWindowTitle() }
            }
            titleObservations = [window.observe(\.title, changeHandler: restore), window.observe(\.subtitle, changeHandler: restore)]
            model.register(windowModel)
            windowModel.updateToolbar()
            if window.isKeyWindow { model.activate(windowModel) }
            // Agate draws its own tabs.
            window.tabbingMode = .disallowed
            // The Dock's menu lists the vaults, not each window's page.
            window.isExcludedFromWindowsMenu = true
            MainWindowFrame.fit(window)

            observers.append(NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.model.activate(self.windowModel)
                }
            })
            observers.append(NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.model.windowClosed(self.windowModel)
                }
            })
        }
    }
}
