import Foundation

/// Where a URL field's value leads when it is clicked in a view.
public enum PropertyLink {
    /// The web or mail address a value stands for: as typed when it has
    /// a scheme Agate opens, or a bare address such as "apple.com" on
    /// https. Nil for anything else, which stays plain text.
    public static func url(for text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() {
            return ["http", "https", "mailto"].contains(scheme) && (scheme == "mailto" || url.host() != nil) ? url : nil
        }
        // A bare address: a host with a dot, then perhaps a path.
        let host = trimmed.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        guard host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."),
              let url = URL(string: "https://" + trimmed), url.host() != nil
        else { return nil }
        return url
    }

    /// The sign of what opens an address.
    public static let symbol = "arrow.up.right"

    /// What a view shows of the value: the site's name, without "www.",
    /// the mail address, or the text.
    public static func label(for text: String) -> String {
        guard let url = url(for: text) else { return text }
        guard let host = url.host() else {
            return String(url.absoluteString.dropFirst("mailto:".count))
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
