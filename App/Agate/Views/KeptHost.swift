import AppKit
import QuartzCore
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
    /// How far to the right it comes in from and leaves to, as the note
    /// panel; nil shows and hides it at once.
    var travel: CGFloat?
    /// Whether it comes in from there the first time it is made too.
    var arrives = false
    /// Once it has left.
    var onAway: (() -> Void)?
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
        if isShown, arrives, let travel { view.slideIn(from: travel) }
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
            if view.isHidden || view.isLeaving {
                view.isHidden = false
                if let travel { view.slideIn(from: travel) }
            }
        } else if !view.isHidden, !view.isLeaving {
            if let window = view.window, let responder = window.firstResponder as? NSView, responder.isDescendant(of: view) {
                window.makeFirstResponder(nil)
            }
            if let travel {
                view.slideOut(to: travel, then: onAway)
            } else {
                view.isHidden = true
            }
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
    /// Whether it is on its way out.
    private(set) var isLeaving = false

    /// Comes in from `travel` points to the right, or on from where it is
    /// as it leaves. Core Animation moves it, from the moment the page is
    /// laid out: a note slow to read or a page slow to lay out does not
    /// hold it up.
    func slideIn(from travel: CGFloat) {
        let start = isLeaving ? shownOffset : travel
        isLeaving = false
        guard !CardMotion.reducesMotion else {
            layer?.removeAnimation(forKey: "slide")
            return
        }
        slide(from: start, to: 0)
    }

    /// Leaves `travel` points to the right, then hides.
    func slideOut(to travel: CGFloat, then onAway: (() -> Void)?) {
        isLeaving = true
        let left: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, self.isLeaving else { return }
            self.isLeaving = false
            self.isHidden = true
            self.layer?.removeAnimation(forKey: "slide")
            onAway?()
        }
        guard !CardMotion.reducesMotion, window != nil else {
            // Not in the middle of an update of the page.
            DispatchQueue.main.async(execute: left)
            return
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated(left) }
        slide(from: shownOffset, to: travel)
        CATransaction.commit()
    }

    private var shownOffset: CGFloat {
        guard let layer, layer.animation(forKey: "slide") != nil else { return 0 }
        return layer.presentation()?.value(forKeyPath: "transform.translation.x") as? CGFloat ?? 0
    }

    private func slide(from start: CGFloat, to end: CGFloat) {
        let slide = CardMotion.spring("transform.translation.x", CardMotion.panel)
        slide.fromValue = start
        slide.toValue = end
        if end != 0 {
            // It stays there until it is hidden.
            slide.fillMode = .forwards
            slide.isRemovedOnCompletion = false
        }
        layer?.add(slide, forKey: "slide")
    }

    /// Hidden or leaving, it answers no shortcut. Esc typed in a field elsewhere in
    /// the window, as a name in the sidebar, is that field's.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !isHidden, !isLeaving else { return false }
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
