import SwiftUI

/// A note opening over the page: it slides in from the right on
/// `Theme.slide`, fading in over a still page background, and leaves the
/// same way backwards. `expansion` runs straight from 0 to 1 and the curve
/// is applied here, so closing plays the opening's path exactly in reverse.
/// The note panel beside a view slides on the same curve.
struct NotePageTransition: ViewModifier, Animatable {
    /// `expansion` runs on this, straight, for `Theme.slideCurve` to shape.
    static let animation = Animation.linear(duration: Theme.slideDuration)

    static func slideProgress(_ expansion: Double) -> Double {
        Theme.slideCurve.value(at: min(max(expansion, 0), 1))
    }

    var expansion: Double

    nonisolated var animatableData: Double {
        get { expansion }
        set { expansion = newValue }
    }

    func body(content: Content) -> some View {
        let progress = Self.slideProgress(expansion)

        content
            .opacity(fade(progress, from: 0.13, to: 1))
            .offset(x: Theme.slideDistance * (1 - progress))
            .background { Theme.page.opacity(fade(progress, from: 0, to: 0.63)) }
            .clipped()
    }

    private func fade(_ value: Double, from start: Double, to end: Double) -> Double {
        min(max((value - start) / (end - start), 0), 1)
    }
}

/// The view under a note opening over it steps a little aside, out of the
/// note's way.
struct NoteSourceSlide: ViewModifier, Animatable {
    var expansion: Double

    nonisolated var animatableData: Double {
        get { expansion }
        set { expansion = newValue }
    }

    func body(content: Content) -> some View {
        content.offset(x: -Theme.slideAside * NotePageTransition.slideProgress(expansion))
    }
}
