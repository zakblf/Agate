import Foundation

/// File access that cooperates with iCloud and other apps: every read and
/// write goes through `NSFileCoordinator`, and writes are atomic (temporary
/// file, then rename) so a crash or a sync never leaves half a note.
enum FileIO {
    /// Whether a file's bytes are on this device: reading one that iCloud
    /// has evicted would bring it down again.
    static func isOnDevice(_ url: URL) -> Bool {
        var info = stat()
        // SF_DATALESS, in <sys/stat.h>.
        return lstat(url.path, &info) == 0 && info.st_flags & 0x4000_0000 == 0
    }

    static func read(_ url: URL) throws -> Data {
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { actual in
            result = Result { try Data(contentsOf: actual) }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    static func readString(_ url: URL) throws -> String {
        let data = try read(url)
        if let text = String(data: data, encoding: .utf8) { return text }
        return String(decoding: data, as: UTF8.self)
    }

    /// Reads a file of a folder Agate only reads, as an import's source:
    /// straight from the disk, without the coordinator. On a busy iCloud
    /// Drive each coordinated read waits for the file provider, up to a
    /// second or two a file, so reading 1,400 notes took a quarter of an
    /// hour; read directly, they take a second. A file iCloud has not
    /// downloaded yet (a placeholder on iPhone) fails to read directly and
    /// goes through the coordinator, which downloads it.
    static func readSourceString(_ url: URL) throws -> String {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            data = try read(url)
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        return String(decoding: data, as: UTF8.self)
    }

    /// The file keeps the day it was made: written atomically, it is a new
    /// file each time, which would make it as new as its last change.
    static func write(_ data: Data, to url: URL) throws {
        var result: Result<Void, Error> = .success(())
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { actual in
            let created = (try? FileManager.default.attributesOfItem(atPath: actual.path))?[.creationDate] as? Date
            result = Result {
                try data.write(to: actual, options: .atomic)
                if let created {
                    try? FileManager.default.setAttributes([.creationDate: created], ofItemAtPath: actual.path)
                }
            }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    static func write(_ text: String, to url: URL) throws {
        try write(Data(text.utf8), to: url)
    }

    /// Gives `target` the creation and modification dates of `source`.
    static func copyDates(from source: URL, to target: URL) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: source.path) else { return }
        var dates: [FileAttributeKey: Any] = [:]
        if let created = attributes[.creationDate] { dates[.creationDate] = created }
        if let modified = attributes[.modificationDate] { dates[.modificationDate] = modified }
        try? FileManager.default.setAttributes(dates, ofItemAtPath: target.path)
    }

    static func move(_ source: URL, to destination: URL) throws {
        var result: Result<Void, Error> = .success(())
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: source, options: .forMoving,
            writingItemAt: destination, options: .forReplacing,
            error: &coordinationError
        ) { actualSource, actualDestination in
            result = Result {
                try FileManager.default.createDirectory(
                    at: actualDestination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: actualSource, to: actualDestination)
            }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    static func remove(_ url: URL) throws {
        var result: Result<Void, Error> = .success(())
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forDeleting, error: &coordinationError) { actual in
            result = Result { try FileManager.default.removeItem(at: actual) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    /// Moves to the system's Trash and returns where it is there.
    static func trash(_ url: URL) throws -> URL {
        var result: Result<URL, Error> = .failure(CocoaError(.fileWriteUnknown))
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forDeleting, error: &coordinationError) { actual in
            result = Result {
                var trashed: NSURL?
                try FileManager.default.trashItem(at: actual, resultingItemURL: &trashed)
                return (trashed as URL?) ?? actual
            }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    static func createDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// Looks at the link itself: `path` drops the trailing slash a listed
    /// folder carries, which would make the check see the link's target.
    static func isSymbolicLink(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink
    }
}
