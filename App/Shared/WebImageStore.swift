import CryptoKit
import Foundation
import ImageIO
import Synchronization

/// Web images downloaded once into Caches/Agate/Images, named by the hash
/// of their address, for both apps. A note may come from anyone: a download
/// stops past `maxBytes`, and the folder stays under `folderLimit`, the
/// images least recently shown going first.
///
/// Off until the user turns it on in Settings: an image in a note from
/// someone else tells its server when the note is opened, and from where.
enum WebImageStore {
    /// The setting, in the user defaults; false when never set.
    static let enabledKey = "loadsWebImages"
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static let maxBytes = 20 << 20
    static let folderLimit = 200 << 20

    private static let folder: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let folder = caches.appendingPathComponent("Agate/Images", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Task.detached(priority: .background) { prune(folder) }
        return folder
    }()

    /// No cache of its own on disk: the folder is the only copy.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.httpAdditionalHeaders = ["User-Agent": "Agate"]
        return URLSession(configuration: configuration)
    }()

    static func file(for url: URL) async -> URL? {
        guard isEnabled else { return nil }
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        let file = folder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: file.path) {
            // Shown again: the last to go when the folder is trimmed.
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            return file
        }
        guard let data = await download(url),
              CGImageSourceCreateWithData(data as CFData, nil).map({ CGImageSourceGetCount($0) > 0 }) == true
        else { return nil }
        try? data.write(to: file, options: .atomic)
        trimIfNeeded(adding: data.count)
        return file
    }

    /// Bytes written since the folder was last trimmed. Trimming only at
    /// launch let an app left open all day grow the folder without end.
    private static let written = Mutex(0)

    private static func trimIfNeeded(adding bytes: Int) {
        let due = written.withLock { total in
            total += bytes
            guard total > folderLimit / 10 else { return false }
            total = 0
            return true
        }
        if due { Task.detached(priority: .background) { prune(folder) } }
    }

    /// The body of a successful answer, unless it is larger than an image
    /// should be.
    private static func download(_ url: URL) async -> Data? {
        guard let (bytes, response) = try? await session.bytes(from: url) else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        let expected = response.expectedContentLength
        guard expected <= maxBytes else { return nil }
        var data = Data()
        if expected > 0 { data.reserveCapacity(Int(expected)) }
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > maxBytes { return nil }
            }
        } catch {
            return nil
        }
        return data
    }

    /// Deletes the images least recently shown until the folder is under
    /// its limit.
    private static func prune(_ folder: URL) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        else { return }
        var entries = files.compactMap { file -> (url: URL, date: Date, size: Int)? in
            guard let values = try? file.resourceValues(forKeys: keys) else { return nil }
            return (file, values.contentModificationDate ?? .distantPast, values.fileSize ?? 0)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > folderLimit else { return }
        entries.sort { $0.date < $1.date }
        for entry in entries where total > folderLimit {
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }
}
