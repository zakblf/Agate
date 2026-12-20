import SwiftUI

/// Why a page or a view has nothing to show, the same way on the Mac and the
/// iPhone: a small thin icon that says which case it is, one gray line, and
/// a small button in the accent when something can be done about it. Used
/// for empty views, views their filters or a search empty, locked bases,
/// notes and files, and what can't be found or opened.
struct EmptyState: View {
    let systemImage: String
    let message: String
    var actionTitle: String?
    /// Return presses the button, as on the app's lock screen.
    var isDefaultAction = false
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(Theme.stateIcon)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
            Text(message)
                .font(Theme.body)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
            if let actionTitle {
                Button(actionTitle, action: action)
                    .buttonStyle(StateButtonStyle())
                    .keyboardShortcut(isDefaultAction ? .defaultAction : nil)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The small button of an `EmptyState`, in the accent, always a capsule. On
/// Mac, the system's default button at its large size; on iPhone, a pill
/// about 36 points tall in the body text, which still answers a touch 44
/// points tall.
struct StateButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        #if os(macOS)
        Button(configuration)
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .accentTint()
        #else
        Button(configuration)
            .buttonStyle(StatePillStyle())
        #endif
    }
}

#if os(iOS)
/// The pill drawn by `StateButtonStyle` on iPhone.
private struct StatePillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.bodyMedium)
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Theme.accent, in: .capsule)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .frame(minHeight: Theme.buttonSize)
            .contentShape(.rect)
    }
}
#endif

/// What a pane says while nothing is open in it, such as the note beside the
/// List view on Mac: one quiet gray line, with no icon or title, since
/// nothing is wrong. A shortcut in it is set in medium weight.
struct QuietHint: View {
    let text: Text

    init(_ text: Text) {
        self.text = text
    }

    var body: some View {
        text
            .font(Theme.body)
            .foregroundStyle(Theme.secondaryText)
            .multilineTextAlignment(.center)
    }
}
