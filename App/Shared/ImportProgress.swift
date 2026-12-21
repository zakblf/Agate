import Observation
import SwiftUI

/// How far the import being copied has gone, for the page that waits on
/// it: the notes and files copied, out of all of them. One import copies
/// at a time.
@MainActor @Observable
final class ImportProgress {
    static let shared = ImportProgress()

    private(set) var done = 0
    private(set) var total = 0

    /// Before a copy starts: nothing counted yet.
    func reset() {
        done = 0
        total = 0
    }

    /// What `VaultConverter.convert` calls from the thread that copies.
    nonisolated static let handler: @Sendable (Int, Int) -> Void = { done, total in
        Task { @MainActor in shared.heard(done, total) }
    }

    private func heard(_ done: Int, _ total: Int) {
        // The hops to the main thread may land out of order: never back.
        guard total != self.total || done > self.done else { return }
        self.done = done
        self.total = total
    }
}

/// The copy's progress, in a line: a small bar and "1,240 of 4,646".
/// Until the first count, a spinner.
struct ImportProgressLine: View {
    private var progress: ImportProgress { .shared }

    var body: some View {
        if progress.total > 0 {
            HStack(spacing: 8) {
                ProgressView(value: Double(progress.done), total: Double(progress.total))
                    .progressViewStyle(.linear)
                    .tint(Theme.accent)
                    .frame(width: 90)
                Text("\(progress.done) of \(progress.total)")
                    .font(Theme.small.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .fixedSize()
            }
            .accessibilityElement(children: .combine)
        } else {
            ProgressView()
                .controlSize(.small)
        }
    }
}
