import AppKit
import PDFKit
import SwiftUI
import VaultKit

/// The app's look, chosen in Settings: the system's, or always light or
/// always dark. It is set on the whole app, so windows, menus, popovers and
/// the AppKit table and list all follow it.
enum AppAppearance: String, CaseIterable, Identifiable {
    case auto, light, dark

    var id: Self { self }

    var title: String {
        switch self {
        case .auto: String(localized: "Auto")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }

    var symbol: String {
        switch self {
        case .auto: "desktopcomputer"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    /// The choice saved in Settings.
    static var saved: AppAppearance {
        UserDefaults.standard.string(forKey: "appearance").flatMap(AppAppearance.init(rawValue:)) ?? .auto
    }

    /// Whether the app is currently showing dark mode (explicit Dark, or
    /// Auto while macOS is in dark mode).
    static var isEffectiveDark: Bool {
        switch saved {
        case .light: false
        case .dark: true
        case .auto: AccentChoice.systemIsDark
        }
    }

    @MainActor
    func apply() {
        let appearance: NSAppearance? = switch self {
        case .auto: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        NSApp.appearance = appearance
        Carets.paintFocused()
        AccentChoice.redrawWindows()
    }
}

/// What the Mac does with the accent color. What Agate draws itself and
/// its SwiftUI controls take the exact accent at once (the open row, a
/// checked box, a link, a switch, the default button, the caret and
/// selected text of every text view and field, through `Carets`). What
/// macOS draws itself (menus' highlight, a focus ring) keeps the Mac's own
/// accent, as in every other app.
extension AccentChoice {
    /// Gives macOS back its own accent: an earlier version set Graphite in
    /// `AppleAccentColor` for the app, which macOS kept.
    static func useSystemAccent() {
        UserDefaults.standard.removeObject(forKey: "AppleAccentColor")
    }

    @MainActor
    func apply() {
        Self.current = self
        Carets.paintFocused()
        Self.redrawWindows()
    }

    /// The table, the list and the cards draw themselves: drawn again in
    /// the new color, and the page out of Boring Mode with them, the
    /// window's own background included. A note's links and checked boxes
    /// are laid out again, which draws them anew.
    @MainActor
    static func redrawWindows() {
        func redraw(_ view: NSView) {
            view.needsDisplay = true
            if let pdf = view as? PDFView {
                pdf.backgroundColor = Palette.page
            } else if let editor = view as? MarkdownTextView {
                editor.linkTextAttributes = MarkdownEditor.linkAttributes
                MarkdownStyler.style(editor)
            } else if let manager = (view as? NSTextView)?.textLayoutManager {
                manager.invalidateLayout(for: manager.documentRange)
            }
            for subview in view.subviews { redraw(subview) }
        }
        for window in NSApp.windows {
            // AppKit keeps the window's background as it first resolved
            // it: set again, it takes the new page, under the toolbar too.
            if window.backgroundColor == Palette.page { window.backgroundColor = Palette.page }
            if let view = window.contentView?.superview ?? window.contentView { redraw(view) }
        }
    }
}

/// Boring Mode on the Mac: what SwiftUI draws follows `Theme.page` at
/// once, and what AppKit draws (the window, the table, the list, a PDF's
/// margins) is drawn again on the new page.
extension PageTint {
    @MainActor
    static func apply(isBoring: Bool) {
        Self.isBoring = isBoring
        AccentChoice.redrawWindows()
    }
}

extension View {
    /// The accent chosen in Settings on one of SwiftUI's controls that
    /// takes it (DESIGN rule 3): the default button, a switch, a checked
    /// box. Never on a window's root, which would tint every glass button.
    func accentTint() -> some View {
        tint(Theme.accent)
    }

    /// Tint for system switches whose knob stays white, so Ink stays
    /// legible in dark mode too.
    func switchTint() -> some View {
        tint(Theme.switchTint)
    }
}

/// Thin scroll bars that show while scrolling, in every scroll view of
/// Agate, even with a mouse plugged in or with scroll bars always shown in
/// System Settings: the wide ones, on their track, looked heavy. Set as if
/// Agate were launched with `-AppleShowScrollBars WhenScrolling`, before
/// AppKit reads it, and never saved.
enum ScrollBars {
    static func useOverlay() {
        let defaults = UserDefaults.standard
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["AppleShowScrollBars"] = "WhenScrolling"
        defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }
}

/// The caret and selected text in the accent, in the note, a field, a
/// table's cell: macOS would draw them in its own gray. Each text view
/// takes them as its selection is set, which it is when it is clicked or
/// tabbed into, a field's shared editor included.
@MainActor
enum Carets {
    /// How strong the accent is behind selected text: light enough for the
    /// text to read on it, in light and dark mode.
    static let selectionOpacity = 0.32
    static let inkSelectionOpacity = 0.22

    static func paint(_ textView: NSTextView) {
        let accent = AccentChoice.current
        let color = accent.color
        if textView.insertionPointColor != color { textView.insertionPointColor = color }
        // Selected text in the accent too: macOS would draw it in its own.
        let opacity = accent.isMonochrome ? inkSelectionOpacity : selectionOpacity
        let selection = color.withAlphaComponent(opacity)
        if textView.selectedTextAttributes[.backgroundColor] as? NSColor != selection {
            textView.selectedTextAttributes[.backgroundColor] = selection
        }
    }

    /// The caret showing, at once when the accent changes.
    static func paintFocused() {
        for window in NSApp.windows {
            if let textView = window.firstResponder as? NSTextView { paint(textView) }
        }
    }
}

/// Sets the saved appearance before the first window is drawn, and gives
/// each caret the accent.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        Perf.mark("App: will finish launching")
        Relaunch.waitForPreviousInstance()
        AppAppearance.saved.apply()
        KeyboardFocus.shared.start()
        WebSaveHandler.shared.start()
        NotificationCenter.default.addObserver(
            self, selector: #selector(selectionChanged), name: NSTextView.didChangeSelectionNotification, object: nil)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Perf.mark("App: did finish launching")
        Vaults.shared.finishedLaunching()
        CrashReports.shared.start()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Vaults.shared.shouldTerminate()
    }

    /// A vault folder from the Dock's recent vaults, or dropped on the
    /// app's icon; a Markdown file from the Finder; or a page sent by the
    /// browser extension.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if WebSaveHandler.shared.handle(url) { continue }
            if url.hasDirectoryPath {
                Vaults.shared.open(url)
            } else if MarkdownFiles.isMarkdown(url) {
                MarkdownFiles.open(url)
            }
        }
    }

    @objc private func selectionChanged(_ notification: Notification) {
        if let textView = notification.object as? NSTextView { Carets.paint(textView) }
    }
}

/// The Dock's and the Finder's icon: the eight accent pebbles plus White
/// and Black, drawn in the Mac's rounded square.
extension AppIconChoice {
    /// Shows this icon in the Dock while the app runs, and gives it to
    /// the app in the Finder. The Finder's needs write access to the app,
    /// which the sandbox does not give: the Dock's only, until then.
    /// `later`, at launch: after the vault shows, as the Dock's takes a
    /// tenth of a second to draw, and the Finder's a sixth to write.
    @MainActor
    func apply(accent: AccentChoice, later: Bool = false) {
        let option = icon(for: accent)
        guard later else {
            // Ink is the app's own icon, in the bundle: the system shows
            // it light or dark as the Mac is.
            let image = option.isDefaultAppIcon ? nil : option.dockIcon
            NSApp.applicationIconImage = image
            return FinderIcon.write(image, option: option)
        }
        // The Dock shows the bundle's, Ink, until then.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let now = Vaults.shared.appIcon.icon(for: Vaults.shared.accent)
            if !now.isDefaultAppIcon { NSApp.applicationIconImage = now.dockIcon }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            // The one chosen then, if Settings changed it meanwhile.
            let now = Vaults.shared.appIcon.icon(for: Vaults.shared.accent)
            FinderIcon.write(now.isDefaultAppIcon ? nil : now.dockIcon, option: now)
        }
    }
}

/// The app's icon in the Finder, written into the bundle only when it is
/// not the one written last: the bundle's `Icon\r` file, encoded at
/// every size, cost a sixth of a second each launch.
@MainActor
enum FinderIcon {
    private static let key = "finderIcon"

    static func write(_ icon: NSImage?, option: AppIconOption) {
        let bundle = Bundle.main.bundlePath
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        // An update replaces the bundle, and its icon with it: written
        // again then, the version and artwork generation in the key.
        let isDark = option == .accent(.ink) ? AppAppearance.isEffectiveDark : AccentChoice.systemIsDark
        let wanted = "\(option.rawValue) \(isDark ? "dark" : "light") \(version) a\(AppIconChoice.artwork)"
        let hasIcon = FileManager.default.fileExists(atPath: bundle + "/Icon\r")
        let written = UserDefaults.standard.string(forKey: key)
        // Refused in the sandbox: not tried again until something changes.
        if written == wanted + " failed" { return }
        if written == wanted, hasIcon == (icon != nil) { return }
        if icon == nil, !hasIcon {
            UserDefaults.standard.set(wanted, forKey: key)
            return
        }
        let done = NSWorkspace.shared.setIcon(icon, forFile: bundle)
        UserDefaults.standard.set(done ? wanted : wanted + " failed", forKey: key)
    }
}

extension AppIconOption {
    /// This option's app icon, as the Dock shows it: the same icon as the
    /// iPhone's, compiled from its `.icon` into the Mac's asset catalog
    /// (the alternates, Apricot's included; Ink resolves to White or
    /// Black).
    /// Light or dark as the Mac is, not as the app's own theme: the Dock
    /// is the system's.
    var dockIcon: NSImage {
        // On macOS, `Bundle.main.image(forResource:)` returns the flat Light
        // Icon Image rendition, so adaptive Ink resolves directly to
        // AppIcon-White (light) or AppIcon-Black (dark).
        let resolved = galleryTile(dark: AppAppearance.isEffectiveDark)
        let name = resolved.isDefaultAppIcon ? "AppIcon" : "AppIcon-\(resolved.assetName)"
        // From the bundle, not by name: `NSImage(named: "AppIcon")` is the
        // Dock's icon once the app has set one.
        guard let icon = Bundle.main.image(forResource: name) else { return NSImage(named: NSImage.applicationIconName) ?? NSImage() }
        let appearance = NSAppearance(named: AccentChoice.systemIsDark ? .darkAqua : .aqua)
        return NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { rect in
            let draw: () -> Void = { icon.draw(in: rect) }
            if let appearance { appearance.performAsCurrentDrawingAppearance(draw) } else { draw() }
            return true
        }
    }
}

extension AccentChoice {
    /// Whether the Mac is in dark mode, whatever the app's theme.
    static var systemIsDark: Bool {
        // Read from the global domain: the app's theme does not write it.
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }
}
