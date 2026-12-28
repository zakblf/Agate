import SwiftUI
import UIKit
import VaultKit

/// "Agate" in Share: the sheet over the app that shares, which writes the
/// note straight into the vault and closes. It can't open Agate (Apple
/// forbids it), and needs not to.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = ShareLook.style
        let host = UIHostingController(rootView: ShareSheet(model: model) { [weak self] saved in
            self?.finish(saved: saved)
        })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        Task { await model.load(items) }
    }

    /// Swiped down over a note saved at once: it stays, as after Done.
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        model.keepSaved()
    }

    /// Closes the sheet: done once the note is written, cancelled otherwise.
    private func finish(saved: Bool) {
        model.close()
        if saved {
            extensionContext?.completeRequest(returningItems: nil)
        } else {
            extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        }
    }
}
