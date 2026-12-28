import Foundation
import UniformTypeIdentifiers
import VaultKit

/// What was shared, as the sheet reads it: Safari's page, read in Safari
/// by `Share.js`; another browser's address, whose page is downloaded;
/// or plain text.
@MainActor
enum SharedPage {
    /// What was shared: the page as Safari's script read it, or an address
    /// whose page is downloaded and read here, or plain text.
    static func read(_ providers: [NSItemProvider]) async -> WebPage {
        func attachment(_ type: UTType) -> NSItemProvider? {
            providers.first { $0.hasItemConformingToTypeIdentifier(type.identifier) }
        }
        if let provider = attachment(.propertyList),
           let page = await loadItem(provider, .propertyList, { item -> WebPage? in
               guard let results = (item as? NSDictionary)?[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: Any],
                     let url = results["url"] as? String
               else { return nil }
               return WebPage(script: results, url: url)
           }) {
            return page
        }
        if let provider = attachment(.url), let url = await loadItem(provider, .url, { $0 as? URL }) {
            return await download(url)
        }
        if let provider = attachment(.plainText), let text = await loadItem(provider, .plainText, { $0 as? String }) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: trimmed), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                return await download(url)
            }
            return WebPage(url: "", title: String(trimmed.prefix { !$0.isNewline }), content: trimmed)
        }
        return WebPage(url: "")
    }

    /// An attachment, turned into what the sheet keeps as the provider
    /// hands it over, on its own queue.
    private static func loadItem<T: Sendable>(
        _ provider: NSItemProvider, _ type: UTType, _ transform: @escaping @Sendable (NSSecureCoding?) -> T?
    ) async -> T? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { item, _ in
                continuation.resume(returning: transform(item))
            }
        }
    }

    /// A page from its address, as a browser that gives no more shares it:
    /// what its head says, read from its HTML. Only the address when it
    /// can't be downloaded in time, or asks for a login.
    nonisolated static func download(_ url: URL) async -> WebPage {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return WebPage(url: url.absoluteString) }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        guard let (bytes, answer) = try? await URLSession.shared.bytes(for: request),
              let response = answer as? HTTPURLResponse, (200..<300).contains(response.statusCode)
        else { return WebPage(url: url.absoluteString) }
        // The head is near the top: a long page is downloaded no further,
        // as iOS closes an extension that takes much memory.
        var head = Data()
        do {
            for try await byte in bytes {
                head.append(byte)
                if head.count == 512 * 1024 { break }
            }
        } catch {
            return WebPage(url: url.absoluteString)
        }
        bytes.task.cancel()
        guard let html = String(data: head, encoding: .utf8) ?? String(data: head, encoding: .isoLatin1) else {
            return WebPage(url: url.absoluteString)
        }
        // The address the page ended at, after its redirects.
        return WebPage(html: html, url: response.url?.absoluteString ?? url.absoluteString)
    }
}

extension WebPage {
    /// The page as Safari's script hands it (`Share.js`): strings, and
    /// the list of images.
    init(script results: [String: Any], url: String) {
        func text(_ key: String) -> String { (results[key] as? String) ?? "" }
        self.init(
            url: url, title: text("title"), description: text("description"), author: text("author"), site: text("site"),
            published: text("published"), image: text("image"), images: (results["images"] as? [String]) ?? [],
            content: text("content"), selection: text("selection"))
    }
}
