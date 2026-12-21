import CryptoKit
import Foundation

/// A note's past versions, as Obsidian's File Recovery keeps them: on this
/// device only, outside the vault so iCloud never carries them, for seven
/// days.
///
/// Before a note is written, the version on disk is kept if none was kept
/// in the last five minutes: the history holds the note as it was before
/// each stretch of editing. A version is the file's own bytes, compressed:
/// the text of a locked note stays sealed in it, as on disk. Locking a note
/// or its base deletes the versions kept before, in clear. Notes of a
/// locked base, sealed whole with their title, keep no history.
public struct NoteHistory: Sendable {
    /// Where the versions of this vault's notes are: one folder per note.
    public let folder: URL
    let store: VaultStore
    /// Whether versions are kept: always in a folder given, in the
    /// default one once the app turns it on (not in VaultKit's tests).
    let isOn: Bool

    /// Turned on by the apps as a vault opens.
    public nonisolated(unsafe) static var keepsVersions = false

    /// At most one version every `interval` per note.
    public static let interval: TimeInterval = 5 * 60
    /// Versions older than this are deleted.
    public static let retention: TimeInterval = 7 * 24 * 3600

    public init(store: VaultStore, folder: URL? = nil) {
        self.store = store
        self.folder = folder ?? Self.defaultLocation(forVault: store.root)
        self.isOn = folder != nil || Self.keepsVersions
    }

    /// The app's Application Support folder, one folder per vault, named
    /// after a hash of the vault's path as the index is. It is left out of
    /// the device's backups, like the index.
    public static func defaultLocation(forVault root: URL) -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Agate/History/\(digest(root.standardizedFileURL.path))", isDirectory: true)
    }

    static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// The folder of one note's versions, from its place in the vault.
    func folder(of url: URL) -> URL {
        folder.appendingPathComponent(Self.digest(store.relativePath(of: url).lowercased()), isDirectory: true)
    }

    static func keepsHistory(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "md" || url.pathExtension.lowercased() == "markdown"
    }

    // MARK: Keeping

    /// Keeps the note on disk at `url` as a version, unless one was kept
    /// in the last five minutes (`force` keeps it anyway: before a version
    /// is restored over it). Never throws: a history that can't be written
    /// must not stop a note from being saved.
    public func keepVersion(of url: URL, force: Bool = false, now: Date = Date()) {
        guard isOn, Self.keepsHistory(url), let data = try? Data(contentsOf: url), !data.isEmpty else { return }
        let notes = folder(of: url)
        let versions = Self.versions(in: notes)
        if !force, let last = versions.first, now.timeIntervalSince(last.date) < Self.interval { return }
        // The same bytes as the newest version: nothing to keep.
        if let last = versions.first, let previous = try? Self.decompress(Data(contentsOf: last.file)), previous == data { return }
        guard let compressed = try? (data as NSData).compressed(using: .lzfse) as Data else { return }
        do {
            try FileIO.createDirectory(notes)
            Self.excludeFromBackup(folder)
            let name = "\(Int64(now.timeIntervalSince1970 * 1000)).lzfse"
            try compressed.write(to: notes.appendingPathComponent(name), options: .atomic)
        } catch {
            return
        }
        for old in versions where now.timeIntervalSince(old.date) > Self.retention {
            try? FileManager.default.removeItem(at: old.file)
        }
    }

    /// A note's history follows it when it is renamed or moved.
    public func moved(from old: URL, to new: URL) {
        guard isOn, Self.keepsHistory(old) else { return }
        let from = folder(of: old), to = folder(of: new)
        guard from != to, FileManager.default.fileExists(atPath: from.path) else { return }
        try? FileManager.default.removeItem(at: to)
        try? FileManager.default.moveItem(at: from, to: to)
    }

    /// Deletes a note's versions, as it is locked: they hold its text in
    /// clear. Whether versions are kept now or not, those there go.
    public func forget(_ url: URL) {
        guard Self.keepsHistory(url) else { return }
        try? FileManager.default.removeItem(at: folder(of: url))
    }

    /// Deletes every version older than seven days, in the background,
    /// and the folders left empty.
    public func removeExpired(now: Date = Date()) {
        let folder = folder
        Task.detached(priority: .background) {
            let manager = FileManager.default
            guard let notes = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
            for note in notes {
                let versions = Self.versions(in: note)
                var left = versions.count
                for version in versions where now.timeIntervalSince(version.date) > Self.retention {
                    if (try? manager.removeItem(at: version.file)) != nil { left -= 1 }
                }
                if left == 0 { try? manager.removeItem(at: note) }
            }
        }
    }

    // MARK: Reading

    /// A note's versions, the newest first.
    public func versions(of url: URL) -> [NoteVersion] {
        Self.versions(in: folder(of: url))
    }

    static func versions(in folder: URL) -> [NoteVersion] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
        return files.compactMap { file -> NoteVersion? in
            guard file.pathExtension == "lzfse", let ms = Int64(file.deletingPathExtension().lastPathComponent) else { return nil }
            return NoteVersion(file: file, date: Date(timeIntervalSince1970: TimeInterval(ms) / 1000))
        }
        .sorted { $0.date > $1.date }
    }

    /// The note a version holds, its text still sealed if it was.
    public func note(of version: NoteVersion) throws -> Note {
        let data = try Self.decompress(Data(contentsOf: version.file))
        return NoteCodec.decode(String(decoding: data, as: UTF8.self))
    }

    static func decompress(_ data: Data) throws -> Data {
        try (data as NSData).decompressed(using: .lzfse) as Data
    }

    static func excludeFromBackup(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}

/// One past version of a note.
public struct NoteVersion: Identifiable, Hashable, Sendable {
    public let file: URL
    public let date: Date
    public var id: URL { file }
}
