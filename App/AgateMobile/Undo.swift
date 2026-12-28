import SwiftUI
import VaultKit

/// A short message over the bar after a deletion, a move or an
/// import, with Undo or Details, as on the Mac.
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    /// Undo, or Details.
    let action: Action?

    struct Action {
        let title: String
        let run: @MainActor () async -> Void
    }

    static func == (lhs: Toast, rhs: Toast) -> Bool { lhs.id == rhs.id }
}

extension MobileModel {
    /// Says what happened in a toast whose Undo button puts it back.
    func offerUndo(_ message: String, _ undo: @escaping @MainActor () async -> Void) {
        show(Toast(message: message, action: .init(title: String(localized: "Undo"), run: undo)), seconds: 6)
    }

    /// Says something is done, with nothing to put back.
    func say(_ message: String) {
        show(Toast(message: message, action: nil), seconds: 4)
    }

    private func show(_ toast: Toast, seconds: Int) {
        self.toast = toast
        Task {
            try? await Task.sleep(for: .seconds(seconds))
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
        let message = String(localized: "\(source.lastPathComponent) imported: \(bases), \(notes).")
        show(Toast(message: message, action: hasMore ? details : nil), seconds: 8)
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
            if let action = toast.action {
                Button(action.title) {
                    model.toast = nil
                    Task { await action.run() }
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

/// The toast over what is at the bottom: the bar, or the chat's field. Once on
/// the app, and once on the sheet of Options, which would cover it.
struct ToastOverlay: ViewModifier {
    @Environment(MobileModel.self) private var model
    var isOverOptions = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast = model.toast, model.isVaultOpen, isOverOptions == (model.options.subject != nil) {
                    ToastView(toast: toast)
                        .padding(.bottom, isOverOptions ? 12 : 72)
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
