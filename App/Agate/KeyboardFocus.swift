import AppKit
import SwiftUI

/// Focus rings only once the keyboard moves the focus (DESIGN rule 4).
/// With keyboard navigation on in System Settings, macOS rings the control
/// a window, a sheet or Settings opens on, and a field as soon as it is
/// clicked: a ring nobody asked for. Tab or ⇧Tab shows them, a click hides
/// them again, as a browser's `:focus-visible`. The focus itself never
/// moves: the keys still go where they went, and Tab still goes on from
/// there.
@MainActor
@Observable
final class KeyboardFocus {
    static let shared = KeyboardFocus()

    /// Whether the last thing that moved the focus was Tab.
    private(set) var isShown = false

    @ObservationIgnored private var monitor: Any?

    private init() {}

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { event in
            MainActor.assumeIsolated { KeyboardFocus.shared.note(event) }
            return event
        }
    }

    private func note(_ event: NSEvent) {
        if event.type != .keyDown {
            if isShown { isShown = false }
            return
        }
        // Tab and ⇧Tab, which move the focus. In a note, Tab indents.
        guard event.keyCode == 48, !isShown,
              event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        else { return }
        if let text = event.window?.firstResponder as? NSTextView, text.isEditable, !text.isFieldEditor { return }
        isShown = true
    }

    /// Keeps an AppKit view's ring in step, for the views SwiftUI does not
    /// make: its ring shows once Tab is pressed, as SwiftUI's controls'.
    func follow(_ view: NSView) {
        let isShown = withObservationTracking {
            self.isShown
        } onChange: { [weak view] in
            Task { @MainActor [weak view] in
                if let view { KeyboardFocus.shared.follow(view) }
            }
        }
        let ring: NSFocusRingType = isShown ? .default : .none
        guard view.focusRingType != ring else { return }
        view.focusRingType = ring
        view.noteFocusRingMaskChanged()
        view.setKeyboardFocusRingNeedsDisplay(view.bounds)
    }
}

extension View {
    /// SwiftUI's focus effects, rings included, only once Tab moves the
    /// focus (`KeyboardFocus`). On the root of each window, sheet and
    /// hosting view: a hosting view of its own does not inherit it.
    func keyboardFocusRings() -> ModifiedContent<Self, KeyboardFocusRings> {
        modifier(KeyboardFocusRings())
    }
}

struct KeyboardFocusRings: ViewModifier {
    func body(content: Content) -> some View {
        content.focusEffectDisabled(!KeyboardFocus.shared.isShown)
    }
}
