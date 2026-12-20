import AppKit
import VaultKit

/// A short message at the bottom of the window, with an Undo button, or
/// another button that says more, such as Details after an import.
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let undo: (@MainActor () -> Void)?
    var action: Action?

    /// A button of the toast other than Undo.
    struct Action {
        let title: String
        let run: @MainActor () -> Void
    }

    static func == (lhs: Toast, rhs: Toast) -> Bool { lhs.id == rhs.id }
}

/// Runs undo actions for `UndoManager`, which calls an Objective-C
/// selector with the action boxed as its object.
@MainActor
final class UndoTarget: NSObject {
    final class Box: NSObject {
        let action: @MainActor () -> Void

        init(_ action: @escaping @MainActor () -> Void) {
            self.action = action
        }
    }

    @objc func run(_ box: Box) {
        box.action()
    }
}

/// An undo that runs once, whether from ⌘Z or from the toast's button.
@MainActor
private final class OnceAction {
    private var action: (@MainActor (AppModel) -> Void)?

    init(_ action: @escaping @MainActor (AppModel) -> Void) {
        self.action = action
    }

    func run(_ model: AppModel) {
        let action = self.action
        self.action = nil
        action?(model)
    }
}

extension AppModel {
    /// Adds an action to the window's Undo (⌘Z).
    func registerUndo(_ name: String, _ action: @escaping @MainActor (AppModel) -> Void) {
        guard let undoManager else { return }
        let box = UndoTarget.Box { [weak self] in
            if let self { action(self) }
        }
        undoManager.registerUndo(withTarget: undoTarget, selector: #selector(UndoTarget.run(_:)), object: box)
        undoManager.setActionName(name)
    }

    /// Registers an undo and says what happened in a toast whose Undo
    /// button does the same.
    func offerUndo(_ message: String, action name: String, _ undo: @escaping @MainActor (AppModel) -> Void) {
        let once = OnceAction(undo)
        registerUndo(name) { once.run($0) }
        showToast(message) { [weak self] in
            if let self { once.run(self) }
        }
    }

    /// Asks before something is deleted, in a sheet on the window in front.
    func confirm(_ title: String, message: String, action: String, perform: @escaping @MainActor () -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: action).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard let window = activeWindow?.window ?? NSApp.keyWindow else {
            if alert.runModal() == .alertFirstButtonReturn { perform() }
            return
        }
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            MainActor.assumeIsolated { perform() }
        }
    }

    func showToast(_ message: String, undo: (@MainActor () -> Void)? = nil, action: Toast.Action? = nil) {
        let toast = Toast(message: message, undo: undo, action: action)
        self.toast = toast
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, self.toast?.id == toast.id else { return }
            self.toast = nil
        }
    }

    /// Puts back at `original` an item or folder that was just moved to
    /// the Trash.
    func putBack(_ trashed: URL, at original: URL) {
        guard let store else { return }
        do {
            try store.putBack(trashed, at: original)
            reloadSidebar()
            Task {
                await reloadItems()
                await refreshAll()
            }
        } catch {
            show(error)
        }
    }
}
