import SwiftUI

/// Behind a page without the system's bar, as a base or Recent: UIKit stops the
/// swipe back from the left edge with the bar, so the page allows it itself
/// while it is in front.
struct BackSwipe: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Host { Host() }

    func updateUIViewController(_ host: Host, context: Context) {}

    final class Host: UIViewController, UIGestureRecognizerDelegate {
        private weak var swipe: UIGestureRecognizer?
        /// UIKit's own, given back when the page leaves.
        private weak var usual: (any UIGestureRecognizerDelegate)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let swipe = navigationController?.interactivePopGestureRecognizer, swipe.delegate !== self else { return }
            self.swipe = swipe
            usual = swipe.delegate
            swipe.delegate = self
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard let swipe, swipe.delegate === self else { return }
            swipe.delegate = usual
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }

        /// A scroll under the finger, as the tabs, waits for the swipe back,
        /// as UIKit's own has it.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
