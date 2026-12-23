import SwiftUI
import VaultKit

/// A short message over the bar after a deletion, a move or an
/// import, with Undo or Details, as on the Mac.
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let undo: (@MainActor () async -> Void)?
    var action: Action?

    /// A button of the toast other than Undo.
    struct Action {
        let title: String
        let run: @MainActor () -> Void
    }

    static func == (lhs: Toast, rhs: Toast) -> Bool { lhs.id == rhs.id }
}

extension MobileModel {
    /// Says what happened in a toast whose Undo button puts it back.
    func offerUndo(_ message: String, _ undo: @escaping @MainActor () async -> Void) {
        let toast = Toast(message: message, undo: undo)
        self.toast = toast
        Task {
            try? await Task.sleep(for: .seconds(6))
            if self.toast?.id == toast.id { self.toast = nil }
        }
    }

    /// Says in a toast what an import made, with Details when files stayed
    /// behind or something is worth a look.
    func announceImport(_ report: VaultConverter.Report, from source: URL) {
        let bases = Counts.bases(report.bases.count)
        let notes = Counts.notes(report.notes)
        let hasMore = !report.skipped.isEmpty || !report.duplicateTitles.isEmpty || !report.unusedTemplates.isEmpty
        let details = Toast.Action(title: String(localized: "Details")) { [weak self] in
            self?.importReport = report
        }
        let toast = Toast(message: String(localized: "\(source.lastPathComponent) imported: \(bases), \(notes)."), undo: nil, action: hasMore ? details : nil)
        self.toast = toast
        Task {
            try? await Task.sleep(for: .seconds(8))
            if self.toast?.id == toast.id { self.toast = nil }
        }
    }

    /// Runs the toast's Undo once.
    func undoToast() async {
        guard let undo = toast?.undo else { return }
        toast = nil
        await undo()
    }
}

/// The toast, on a glass capsule.
struct ToastView: View {
    @Environment(MobileModel.self) private var model
    let toast: Toast

    var body: some View {
        HStack(spacing: 12) {
            Text(toast.message)
                .font(.subheadline)
                .lineLimit(2)
            Spacer(minLength: 4)
            if toast.undo != nil {
                Button("Undo") {
                    Task { await model.undoToast() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.primary)
                .buttonStyle(.glass)
            }
            if let action = toast.action {
                Button(action.title) {
                    model.toast = nil
                    action.run()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.primary)
                .buttonStyle(.glass)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 16)
    }
}

/// The toast over what is at the bottom: the bar, or the chat's field.
struct ToastOverlay: ViewModifier {
    @Environment(MobileModel.self) private var model

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast = model.toast, model.isVaultOpen {
                    ToastView(toast: toast)
                        .padding(.bottom, 72)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(Theme.motion, value: model.toast)
    }
}

extension UIApplication {
    /// Puts the keyboard away, whatever it writes in.
    static func hideKeyboard() {
        shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
