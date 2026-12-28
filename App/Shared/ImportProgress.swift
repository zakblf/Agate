import Observation
import SwiftUI

/// The import under way, for the page that waits on it: what it does, how
/// far it has gone, and how to stop it. One import runs at a time.
@MainActor @Observable
final class ImportProgress {
    static let shared = ImportProgress()

    enum Step {
        /// Asking iCloud for the files not on this device yet.
        case downloading
        case reading
        case copying

        var title: String {
            switch self {
            case .downloading: String(localized: "Downloading from iCloud")
            case .reading: String(localized: "Reading Notes")
            case .copying: String(localized: "Copying Notes")
            }
        }
    }

    typealias Handler = @Sendable (_ done: Int, _ total: Int) -> Void

    /// What it does now; nil when no import runs.
    private(set) var step: Step?
    private(set) var done = 0
    private(set) var total = 0
    /// Which run is on show: one cancelled still says a word or two after
    /// the next has started.
    @ObservationIgnored private var runID = 0
    /// Stops what runs now.
    @ObservationIgnored private var stop: (() -> Void)?

    /// Does one step of an import off the main thread, on show until it
    /// ends. `work` says how far it is with the handler it gets. Throws
    /// `CancellationError` once cancelled.
    func run<T: Sendable>(_ step: Step, _ work: @escaping @Sendable (@escaping Handler) async throws -> T) async throws -> T {
        runID += 1
        let id = runID
        self.step = step
        done = 0
        total = 0
        let task = Task.detached(priority: .userInitiated) {
            try await work { done, total in
                Task { @MainActor in ImportProgress.shared.heard(done, total, in: id) }
            }
        }
        stop = { task.cancel() }
        defer {
            if id == runID {
                self.step = nil
                stop = nil
            }
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func cancel() { stop?() }

    private func heard(_ done: Int, _ total: Int, in id: Int) {
        // The hops to the main thread may land out of order: never back.
        guard id == runID, step != nil, total != self.total || done > self.done else { return }
        self.done = done
        self.total = total
    }
}

/// A thin bar that fills in the accent, as wide as asked.
struct ProgressBar: View {
    let done: Int
    let total: Int
    var width: CGFloat = 90

    var body: some View {
        ProgressView(value: Double(min(done, total)), total: Double(max(total, 1)))
            .progressViewStyle(.linear)
            .tint(Theme.accent)
            .frame(width: width)
    }
}

/// What a long wait shows in the middle of its page: what is being done,
/// how far it is, and Cancel when it can be stopped.
struct ProgressPage: View {
    let title: String
    let done: Int
    let total: Int
    var cancel: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Text(title)
                .font(.headline)
            if total > 0 {
                ProgressBar(done: done, total: total, width: 200)
                Text("\(done) of \(total)")
                    .font(Theme.small.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
            if let cancel {
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}

/// How far the open vault is read, in a line: "Reading 1,240 of 4,646".
struct ReadingLine: View {
    let done: Int
    let total: Int

    var body: some View {
        HStack(spacing: 8) {
            ProgressBar(done: done, total: total, width: 64)
            Text("Reading \(done) of \(total)")
                .font(Theme.small.monospacedDigit())
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Covers a page an import starts from with how far the import is,
    /// while one runs. The page closed, the import stops.
    func showsImportProgress() -> some View { modifier(ImportProgressCover()) }
}

private struct ImportProgressCover: ViewModifier {
    func body(content: Content) -> some View {
        let progress = ImportProgress.shared
        content
            .disabled(progress.step != nil)
            .opacity(progress.step == nil ? 1 : 0)
            .overlay {
                if let step = progress.step {
                    ProgressPage(title: step.title, done: progress.done, total: progress.total) { progress.cancel() }
                        .transition(.opacity)
                }
            }
            .animation(Theme.quick, value: progress.step == nil)
            .onDisappear { progress.cancel() }
    }
}
