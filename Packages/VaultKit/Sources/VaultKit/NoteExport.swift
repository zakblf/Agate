import Foundation

/// A note made into a file to keep or send outside the vault: Markdown as
/// it is written, or a web page that holds everything it shows, its images
/// included, which the apps also print to PDF. A locked note is exported
/// in clear: the user asked for it, its key unlocked.
public enum NoteExport {
    public enum Format: String, CaseIterable, Sendable, Identifiable {
        case pdf, html, markdown
        public var id: Self { self }
        public var fileExtension: String {
            switch self {
            case .pdf: "pdf"
            case .html: "html"
            case .markdown: "md"
            }
        }
        public var title: String {
            switch self {
            case .pdf: "PDF"
            case .html: "HTML"
            case .markdown: "Markdown"
            }
        }
    }

    /// The note as Markdown, properties first, as it is on disk in clear.
    public static func markdown(_ note: Note) -> String {
        (try? NoteCodec.encode(note)) ?? note.body
    }

    /// A whole web page: the title, the properties, then the text. Images
    /// are put inside it, so the page stands on its own; `image` finds the
    /// file an image's source names.
    public static func html(_ note: Note, title: String, image: @escaping (String) -> URL? = { _ in nil }) -> String {
        var html = """
        <!doctype html>
        <html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escape(title))</title>
        <style>\(css)</style>
        </head><body><article>
        <h1 class="title">\(escape(title))</h1>

        """
        let properties = note.frontmatter.properties
            .filter { $0.key != BannerPosition.key && !($0.value.textValue ?? "").isEmpty }
        if !properties.isEmpty {
            html += "<table class=\"properties\">"
            for property in properties {
                html += "<tr><th>\(escape(property.key))</th><td>\(escape(property.value.textValue ?? ""))</td></tr>"
            }
            html += "</table>\n"
        }
        html += MarkdownHTML(image: image).render(note.body)
        html += "</article></body></html>\n"
        return html
    }

    static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(character)
            }
        }
        return out
    }

    static let css = """
    body{font:16px/1.55 -apple-system,BlinkMacSystemFont,"Helvetica Neue",sans-serif;color:#1d1d1f;margin:0;padding:32px}
    article{max-width:720px;margin:0 auto}
    h1.title{font-size:2em;margin:0 0 .6em}
    h1,h2,h3,h4,h5,h6{line-height:1.25;margin:1.4em 0 .5em}
    p{margin:.6em 0}
    a{color:#0a66d8}
    code{font:.9em ui-monospace,Menlo,monospace;background:#f2f2f4;border-radius:4px;padding:1px 4px}
    pre{background:#f2f2f4;border-radius:8px;padding:12px;overflow:auto}
    pre code{background:none;padding:0}
    blockquote{margin:.8em 0;padding:.2em 1em;border-left:3px solid #d0d0d6;color:#55555c}
    .callout{margin:.8em 0;padding:.6em 1em;border-radius:8px;background:#eef3fb;border-left:3px solid #0a66d8}
    .callout-title{font-weight:600;margin-bottom:.3em}
    table{border-collapse:collapse;margin:.8em 0}
    .table{overflow-x:auto;margin:.8em 0}
    .table table{margin:0}
    th,td{border:1px solid #d9d9de;padding:4px 10px;text-align:left;vertical-align:top;overflow-wrap:break-word}
    th{background:#f6f6f8;font-weight:600}
    table.properties{font-size:.9em;color:#55555c}
    table.properties th{font-weight:500;background:none}
    li{margin:.2em 0}
    img{max-width:100%;height:auto;border-radius:6px}
    ul.tasks{list-style:none;padding-left:1.2em}
    ul.tasks input{margin-right:.4em}
    mark{background:#fff3a3}
    .wikilink{color:#0a66d8}
    .tag{color:#0a66d8}
    hr{border:0;border-top:1px solid #d9d9de;margin:1.6em 0}
    @media print{
    body{padding:0;font-size:11pt;-webkit-print-color-adjust:exact;print-color-adjust:exact}
    article{max-width:none}
    pre{white-space:pre-wrap;overflow-wrap:anywhere}
    h1,h2,h3,h4,h5,h6{break-after:avoid}
    pre,blockquote,.callout,.table,table.properties,tr,img{break-inside:avoid;page-break-inside:avoid}
    thead{display:table-header-group}
    .table table{font-size:.88em}
    th,td{padding:3px 7px}
    }
    """
}

/// Markdown to HTML, for the notes Agate writes and Obsidian's: headings,
/// paragraphs with their line breaks, lists and tasks, quotes and callouts,
/// code, math as text, tables, rules, images, links and `[[links]]`.
struct MarkdownHTML {
    var image: (String) -> URL?

    func render(_ markdown: String) -> String {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var html = ""
        var paragraph: [String] = []
        var index = 0

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            html += "<p>" + paragraph.map(inline).joined(separator: "<br>\n") + "</p>\n"
            paragraph = []
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Fenced code, and math blocks shown as written.
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") || trimmed == "$$" {
                flushParagraph()
                let fence = trimmed == "$$" ? "$$" : String(trimmed.prefix(3))
                var code: [String] = []
                index += 1
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                    code.append(lines[index])
                    index += 1
                }
                index += 1
                html += "<pre><code>" + NoteExport.escape(code.joined(separator: "\n")) + "</code></pre>\n"
                continue
            }
            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }
            if let heading = Self.heading(trimmed) {
                flushParagraph()
                html += "<h\(heading.level)>\(inline(heading.text))</h\(heading.level)>\n"
                index += 1
                continue
            }
            if Self.isRule(trimmed) {
                flushParagraph()
                html += "<hr>\n"
                index += 1
                continue
            }
            if trimmed.hasPrefix("|"), index + 1 < lines.count, Self.isTableSeparator(lines[index + 1]) {
                flushParagraph()
                var rows: [String] = [line]
                index += 2
                while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    rows.append(lines[index])
                    index += 1
                }
                html += table(rows)
                continue
            }
            if trimmed.hasPrefix(">") {
                flushParagraph()
                var quoted: [String] = []
                while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    var inner = Substring(lines[index].trimmingCharacters(in: .whitespaces).dropFirst())
                    if inner.hasPrefix(" ") { inner = inner.dropFirst() }
                    quoted.append(String(inner))
                    index += 1
                }
                html += quote(quoted)
                continue
            }
            if Self.listItem(line) != nil {
                flushParagraph()
                var items: [ListItem] = []
                while index < lines.count {
                    let next = lines[index]
                    if let item = Self.listItem(next) {
                        items.append(item)
                    } else if Self.continues(next), !items.isEmpty {
                        // A line under an item, indented or not, goes on it.
                        items[items.count - 1].lines.append(next.trimmingCharacters(in: .whitespaces))
                    } else {
                        break
                    }
                    index += 1
                }
                html += list(items)
                continue
            }
            paragraph.append(trimmed)
            index += 1
        }
        flushParagraph()
        return html
    }

    // MARK: Blocks

    static func heading(_ line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard rest.isEmpty || rest.hasPrefix(" ") else { return nil }
        return (hashes, rest.trimmingCharacters(in: .whitespaces))
    }

    static func isRule(_ line: String) -> Bool {
        let compact = line.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
        return compact.allSatisfy { $0 == first }
    }

    static func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-") else { return false }
        return trimmed.allSatisfy { "|-: ".contains($0) }
    }

    static func cells(_ row: String) -> [String] {
        var row = row.trimmingCharacters(in: .whitespaces)
        if row.hasPrefix("|") { row.removeFirst() }
        if row.hasSuffix("|"), !row.hasSuffix("\\|") { row.removeLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in row {
            if escaped {
                current.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    func table(_ rows: [String]) -> String {
        var html = "<div class=\"table\"><table>\n<thead><tr>"
        for cell in Self.cells(rows[0]) { html += "<th>\(inline(cell))</th>" }
        html += "</tr></thead>\n<tbody>\n"
        for row in rows.dropFirst() {
            html += "<tr>" + Self.cells(row).map { "<td>\(inline($0))</td>" }.joined() + "</tr>\n"
        }
        return html + "</tbody></table></div>\n"
    }

    func quote(_ lines: [String]) -> String {
        // Obsidian's callout: "> [!note] Title".
        if let first = lines.first, first.hasPrefix("[!"), let end = first.firstIndex(of: "]") {
            let kind = first[first.index(first.startIndex, offsetBy: 2)..<end]
            var title = first[first.index(after: end)...].trimmingCharacters(in: .whitespaces)
            if title.hasPrefix("-") || title.hasPrefix("+") { title = String(title.dropFirst()).trimmingCharacters(in: .whitespaces) }
            if title.isEmpty { title = kind.prefix(1).uppercased() + kind.dropFirst() }
            return "<div class=\"callout\"><div class=\"callout-title\">\(inline(title))</div>"
                + render(lines.dropFirst().joined(separator: "\n")) + "</div>\n"
        }
        return "<blockquote>" + render(lines.joined(separator: "\n")) + "</blockquote>\n"
    }

    struct ListItem {
        var indent: Int
        var ordered: Bool
        var start: Int?
        var task: Bool?
        var lines: [String]
    }

    /// Whether a line under a list item is more of its text: not blank, and
    /// not a block of its own unless indented under it.
    static func continues(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("```"), !trimmed.hasPrefix("~~~"), trimmed != "$$" else { return false }
        if line.first == "\t" || line.hasPrefix("  ") { return true }
        return heading(trimmed) == nil && !isRule(trimmed) && !trimmed.hasPrefix(">") && !trimmed.hasPrefix("|")
    }

    static func listItem(_ line: String) -> ListItem? {
        let indent = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        var rest = Substring(line.drop { $0 == " " || $0 == "\t" })
        var ordered = false
        var start: Int?
        if let marker = rest.first, "-*+".contains(marker), rest.dropFirst().hasPrefix(" ") {
            rest = rest.dropFirst(2)
        } else {
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            guard !digits.isEmpty, digits.count < 10 else { return nil }
            let after = rest.dropFirst(digits.count)
            guard let mark = after.first, mark == "." || mark == ")", after.dropFirst().hasPrefix(" ") else { return nil }
            rest = after.dropFirst(2)
            ordered = true
            start = Int(digits)
        }
        var task: Bool?
        if rest.hasPrefix("[ ] ") || rest == "[ ]" {
            task = false
            rest = rest.dropFirst(3)
        } else if rest.lowercased().hasPrefix("[x] ") || rest.lowercased() == "[x]" {
            task = true
            rest = rest.dropFirst(3)
        }
        return ListItem(indent: indent, ordered: ordered, start: start, task: task, lines: [rest.trimmingCharacters(in: .whitespaces)])
    }

    /// Nested lists by indentation. A numbered list starts at its first
    /// number, so one a block cut in two goes on counting.
    func list(_ items: [ListItem]) -> String {
        var html = ""
        var open: [(indent: Int, tag: String)] = []
        for item in items {
            while let last = open.last, item.indent < last.indent {
                html += "</li></\(last.tag)>\n"
                open.removeLast()
            }
            let tag = item.ordered ? "ol" : "ul"
            if let last = open.last, item.indent == last.indent {
                html += "</li>\n"
            } else {
                let tasks = item.task != nil ? " class=\"tasks\"" : ""
                let start = item.start.flatMap { $0 == 1 ? nil : " start=\"\($0)\"" } ?? ""
                html += "<\(tag)\(tasks)\(start)>\n"
                open.append((item.indent, tag))
            }
            html += "<li>"
            if let done = item.task {
                html += "<input type=\"checkbox\" disabled\(done ? " checked" : "")>"
            }
            html += item.lines.map(inline).joined(separator: "<br>\n")
        }
        while let last = open.popLast() {
            html += "</li></\(last.tag)>\n"
        }
        return html
    }

    // MARK: Inline

    private static let codeSpan = try! NSRegularExpression(pattern: "`([^`\\n]+)`")
    private static let escaped = try! NSRegularExpression(pattern: "\\\\([!-/:-@\\[-`{-~])")
    private static let embed = try! NSRegularExpression(pattern: "!\\[\\[([^\\]\\n]+)\\]\\]")
    private static let image = try! NSRegularExpression(pattern: "!\\[([^\\]\\n]*)\\]\\(([^)\\n]+)\\)")
    private static let link = try! NSRegularExpression(pattern: "\\[([^\\]\\n]+)\\]\\(([^)\\n]+)\\)")
    private static let wikiLink = try! NSRegularExpression(pattern: "\\[\\[([^\\]\\n]+)\\]\\]")
    private static let bold = try! NSRegularExpression(pattern: "(\\*\\*|__)(?=\\S)(.+?)(?<=\\S)\\1")
    private static let italic = try! NSRegularExpression(pattern: "(?<![\\w*])([*_])(?=\\S)(.+?)(?<=\\S)\\1(?![\\w*])")
    private static let strike = try! NSRegularExpression(pattern: "~~(?=\\S)(.+?)(?<=\\S)~~")
    private static let highlight = try! NSRegularExpression(pattern: "==(?=\\S)(.+?)(?<=\\S)==")
    private static let tag = try! NSRegularExpression(pattern: "(?<![\\w&#/])#([\\p{L}\\p{N}_/-]*\\p{L}[\\p{L}\\p{N}_/-]*)")

    func inline(_ text: String) -> String {
        var pieces: [String] = []
        func keep(_ html: String) -> String {
            pieces.append(html)
            return "\u{E000}\(pieces.count - 1)\u{E001}"
        }
        var text = text
        text = Self.replace(Self.codeSpan, in: text) { keep("<code>\(NoteExport.escape($0[1]))</code>") }
        // "\[" is a "[" that starts nothing.
        text = Self.replace(Self.escaped, in: text) { keep(NoteExport.escape($0[1])) }
        text = Self.replace(Self.embed, in: text) { groups in
            let parts = groups[1].split(separator: "|", maxSplits: 1).map(String.init)
            return keep(imageTag(source: parts[0], alt: parts[0], width: parts.count > 1 ? Int(parts[1]) : nil))
        }
        text = Self.replace(Self.image, in: text) { groups in
            let parts = groups[1].split(separator: "|", maxSplits: 1).map(String.init)
            let alt = parts.first ?? ""
            let width = parts.count > 1 ? Int(parts[1]) : nil
            var source = groups[2].trimmingCharacters(in: .whitespaces)
            if source.hasPrefix("<"), source.hasSuffix(">") { source = String(source.dropFirst().dropLast()) }
            return keep(imageTag(source: source, alt: alt, width: width))
        }
        text = Self.replace(Self.wikiLink, in: text) { groups in
            let parts = groups[1].split(separator: "|", maxSplits: 1).map(String.init)
            let shown = parts.count > 1 ? parts[1] : parts[0]
            return keep("<span class=\"wikilink\">\(NoteExport.escape(shown))</span>")
        }
        text = Self.replace(Self.link, in: text) { groups in
            let url = groups[2].trimmingCharacters(in: .whitespaces)
            guard let scheme = URL(string: url)?.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else {
                return keep(NoteExport.escape(groups[1]))
            }
            return keep("<a href=\"\(NoteExport.escape(url))\">\(NoteExport.escape(groups[1]))</a>")
        }
        var html = NoteExport.escape(text)
        html = Self.replace(Self.bold, in: html) { "<strong>\($0[2])</strong>" }
        html = Self.replace(Self.italic, in: html) { "<em>\($0[2])</em>" }
        html = Self.replace(Self.strike, in: html) { "<del>\($0[1])</del>" }
        html = Self.replace(Self.highlight, in: html) { "<mark>\($0[1])</mark>" }
        html = Self.replace(Self.tag, in: html) { "<span class=\"tag\">#\($0[1])</span>" }
        // Back from the end, so a piece that holds another is put back first.
        for (index, piece) in pieces.enumerated().reversed() {
            html = html.replacingOccurrences(of: "\u{E000}\(index)\u{E001}", with: piece)
        }
        return html
    }

    /// An image put inside the page as data, so the page stands alone. One
    /// that can't be found keeps its name.
    func imageTag(source: String, alt: String, width: Int?) -> String {
        let size = width.map { " width=\"\($0)\"" } ?? ""
        let altText = NoteExport.escape(alt)
        if let url = image(source.removingPercentEncoding ?? source) {
            if !url.isFileURL {
                return "<img src=\"\(NoteExport.escape(url.absoluteString))\" alt=\"\(altText)\"\(size)>"
            }
            if let data = try? Data(contentsOf: url) {
                let type = Self.mimeType(url.pathExtension.lowercased())
                return "<img src=\"data:\(type);base64,\(data.base64EncodedString())\" alt=\"\(altText)\"\(size)>"
            }
        }
        return "<em>[\(altText)]</em>"
    }

    static func mimeType(_ ext: String) -> String {
        switch ext {
        case "jpg", "jpeg": "image/jpeg"
        case "png": "image/png"
        case "gif": "image/gif"
        case "webp": "image/webp"
        case "heic": "image/heic"
        case "tiff": "image/tiff"
        case "svg": "image/svg+xml"
        default: "application/octet-stream"
        }
    }

    /// Replaces each match by what `make` returns from its groups.
    static func replace(_ regex: NSRegularExpression, in text: String, _ make: ([String]) -> String) -> String {
        let ns = text as NSString
        var result = ""
        var last = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            let groups = (0..<match.numberOfRanges).map { index -> String in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : ns.substring(with: range)
            }
            result += make(groups)
            last = match.range.location + match.range.length
        }
        result += ns.substring(from: last)
        return result
    }
}
