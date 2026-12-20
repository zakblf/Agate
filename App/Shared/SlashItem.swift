import Foundation

/// What the "/" menu offers: Notion's blocks, written as Markdown.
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
        SlashItem(id: "text", title: String(localized: "Text"), detail: "", symbol: "textformat",
                  keywords: ["paragraph", "plain", "texte"], action: .block(.text)),
        SlashItem(id: "h1", title: String(localized: "Heading 1"), detail: "#", symbol: "textformat.size.larger",
                  keywords: ["h1", "title", "titre"], action: .block(.heading1)),
        SlashItem(id: "h2", title: String(localized: "Heading 2"), detail: "##", symbol: "textformat.size",
                  keywords: ["h2", "subtitle", "titre", "sous-titre"], action: .block(.heading2)),
        SlashItem(id: "h3", title: String(localized: "Heading 3"), detail: "###", symbol: "textformat.size.smaller",
                  keywords: ["h3", "titre"], action: .block(.heading3)),
        SlashItem(id: "bullet", title: String(localized: "Bulleted List"), detail: "-", symbol: "list.bullet",
                  keywords: ["ul", "bullet", "list", "liste", "puce"], action: .block(.bullet)),
        SlashItem(id: "numbered", title: String(localized: "Numbered List"), detail: "1.", symbol: "list.number",
                  keywords: ["ol", "number", "list", "liste", "numéro"], action: .block(.numbered)),
        SlashItem(id: "todo", title: String(localized: "To-do List"), detail: "- [ ]", symbol: "checklist",
                  keywords: ["task", "todo", "check", "checkbox", "tâche", "case", "liste"], action: .block(.task)),
        SlashItem(id: "quote", title: String(localized: "Quote"), detail: ">", symbol: "text.quote",
                  keywords: ["blockquote", "citation"], action: .block(.quote)),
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

    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let query = query.lowercased()
        return title.lowercased().contains(query)
            || title.lowercased().split(separator: " ").contains { $0.hasPrefix(query) }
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
            set(.quote, in: textView)
            let caret = textView.markdownSelection.location
            replace([(NSRange(location: caret, length: 0), String(localized: "[!note] "))], in: textView,
                    select: NSRange(location: caret + 8, length: 0))
        case .noteLink:
            replace([(NSRange(location: location, length: 0), "[[")], in: textView,
                    select: NSRange(location: location + 2, length: 0))
        case .image:
            break
        }
    }
}
