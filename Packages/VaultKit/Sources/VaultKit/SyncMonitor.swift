import Foundation

/// Where a vault stands with iCloud after a sync pass.
public struct SyncStatus: Sendable, Equatable {
    /// Paths (relative to the vault) of files still being downloaded.
    public var pending: Set<String> = []
    /// Copies made by the last pass to keep both sides of a conflict.
    public var conflictCopies: [String] = []
    /// Whether the vault lives in iCloud Drive at all.
    public var isInICloud = false

    public init() {}

    public var isDownloading: Bool { !pending.isEmpty }
}

/// Keeps a vault in iCloud Drive fully on this device, instead of waiting
/// for the system to fetch files when it decides to.
///
/// Each pass lists the whole vault, asks iCloud for every file that is not
/// downloaded yet (`base.json` and notes first, then PDFs and images), and
/// settles conflicts by keeping both versions side by side.
public enum VaultSync {
    /// One pass at a time: a pass asked for while one runs (a poke)
    /// waits for it, so two never settle the same conflict twice.
    private static let passLock = NSLock()

    /// Runs one pass. Cheap when everything is already downloaded.
    public static func pass(in store: VaultStore) -> SyncStatus {
        passLock.withLock { runPass(in: store) }
    }

    private static func runPass(in store: VaultStore) -> SyncStatus {
        var status = SyncStatus()
        let keys: [URLResourceKey] = [
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
            .ubiquitousItemHasUnresolvedConflictsKey, .isDirectoryKey,
        ]
        guard let enumerator = FileManager.default.enumerator(at: store.root, includingPropertiesForKeys: keys, options: [])
        else { return status }

        var firstWave: [URL] = []
        var secondWave: [URL] = []
        var conflicted: [URL] = []
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            if name == VaultLayout.oldTrashDirectory || name == ".DS_Store" {
                enumerator.skipDescendants()
                continue
            }
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true { continue }
            if values?.isUbiquitousItem == true { status.isInICloud = true }

            let target: URL
            if let real = realURL(forPlaceholder: url) {
                target = real
                status.isInICloud = true
            } else if values?.isUbiquitousItem == true, let downloading = values?.ubiquitousItemDownloadingStatus,
                      downloading != .current {
                target = url
            } else {
                if values?.ubiquitousItemHasUnresolvedConflicts == true { conflicted.append(url) }
                continue
            }
            status.pending.insert(store.relativePath(of: target))
            if isFirstWave(target) { firstWave.append(target) } else { secondWave.append(target) }
        }

        for url in firstWave + secondWave {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        }
        for url in conflicted {
            if let copies = try? resolveConflicts(at: url, in: store) {
                status.conflictCopies += copies.map { store.relativePath(of: $0) }
            }
        }
        return status
    }

    /// Notes, base settings and vault settings come first: they are small
    /// and the app needs them to show anything.
    static func isFirstWave(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "md" || ext == "json" || ext == VaultLayout.lockedNoteExtension || ext == "sealed"
    }

    /// iCloud shows a file that is not downloaded as `.Name.ext.icloud`.
    /// Returns the file's real URL for such a placeholder.
    public static func realURL(forPlaceholder url: URL) -> URL? {
        let name = url.lastPathComponent
        guard name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > 8 else { return nil }
        let real = String(name.dropFirst().dropLast(".icloud".count))
        return url.deletingLastPathComponent().appendingPathComponent(real)
    }

    /// Keeps every conflicting version of a file: the current one stays,
    /// each other one is saved next to it as
    /// "Dune (conflict iPhone 2026-10-04).md". Returns those copies.
    @discardableResult
    public static func resolveConflicts(at url: URL, in store: VaultStore) throws -> [URL] {
        guard let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !versions.isEmpty else { return [] }
        // Settings are joined into the file, not set aside where nothing
        // reads them again. One that can't be read is set aside as before.
        if let current = try? FileIO.read(url), let merged = mergedSettings(current, versions, fileName: url.lastPathComponent) {
            try FileIO.write(merged, to: url)
            for version in versions { version.isResolved = true }
            try NSFileVersion.removeOtherVersionsOfItem(at: url)
            return []
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        var copies: [URL] = []
        for version in versions {
            let device = (try? VaultStore.sanitize(version.localizedNameOfSavingComputer ?? "")) ?? "another device"
            let day = formatter.string(from: version.modificationDate ?? Date())
            let destination = conflictCopyURL(for: url, device: device, day: day)
            try FileIO.write(Data(contentsOf: version.url), to: destination)
            version.isResolved = true
            copies.append(destination)
        }
        try NSFileVersion.removeOtherVersionsOfItem(at: url)
        return copies
    }

    /// A free name for another device's version of `url`, next to it:
    /// "Dune (conflict iPhone 2026-10-04).md". A PDF or image locked on its
    /// own keeps both its extensions, "Lease (conflict …).pdf.locked", which
    /// say what it is.
    static func conflictCopyURL(for url: URL, device: String, day: String) -> URL {
        var stem = url.deletingPathExtension().lastPathComponent
        var ext = url.pathExtension
        let inner = (stem as NSString).pathExtension
        if ext.lowercased() == VaultLayout.lockedNoteExtension, !inner.isEmpty {
            ext = inner + "." + ext
            stem = (stem as NSString).deletingPathExtension
        }
        let folder = url.deletingLastPathComponent()
        let name = VaultStore.freeName(stem + " (conflict \(device) \(day))", extension: ext) {
            FileIO.exists(folder.appendingPathComponent($0))
        }
        return folder.appendingPathComponent(name)
    }

    /// The current settings joined with every other version; nil when
    /// the file is not settings or a version can't be read.
    static func mergedSettings(_ current: Data, _ versions: [NSFileVersion], fileName: String) -> Data? {
        var merged = current
        for version in versions {
            guard let other = try? Data(contentsOf: version.url),
                  let joined = SettingsMerge.merged(merged, other, fileName: fileName) else { return nil }
            merged = joined
        }
        return merged
    }

    /// Asks iCloud for one file now, for a note the user just opened.
    public static func download(_ url: URL) {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
    }
}

/// Runs sync passes in the background: every two seconds while files are
/// still coming down, then every `idleInterval` to catch new ones, and
/// whenever `poke` says something may have changed.
public final class SyncMonitor: @unchecked Sendable {
    private let store: VaultStore
    private let idleInterval: Duration
    private let handler: @MainActor @Sendable (SyncStatus) -> Void
    private var task: Task<Void, Never>?

    /// Each pass lists the whole vault, so it is made rarely when nothing is
    /// coming down: both apps hear of new files from the folder
    /// (`VaultWatcher`, `FolderPresenter`) and poke it then.
    public init(
        store: VaultStore, idleInterval: Duration = .seconds(300),
        handler: @escaping @MainActor @Sendable (SyncStatus) -> Void
    ) {
        self.store = store
        self.idleInterval = idleInterval
        self.handler = handler
    }

    deinit {
        task?.cancel()
    }

    public func start() {
        guard task == nil else { return }
        let store = store
        let handler = handler
        let idleInterval = idleInterval
        task = Task.detached(priority: .utility) {
            // After a poke the first pass is always reported: the handler
            // tells it from what it has.
            var previous: SyncStatus?
            while !Task.isCancelled {
                let status = VaultSync.pass(in: store)
                // A pass cancelled meanwhile leaves its news to the next one.
                guard !Task.isCancelled else { return }
                if status != previous || !status.conflictCopies.isEmpty {
                    await handler(status)
                }
                previous = status
                guard status.isInICloud else { return }
                try? await Task.sleep(for: status.isDownloading ? .seconds(2) : idleInterval)
            }
        }
    }

    /// Runs a pass now: the app came back to the foreground, or files
    /// changed in the folder.
    public func poke() {
        stop()
        start()
    }

    public func stop() {
        task?.cancel()
        task = nil
    }
}
