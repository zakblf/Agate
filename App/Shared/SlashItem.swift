import Foundation

/// What the "/" menu offers: Notion's blocks, written as Markdown.
@MainActor
struct SlashItem: Identifiable {
    enum Action {
        case block(MarkdownFormat.Block)
        case codeBlock, diagram, divider, table, callout, noteLink, image
    }

    let id: String
    let title: String
    let detail: String
    let symbol: String
    /// Other words that find it, English and French.
    let keywords: [String]
    let action: Action

    static let all: [SlashItem] = [
        SlashItem(id: "text", block: .text, keywords: ["paragraph", "plain", "texte"]),
        SlashItem(id: "h1", block: .heading1, keywords: ["h1", "title", "titre"]),
        SlashItem(id: "h2", block: .heading2, keywords: ["h2", "subtitle", "titre", "sous-titre"]),
        SlashItem(id: "h3", block: .heading3, keywords: ["h3", "titre"]),
        SlashItem(id: "bullet", block: .bullet, keywords: ["ul", "bullet", "list", "liste", "puce"]),
        SlashItem(id: "numbered", block: .numbered, keywords: ["ol", "number", "list", "liste", "numéro"]),
        SlashItem(id: "todo", block: .task, keywords: ["task", "todo", "check", "checkbox", "tâche", "case", "liste"]),
        SlashItem(id: "quote", block: .quote, keywords: ["blockquote", "citation"]),
        SlashItem(id: "callout", title: String(localized: "Callout"), detail: "> [!note]", symbol: "info.circle",
                  keywords: ["note", "info", "tip", "warning", "encadré"], action: .callout),
        SlashItem(id: "code", title: String(localized: "Code Block"), detail: "```", symbol: "chevron.left.forwardslash.chevron.right",
                  keywords: ["code", "snippet", "pre"], action: .codeBlock),
        SlashItem(id: "diagram", title: String(localized: "Diagram"), detail: "mermaid", symbol: "point.3.connected.trianglepath.dotted",
                  keywords: ["mermaid", "flowchart", "chart", "graph", "schéma", "diagramme", "organigramme"], action: .diagram),
        SlashItem(id: "divider", title: String(localized: "Divider"), detail: "---", symbol: "minus",
                  keywords: ["hr", "line", "rule", "separator", "séparateur", "ligne"], action: .divider),
        SlashItem(id: "table", title: String(localized: "Table"), detail: "| |", symbol: "tablecells",
                  keywords: ["grid", "tableau"], action: .table),
        SlashItem(id: "link", title: String(localized: "Link to Note"), detail: "[[ ]]", symbol: "link",
                  keywords: ["wiki", "note", "page", "lien"], action: .noteLink),
        SlashItem(id: "image", title: String(localized: "Image"), detail: String(localized: "From a file"), symbol: "photo",
                  keywords: ["picture", "photo", "file", "fichier"], action: .image),
    ]

    private init(id: String, title: String, detail: String, symbol: String, keywords: [String], action: Action) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.keywords = keywords
        self.action = action
    }

    private init(id: String, block: MarkdownFormat.Block, keywords: [String]) {
        self.init(id: id, title: block.title, detail: block.prefix(number: 1).trimmingCharacters(in: .whitespaces), symbol: block.symbol,
                  keywords: keywords, action: .block(block))
    }

    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let query = query.lowercased()
        return title.lowercased().contains(query)
            || keywords.contains { $0.hasPrefix(query) }
    }
}

extension MarkdownFormat {
    /// Makes the block of a "/" menu item on the caret's line; an image is
    /// left to the caller, which picks the file.
    static func perform(_ action: SlashItem.Action, in textView: MarkdownTextHost) {
        let location = textView.markdownSelection.location
        switch action {
        case .block(let block):
            if self.block(at: location, in: textView.markdownText) != block || block == .text {
                set(block, in: textView)
            }
        case .codeBlock: codeBlock(in: textView)
        case .diagram: diagram(in: textView)
        case .divider: divider(in: textView)
        case .table: table(in: textView)
        case .callout:
            if self.block(at: location, in: textView.markdownText) != .quote { set(.quote, in: textView) }
            let caret = textView.markdownSelection.location, kind = "[!note] "
            replace([(NSRange(location: caret, length: 0), kind)], in: textView,
                    select: NSRange(location: caret + (kind as NSString).length, length: 0))
        case .noteLink:
            replace([(NSRange(location: location, length: 0), "[[")], in: textView,
                    select: NSRange(location: location + 2, length: 0))
        case .image:
            break
        }
    }
}
