import AppKit
import SwiftUI

/// SwiftUI content kept made while out of sight, in a hosting view of its
/// own that AppKit hides. Hidden there, it takes no clicks, keys or
/// VoiceOver, draws nothing, and shows again as it was. SwiftUI, asked to
/// keep content from clicks, focus or VoiceOver, moves each AppKit view it
/// holds, every editor, field and table, into a container of its own, and
/// back as it shows again.
///
/// The content is made again only when `value` changes while shown;
/// whatever it reads from the environment it observes itself.
struct KeptHost<Value: Equatable, Content: View>: NSViewRepresentable {
    let value: Value
    let isShown: Bool
    /// What Esc does while the content shows. A SwiftUI shortcut inside
    /// would still answer once the content is hidden, unless taken off
    /// each time it hides, which costs an update of all it holds.
    var onEscape: (() -> Void)?
    @ViewBuilder let content: (Value) -> Content

    final class Coordinator {
        var value: Value

        init(value: Value) {
            self.value = value
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(value: value)
    }

    func makeNSView(context: Context) -> KeptHostingView<ModifiedContent<Content, KeyboardFocusRings>> {
        let view = KeptHostingView(rootView: content(value).keyboardFocusRings())
        view.sceneBridgingOptions = []
        view.sizingOptions = []
        view.isHidden = !isShown
        view.onEscape = onEscape
        return view
    }

    /// The space offered, taken whole: kept content fills its place (the
    /// page, Home, the note panel). Without it, SwiftUI asked Auto Layout
    /// for the hosting view's size through every view inside, the base's
    /// rows included (about 880 views), some 90 times while a note panel
    /// slid open or closed (H2 in docs/perf/HOTSPOTS.md).
    func sizeThatFits(
        _ proposal: ProposedViewSize, nsView: KeptHostingView<ModifiedContent<Content, KeyboardFocusRings>>, context: Context
    ) -> CGSize? {
        proposal.filled
    }

    func updateNSView(_ view: KeptHostingView<ModifiedContent<Content, KeyboardFocusRings>>, context: Context) {
        let coordinator = context.coordinator
        view.onEscape = onEscape
        if isShown {
            if value != coordinator.value {
                coordinator.value = value
                view.rootView = content(value).keyboardFocusRings()
            }
            if view.isHidden { view.isHidden = false }
        } else if !view.isHidden {
            if let window = view.window, let responder = window.firstResponder as? NSView, responder.isDescendant(of: view) {
                window.makeFirstResponder(nil)
            }
            view.isHidden = true
        }
    }
}

extension KeptHost where Value == Bool {
    /// Content that reads all it shows from the environment.
    init(isShown: Bool, @ViewBuilder content: @escaping () -> Content) {
        self.init(value: true, isShown: isShown) { _ in content() }
    }
}

final class KeptHostingView<Content: View>: NSHostingView<Content> {
    var onEscape: (() -> Void)?

    /// Hidden, it answers no shortcut. Esc typed in a field elsewhere in
    /// the window, as a name in the sidebar, is that field's.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !isHidden else { return false }
        if let onEscape, event.keyCode == 53, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            if let field = window?.firstResponder as? NSText, !field.isDescendant(of: self) { return false }
            onEscape()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    #if DEBUG || SCRIPTED_RUNS
    override var needsLayout: Bool {
        get { super.needsLayout }
        set {
            super.needsLayout = newValue
            if newValue { ChangeLog.layoutAsked(of: "KeptHostingView", "needsLayout") }
        }
    }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        ChangeLog.layoutAsked(of: "KeptHostingView", "invalidateIntrinsicContentSize")
    }

    override func layout() {
        ChangeLog.layoutAsked(of: "KeptHostingView", "layout")
        super.layout()
    }
    #endif
}

extension ProposedViewSize {
    /// The size proposed, for an AppKit view that fills whatever it is
    /// given; a small one when none is. Given to SwiftUI by
    /// `sizeThatFits`, it spares Auto Layout measuring every view inside
    /// (H1 and H2 in docs/perf/HOTSPOTS.md).
    var filled: CGSize {
        func fit(_ length: CGFloat?) -> CGFloat {
            guard let length, length.isFinite else { return 100 }
            return max(0, length)
        }
        return CGSize(width: fit(width), height: fit(height))
    }
}
