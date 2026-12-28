import Foundation

/// Hears of the files that change in a vault folder through file
/// coordination: iCloud writes what comes from other devices with
/// `NSFileCoordinator`, as other apps do, and the coordinator tells every
/// presenter of the folder. The iPhone has no FSEvents (`VaultWatcher`),
/// and `NSMetadataQuery` only sees the app's own iCloud container, not a
/// folder picked in Files: this works for both.
///
/// Changes are reported together, a moment after the last one, as paths.
/// Writes made without coordination (a shell, some sync tools) are not
/// seen; the sync passes (`SyncMonitor`) still catch those.
public final class FolderPresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    public let presentedItemURL: URL?
    public let presentedItemOperationQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        return queue
    }()

    private let delay: Duration
    private let handler: @MainActor @Sendable ([String]) -> Void
    private let conflictHandler: @MainActor @Sendable () -> Void
    private let lock = NSLock()
    private var changed: Set<String> = []
    private var isScheduled = false
    private var isStarted = false

    /// `onConflict` is told when iCloud keeps two versions of a file, which
    /// a sync pass settles: the file itself may not change.
    public init(
        root: URL, delay: Duration = .milliseconds(300), onConflict: @escaping @MainActor @Sendable () -> Void = {},
        handler: @escaping @MainActor @Sendable ([String]) -> Void
    ) {
        presentedItemURL = root.standardizedFileURL
        self.delay = delay
        self.handler = handler
        conflictHandler = onConflict
    }

    public func start() {
        lock.withLock {
            guard !isStarted else { return }
            isStarted = true
            NSFileCoordinator.addFilePresenter(self)
        }
    }

    /// Must be called before letting it go: the coordinator holds on to
    /// its presenters.
    public func stop() {
        lock.withLock {
            guard isStarted else { return }
            isStarted = false
            NSFileCoordinator.removeFilePresenter(self)
        }
    }

    // MARK: NSFilePresenter

    public func presentedSubitemDidChange(at url: URL) {
        note(url)
    }

    public func presentedSubitemDidAppear(at url: URL) {
        note(url)
    }

    public func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) {
        note(oldURL)
        note(newURL)
    }

    public func presentedSubitem(at url: URL, didGain version: NSFileVersion) {
        guard version.isConflict else { return }
        let conflictHandler = conflictHandler
        Task { @MainActor in conflictHandler() }
    }

    public func accommodatePresentedSubitemDeletion(at url: URL, completionHandler: @escaping @Sendable (Error?) -> Void) {
        note(url)
        completionHandler(nil)
    }

    // MARK: Reporting

    private func note(_ url: URL) {
        let shouldSchedule = lock.withLock { () -> Bool in
            changed.insert(url.standardizedFileURL.path)
            guard !isScheduled else { return false }
            isScheduled = true
            return true
        }
        guard shouldSchedule else { return }
        let delay = delay
        Task.detached { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self else { return }
            let paths = self.lock.withLock { () -> [String] in
                defer {
                    self.changed = []
                    self.isScheduled = false
                }
                return self.isStarted ? Array(self.changed) : []
            }
            guard !paths.isEmpty else { return }
            await self.handler(paths.sorted())
        }
    }
}
