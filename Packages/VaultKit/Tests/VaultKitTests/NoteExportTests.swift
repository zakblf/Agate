import Foundation
import Testing
@testable import VaultKit

@Suite struct NoteExportTests {
    let html = MarkdownHTML(image: { _ in nil })

    @Test func headingsParagraphsAndLineBreaks() {
        let out = html.render("# Dune\nFirst line\nsecond line\n\nNext")
        #expect(out.contains("<h1>Dune</h1>"))
        #expect(out.contains("<p>First line<br>\nsecond line</p>"))
        #expect(out.contains("<p>Next</p>"))
    }

    @Test func inlineStylesAndEscaping() {
        let out = html.inline("**bold** *it* ~~gone~~ ==mark== `<code>` 1 < 2 #tag [[Note|Shown]] [site](https://a.b) [bad](javascript:x)")
        #expect(out.contains("<strong>bold</strong>"))
        #expect(out.contains("<em>it</em>"))
        #expect(out.contains("<del>gone</del>"))
        #expect(out.contains("<mark>mark</mark>"))
        #expect(out.contains("<code>&lt;code&gt;</code>"))
        #expect(out.contains("1 &lt; 2"))
        #expect(out.contains("<span class=\"tag\">#tag</span>"))
        #expect(out.contains("<span class=\"wikilink\">Shown</span>"))
        #expect(out.contains("<a href=\"https://a.b\">site</a>"))
        #expect(!out.contains("javascript"))
    }

    @Test func listsTasksAndNesting() {
        let out = html.render("- one\n  - inner\n- [x] done\n\n1. first\n2. second")
        #expect(out.contains("<ul>"))
        #expect(out.contains("<li>inner"))
        #expect(out.contains("checked"))
        #expect(out.contains("<ol>"))
        #expect(out.components(separatedBy: "<li>").count - 1 == 5)
    }

    @Test func linesUnderAnItemStayInIt() {
        let out = html.render("1. Run this:  \n\t`sudo a`\n2. Then\nmore\n\n3. Last\n\n# After")
        #expect(out.contains("<li>Run this:<br>\n<code>sudo a</code>"))
        #expect(out.contains("<li>Then<br>\nmore"))
        #expect(out.contains("<ol start=\"3\">"))
        #expect(out.contains("<h1>After</h1>"))
    }

    @Test func backslashEscapesShowTheCharacter() {
        let out = html.inline("under \\[Resolve\\] **dns**\\-001 `a\\b`")
        #expect(out.contains("under [Resolve]"))
        #expect(out.contains("<strong>dns</strong>-001"))
        #expect(out.contains("<code>a\\b</code>"))
    }

    @Test func codeTablesQuotesAndCallouts() {
        let out = html.render("```swift\nlet a = 1 < 2\n```\n| A | B |\n|---|---|\n| 1 | 2 |\n\n> quoted\n\n> [!tip] Look\n> inside")
        #expect(out.contains("<pre><code>let a = 1 &lt; 2</code></pre>"))
        #expect(out.contains("<th>A</th>"))
        #expect(out.contains("<td>2</td>"))
        #expect(out.contains("<blockquote><p>quoted</p>"))
        #expect(out.contains("<div class=\"callout\"><div class=\"callout-title\">Look</div><p>inside</p>"))
    }

    @Test func imagesAreEmbedded() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appendingPathComponent("a.png")
        try Data([1, 2, 3]).write(to: file)
        let embedding = MarkdownHTML(image: { $0 == "a.png" ? file : nil })
        #expect(embedding.inline("![[a.png|200]]").contains("src=\"data:image/png;base64,AQID\" alt=\"a.png\" width=\"200\""))
        // Any other file a note names stays out of the page.
        let key = folder.url.appendingPathComponent("id_rsa")
        try Data([1, 2, 3]).write(to: key)
        #expect(MarkdownHTML(image: { _ in key }).inline("![](~/.ssh/id_rsa)") == "<em>[]</em>")
        #expect(embedding.inline("![x](missing.png)") == "<em>[x]</em>")
    }

    @Test func aWholePageHasTitleAndProperties() {
        var note = NoteCodec.decode("---\nstatus: Done\n---\nBody")
        note.body = "Body"
        let page = NoteExport.html(note, title: "A & B")
        #expect(page.contains("<title>A &amp; B</title>"))
        #expect(page.contains("<th>status</th><td>Done</td>"))
        #expect(page.contains("<p>Body</p>"))
    }
}
