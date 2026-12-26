import Foundation

/// Where the value of an Image field points. Like Obsidian, it can be a web
/// link, a path on this Mac, a path inside the vault or base
/// (`.assets/dune.jpg`), or a file name in `[[dune.jpg]]` wherever it sits
/// in the vault. Markdown image syntax (`![](…)`) is accepted too.
public enum ImageSource {
    public static func resolve(_ raw: String, base: URL, vault: URL?, byName: [String: URL]) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("!") { text.removeFirst() }
        if text.hasPrefix("[["), text.hasSuffix("]]") {
            text = String(text.dropFirst(2).dropLast(2))
            if let bar = text.firstIndex(of: "|") { text = String(text[..<bar]) }
        } else if text.hasPrefix("["), text.hasSuffix(")"), let open = text.range(of: "](") {
            text = String(text[open.upperBound..<text.index(before: text.endIndex)])
        }
        if text.hasPrefix("<"), text.hasSuffix(">") { text = String(text.dropFirst().dropLast()) }
        text = text.trimmingCharacters(in: .whitespaces)

        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return URL(string: text) ?? text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URL.init(string:))
        }
        if lower.hasPrefix("file://") { return URL(string: text) }

        let path = text.removingPercentEncoding ?? text
        if path.hasPrefix("~/"), let home = realHome {
            return home.appendingPathComponent(String(path.dropFirst(2)))
        }
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }

        // A bare name is also looked for in the base's own `.assets/`,
        // where pasted and imported images go.
        let candidates = [
            base.appendingPathComponent(path),
            base.appendingPathComponent(VaultLayout.assetsDirectory).appendingPathComponent(path),
            vault?.appendingPathComponent(path),
        ].compactMap { $0 }
        if let found = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) { return found }
        if let found = byName[(path as NSString).lastPathComponent.lowercased()] { return found }
        return candidates.first
    }

    /// The user's real home folder; in the sandbox `~` is the app container.
    private static var realHome: URL? {
        guard let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir else { return nil }
        return URL(fileURLWithPath: String(cString: dir))
    }

    /// Whether a value is a picture, by its file's extension; or a web link
    /// without one, whose key says so, as `cover`.
    static func isImage(_ raw: String, namedBy key: String) -> Bool {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let isWeb = text.hasPrefix("http://") || text.hasPrefix("https://")
        if isWeb, let url = URL(string: text) { text = url.path }
        text = label(for: text).components(separatedBy: "|")[0]
        return VaultLayout.imageExtensions.contains((text as NSString).pathExtension.lowercased())
            || isWeb && ["cover", "banner", "image", "picture", "poster", "thumbnail"].contains(key.lowercased())
    }

    /// A short label for a value: the web site, or the file name.
    public static func label(for raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespaces)
        if let url = URL(string: text), let host = url.host(), url.scheme?.hasPrefix("http") == true {
            return host.replacingOccurrences(of: "www.", with: "")
        }
        let cleaned = text.trimmingCharacters(in: CharacterSet(charactersIn: "![]()<>"))
        return (cleaned.removingPercentEncoding.map { $0 } ?? cleaned).components(separatedBy: "/").last ?? cleaned
    }
}
