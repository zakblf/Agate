import Foundation

// What fills a base's fields from a web page, before the person changes
// anything: the share sheet on iPhone, as the popup of Save to Agate does
// in a browser (`src/fill.ts` in that repository, with the same cases).

/// What is read from a page: by the page's own script in Safari, from its
/// HTML downloaded elsewhere. Empty strings for what the page does not give.
public struct WebPage: Sendable, Hashable, Codable {
    public var url: String
    public var title: String
    public var description: String
    public var author: String
    public var site: String
    /// As the page writes it; a date field takes its day.
    public var published: String
    /// The page's main image.
    public var image: String
    /// Other images worth offering as a cover, the main one first.
    public var images: [String]
    /// The article, in Markdown.
    public var content: String
    /// What was selected, in Markdown; empty when nothing was.
    public var selection: String

    public init(
        url: String, title: String = "", description: String = "", author: String = "", site: String = "",
        published: String = "", image: String = "", images: [String] = [], content: String = "", selection: String = ""
    ) {
        self.url = url
        self.title = title
        self.description = description
        self.author = author
        self.site = site
        self.published = published
        self.image = image
        self.images = images
        self.content = content
        self.selection = selection
    }

    /// The note's text: the selection when there is one, else the article.
    public var text: String { selection.isEmpty ? content : selection }
}

public enum WebFill {
    /// What a field takes: a part of the page, the template's value, or
    /// nothing until the person types one.
    public enum Source: String, Sendable, Hashable {
        case title, url, description, author, site, published, image, template, ask
    }

    /// Names that say which part of the page a field wants, by type, tried
    /// in order. Matched on whole words, without case or accents.
    private static let names: [(words: [String], types: Set<FieldType>, source: Source)] = [
        (["auteur", "autrice", "author", "ecrit par", "par", "by", "writer"], [.text], .author),
        (["description", "resume", "summary", "extrait", "excerpt", "chapeau"], [.text], .description),
        (["site", "media", "publication", "journal", "source"], [.text], .site),
        (["titre", "title"], [.text], .title),
        (["publie", "publiee", "publication", "published", "parution", "paru", "date"], [.date], .published),
        (["url", "lien", "link", "adresse", "source", "page", "web"], [.url], .url),
        (["couverture", "cover", "image", "vignette", "thumbnail", "illustration", "photo"], [.image, .url], .image),
    ]

    /// What a field takes: its name first (Auteur, Source, Publié…), then
    /// its type: the first web address field takes the page's address, the
    /// first image field its main image. Choices, numbers, stars and boxes
    /// keep the template's value. Anything else stays empty.
    public static func source(for field: FieldDefinition, in fields: [FieldDefinition]) -> Source {
        let words = " " + plainWords(field.name).joined(separator: " ") + " "
        for rule in names where rule.types.contains(field.type) {
            if rule.words.contains(where: { words.contains(" \($0) ") }) { return rule.source }
        }
        let first = fields.first { $0.type == field.type }
        if field.type == .url, first?.id == field.id { return .url }
        if field.type == .image, first?.id == field.id { return .image }
        switch field.type {
        case .select, .multiSelect, .checkbox, .rating, .number: return .template
        default: return .ask
        }
    }

    /// The value a field starts with, in the shape it keeps; nil for none.
    /// `template` holds the values of the template the note starts from.
    public static func value(
        for field: FieldDefinition, in fields: [FieldDefinition], page: WebPage, template: Frontmatter
    ) -> PropertyValue? {
        let text: String
        switch source(for: field, in: fields) {
        case .ask: return nil
        case .template:
            guard let value = template[field.id].flatMap(WebValue.init) else { return nil }
            return WebSaveImporter.value(value, for: field)
        case .title: text = page.title
        case .url: text = page.url
        case .description: text = page.description
        case .author: text = page.author
        case .site: text = page.site
        case .image: text = page.image
        case .published:
            guard field.type == .date else { text = page.published; break }
            return day(page.published).map(PropertyValue.text)
        }
        return WebSaveImporter.value(.string(text), for: field)
    }

    /// Every field's starting value, by id, for those that have one.
    public static func values(for fields: [FieldDefinition], page: WebPage, template: Frontmatter) -> [String: PropertyValue] {
        var values: [String: PropertyValue] = [:]
        for field in fields where field.type != .link {
            if let value = value(for: field, in: fields, page: page, template: template) { values[field.id] = value }
        }
        return values
    }

    /// `2025-03-02` from a date as pages write it; nil when it can't be
    /// read. A day written first is taken as it is, whatever the time zone.
    public static func day(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let head = Array(trimmed.utf8.prefix(10))
        let isDigit = { (b: UInt8) in b >= 48 && b <= 57 }
        if head.count == 10, head[4] == 45, head[7] == 45,
           [0, 1, 2, 3, 5, 6, 8, 9].allSatisfy({ isDigit(head[$0]) }) {
            let prefix = String(trimmed.prefix(10))
            return DateParsing.parse(prefix) != nil ? prefix : nil
        }
        return DateParsing.parse(trimmed).map(DateParsing.dayString)
    }

    /// A name's words, lowercase, without accents.
    private static func plainWords(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }
}

// MARK: Saving

extension WebFill {
    /// Writes the note the sheet shows: its title, the values as they are
    /// now, the page's text if kept, from the template picked; nil for the
    /// base's default.
    public static func save(
        title: String, values: [String: PropertyValue], content: String?, page: WebPage, templateID: String?,
        inBase base: URL, store: VaultStore
    ) throws -> WebSaveResult {
        let request = request(title: title, values: values, content: content, page: page, templateID: templateID, base: base, store: store)
        return try WebSaveImporter.save(request, inBase: base, store: store)
    }

    /// The same in a locked base, sealed with its key from the start.
    public static func save(
        title: String, values: [String: PropertyValue], content: String?, page: WebPage, templateID: String?,
        inLockedBase base: URL, key: VaultKey, store: VaultStore
    ) throws -> WebSaveResult {
        let request = request(title: title, values: values, content: content, page: page, templateID: templateID, base: base, store: store)
        return try WebSaveImporter.save(request, inLockedBase: base, key: key, store: store)
    }

    /// Takes back a note just saved: the sheet's Undo, or Edit, which
    /// writes it again once changed.
    public static func remove(_ result: WebSaveResult) throws {
        try FileIO.remove(result.url)
    }

    private static func request(
        title: String, values: [String: PropertyValue], content: String?, page: WebPage, templateID: String?,
        base: URL, store: VaultStore
    ) -> WebSaveRequest {
        WebSaveRequest(
            key: "", vault: "", base: WebSaveImporter.path(ofBase: base, in: store), template: templateID, title: title,
            fields: values.compactMapValues { WebValue($0) }, content: content,
            page: WebSaveRequest.Page(url: page.url, title: page.title), open: false)
    }
}

// MARK: A page from its HTML

extension WebPage {
    /// What a page says about itself in its `<head>`, for a browser that
    /// shares its address alone: the page is downloaded and read here.
    /// No article: its text needs the page drawn.
    public init(html: String, url: String) {
        var meta: [String: String] = [:]
        for tag in Self.tags("meta", in: html) {
            let attributes = Self.attributes(of: tag)
            guard let name = (attributes["property"] ?? attributes["name"] ?? attributes["itemprop"])?.lowercased(),
                  let content = attributes["content"].map(Self.clean), !content.isEmpty,
                  meta[name] == nil
            else { continue }
            meta[name] = content
        }
        func first(_ names: String...) -> String {
            names.lazy.compactMap { meta[$0] }.first ?? ""
        }
        let base = URL(string: url)
        func absolute(_ link: String) -> String {
            guard !link.isEmpty, let resolved = URL(string: link, relativeTo: base)?.absoluteURL,
                  ["http", "https"].contains(resolved.scheme?.lowercased() ?? "")
            else { return "" }
            return resolved.absoluteString
        }
        var image = absolute(first("og:image", "og:image:url", "og:image:secure_url", "twitter:image", "twitter:image:src", "image"))
        if image.isEmpty {
            for tag in Self.tags("link", in: html) {
                let attributes = Self.attributes(of: tag)
                if attributes["rel"]?.lowercased() == "image_src", let href = attributes["href"] {
                    image = absolute(Self.clean(href))
                    break
                }
            }
        }
        // An author given as a link to a profile says nothing.
        let author = ["author", "article:author", "twitter:creator", "parsely-author", "byl"]
            .compactMap { meta[$0] }.first { !$0.hasPrefix("http") }.map { $0.hasPrefix("By ") ? String($0.dropFirst(3)) : $0 } ?? ""
        self.init(
            url: url,
            title: first("og:title", "twitter:title").isEmpty ? Self.title(in: html) : first("og:title", "twitter:title"),
            description: first("og:description", "description", "twitter:description"),
            author: author,
            site: first("og:site_name", "application-name", "twitter:site").replacingOccurrences(of: "@", with: ""),
            published: first("article:published_time", "og:published_time", "datepublished", "date", "pubdate", "dc.date"),
            image: image,
            images: image.isEmpty ? [] : [image])
    }

    /// The `<title>`, its entities read.
    private static func title(in html: String) -> String {
        guard let open = html.range(of: "<title", options: .caseInsensitive),
              let end = html[open.upperBound...].range(of: ">"),
              let close = html[end.upperBound...].range(of: "</title>", options: .caseInsensitive)
        else { return "" }
        return clean(String(html[end.upperBound..<close.lowerBound]))
    }

    /// Each `<name …>` tag, from `<` to `>`, in the page's head: the body
    /// can be long and has none worth reading.
    private static func tags(_ name: String, in html: String) -> [Substring] {
        let head = html.range(of: "</head>", options: .caseInsensitive).map { html[..<$0.lowerBound] } ?? html[...]
        var found: [Substring] = []
        var rest = head
        while let start = rest.range(of: "<" + name, options: .caseInsensitive) {
            guard let end = rest[start.upperBound...].firstIndex(of: ">") else { break }
            let next = rest[start.upperBound...].first
            if next == nil || next!.isWhitespace || next == "/" { found.append(rest[start.upperBound..<end]) }
            rest = rest[rest.index(after: end)...]
        }
        return found
    }

    /// A tag's attributes, names in lowercase: `a="…"`, `a='…'` or `a=…`.
    private static func attributes(of tag: Substring) -> [String: String] {
        var attributes: [String: String] = [:]
        var i = tag.startIndex
        func skipSpaces() { while i < tag.endIndex, tag[i].isWhitespace || tag[i] == "/" { i = tag.index(after: i) } }
        while true {
            skipSpaces()
            guard i < tag.endIndex else { break }
            let nameStart = i
            while i < tag.endIndex, !tag[i].isWhitespace, tag[i] != "=", tag[i] != "/" { i = tag.index(after: i) }
            let name = tag[nameStart..<i].lowercased()
            while i < tag.endIndex, tag[i].isWhitespace { i = tag.index(after: i) }
            guard i < tag.endIndex, tag[i] == "=" else {
                if !name.isEmpty { attributes[name] = attributes[name] ?? "" }
                continue
            }
            i = tag.index(after: i)
            while i < tag.endIndex, tag[i].isWhitespace { i = tag.index(after: i) }
            var value = ""
            if i < tag.endIndex, tag[i] == "\"" || tag[i] == "'" {
                let quote = tag[i]
                i = tag.index(after: i)
                let valueStart = i
                while i < tag.endIndex, tag[i] != quote { i = tag.index(after: i) }
                value = String(tag[valueStart..<i])
                if i < tag.endIndex { i = tag.index(after: i) }
            } else {
                let valueStart = i
                while i < tag.endIndex, !tag[i].isWhitespace { i = tag.index(after: i) }
                value = String(tag[valueStart..<i])
            }
            if !name.isEmpty, attributes[name] == nil { attributes[name] = value }
        }
        return attributes
    }

    /// On one line, its spaces collapsed and its entities read: `&amp;`, `&#39;`, `&#x2019;`…
    static func clean(_ text: String) -> String {
        var out = ""
        var rest = text[...]
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            if let semi = after.prefix(10).firstIndex(of: ";"), let char = entity(String(after[..<semi])) {
                out.append(char)
                rest = after[after.index(after: semi)...]
            } else {
                out.append("&")
                rest = after
            }
        }
        out += rest
        // As a browser shows it: every run of spaces and lines is one space.
        return out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func entity(_ name: String) -> Character? {
        if name.hasPrefix("#") {
            let digits = name.dropFirst()
            let code = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            return code.flatMap { Unicode.Scalar($0) }.map { Character($0) }
        }
        let named: [String: Character] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "rsquo": "’", "lsquo": "‘",
            "rdquo": "”", "ldquo": "“", "ndash": "–", "mdash": "—", "hellip": "…", "laquo": "«", "raquo": "»",
        ]
        return named[name]
    }
}
