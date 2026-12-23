import WebKit

/// A note's exported web page laid out by WebKit, as a browser shows it,
/// so its PDF looks like its HTML: tables, lists and spacing included.
/// Scripts are off, and nothing is loaded from the web unless Settings
/// lets notes show their web images; the page only needs to be drawn.
@MainActor
final class PrintablePage: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, Error>?

    /// A web view the size of an A4 page, its page loaded in full, its
    /// images included.
    static func load(_ html: String) async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.shouldPrintBackgrounds = true
        configuration.suppressesIncrementalRendering = true
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 595, height: 842), configuration: configuration)
        let page = PrintablePage()
        let offline = WebImageStore.isEnabled ? "" : """
            <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
            """
        webView.navigationDelegate = page
        try await withCheckedThrowingContinuation { continuation in
            page.continuation = continuation
            webView.loadHTMLString(offline + html, baseURL: nil)
        }
        webView.navigationDelegate = nil
        withExtendedLifetime(page) {}
        return webView
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(nil)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        finish(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        finish(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(CocoaError(.fileWriteUnknown))
    }

    private func finish(_ error: (any Error)?) {
        guard let continuation else { return }
        self.continuation = nil
        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }
}
