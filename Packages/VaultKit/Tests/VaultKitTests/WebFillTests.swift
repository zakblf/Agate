import Foundation
import Testing
@testable import VaultKit

/// The share sheet's first values, with the cases of Save to Agate's
/// `test/fill.test.ts`, so a browser and an iPhone fill a base alike.
@Suite struct WebFillTests {
    static let page = WebPage(
        url: "https://carnet.example/articles/corbeaux", title: "Pourquoi les corbeaux se souviennent",
        description: "Une expérience de dix ans.", author: "Léa Martin", site: "Carnet de terrain",
        published: "2025-03-02T08:30:00+01:00", image: "https://carnet.example/corbeau.jpg",
        images: ["https://carnet.example/corbeau.jpg"], content: "Texte")

    static let fields = [
        FieldDefinition(id: "source", name: "Source", type: .url),
        FieldDefinition(id: "lien2", name: "Autre lien", type: .url),
        FieldDefinition(id: "auteur", name: "Auteur", type: .text),
        FieldDefinition(id: "site", name: "Site", type: .text),
        FieldDefinition(id: "resume", name: "Résumé", type: .text),
        FieldDefinition(id: "notes", name: "Mes notes", type: .text),
        FieldDefinition(id: "couverture", name: "Couverture", type: .image),
        FieldDefinition(id: "publie", name: "Publié le", type: .date),
        FieldDefinition(id: "lu_le", name: "Lu le", type: .date),
        FieldDefinition(id: "statut", name: "Statut", type: .select, options: ["À lire", "Lu"]),
        FieldDefinition(id: "note", name: "Note", type: .rating, max: 5),
        FieldDefinition(id: "suite", name: "Suite", type: .link),
    ]

    static var template: Frontmatter {
        var frontmatter = Frontmatter()
        frontmatter["statut"] = .text("À lire")
        return frontmatter
    }

    @Test func fieldsTakeWhatTheirNameAndTypeSay() {
        let sources = Dictionary(uniqueKeysWithValues: Self.fields.map { ($0.id, WebFill.source(for: $0, in: Self.fields)) })
        #expect(sources == [
            "source": .url, "lien2": .url, "auteur": .author, "site": .site, "resume": .description, "notes": .ask,
            "couverture": .image, "publie": .published, "lu_le": .ask, "statut": .template, "note": .template, "suite": .ask,
        ])
    }

    @Test func theFirstWebAddressFieldTakesThePagesAddressWhateverItsName() {
        let only = [FieldDefinition(id: "x", name: "Référence", type: .url), FieldDefinition(id: "y", name: "Référence 2", type: .url)]
        #expect(WebFill.source(for: only[0], in: only) == .url)
        #expect(WebFill.source(for: only[1], in: only) == .ask)
    }

    @Test func theValuesAPageGivesItsFields() {
        let values = WebFill.values(for: Self.fields, page: Self.page, template: Self.template)
        #expect(values["source"] == .text(Self.page.url))
        #expect(values["auteur"] == .text("Léa Martin"))
        #expect(values["couverture"] == .text(Self.page.image))
        #expect(values["publie"] == .text("2025-03-02"))
        #expect(values["statut"] == .text("À lire"))
        #expect(values["note"] == nil)
        #expect(values["notes"] == nil)
        #expect(values["suite"] == nil)
    }

    @Test func aPageWithLittleLeavesTheRestEmpty() {
        // What Arc gives: the address alone.
        let values = WebFill.values(for: Self.fields, page: WebPage(url: "https://x.com/a/status/1"), template: Frontmatter())
        #expect(values == ["source": .text("https://x.com/a/status/1"), "lien2": .text("https://x.com/a/status/1")])
    }

    @Test func datesAsPagesWriteThemBecomeADay() {
        #expect(WebFill.day("2025-03-02T08:30:00+01:00") == "2025-03-02")
        #expect(WebFill.day("2025-03-02") == "2025-03-02")
        #expect(WebFill.day("") == nil)
        #expect(WebFill.day("bientôt") == nil)
        #expect(WebFill.day("2025-02-31") == nil)
    }

    @Test func theSelectionWinsOverTheArticle() {
        var page = Self.page
        #expect(page.text == "Texte")
        page.selection = "Passage"
        #expect(page.text == "Passage")
    }

    // MARK: Saving

    @Test func theSheetSavesWhatItShows() throws {
        let folder = try TemporaryFolder()
        let (store, base) = try WebSaveTests.readingVault(in: folder)
        let config = try store.baseConfig(at: base)
        var values = WebFill.values(for: config.fields, page: Self.page, template: NoteTemplate.defaults(of: config.template))
        values["note"] = .number(4)
        let result = try WebFill.save(
            title: "Corbeaux", values: values, content: Self.page.text, page: Self.page, templateID: nil, inBase: base, store: store)
        #expect(result.url.lastPathComponent == "Corbeaux.md")
        let note = try store.readNote(at: result.url)
        #expect(note.frontmatter["source"] == .text(Self.page.url))
        #expect(note.frontmatter["auteur"] == .text("Léa Martin"))
        #expect(note.frontmatter["statut"] == .text("À lire"))
        #expect(note.frontmatter["note"] == .number(4))
        #expect(note.frontmatter["publie"] == .text("2025-03-02"))
        #expect(note.body.contains("## Mon avis"))
        #expect(note.body.hasSuffix("Texte\n"))
    }

    // MARK: A page from its HTML

    @Test func aDownloadedPageGivesWhatItsHeadSays() {
        let html = """
            <!doctype html><html><head>
            <title>Corbeaux &amp; mémoire</title>
            <meta property="og:title" content="Pourquoi les corbeaux se souviennent">
            <meta name='description' content='Une exp&eacute;rience de dix ans.'>
            <meta property="og:description" content="Une expérience de &#x31;0 ans.">
            <meta name="author" content="Léa Martin">
            <meta property="og:site_name" content="Carnet de terrain" />
            <meta property="article:published_time" content="2025-03-02T08:30:00+01:00">
            <meta property="og:image" content="/images/corbeau.jpg">
            </head><body><meta name="author" content="Pas elle"></body></html>
            """
        let page = WebPage(html: html, url: "https://carnet.example/articles/corbeaux")
        #expect(page.title == "Pourquoi les corbeaux se souviennent")
        #expect(page.description == "Une expérience de 10 ans.")
        #expect(page.author == "Léa Martin")
        #expect(page.site == "Carnet de terrain")
        #expect(page.published == "2025-03-02T08:30:00+01:00")
        #expect(page.image == "https://carnet.example/images/corbeau.jpg")
        #expect(page.content.isEmpty)
    }

    @Test func anAuthorsProfileIsNoName() {
        let html = #"<head><meta property="article:author" content="https://a.example/lea"><meta name="byl" content="By Léa Martin"></head>"#
        #expect(WebPage(html: html, url: "https://a.example/").author == "Léa Martin")
    }

    @Test func aPageWithoutMetaGivesItsTitle() {
        let page = WebPage(html: "<html><head><TITLE>\n  Le  titre &#39;seul&#39;\n</TITLE></head></html>", url: "https://a.example/")
        #expect(page.title == "Le titre 'seul'")
        #expect(page.image.isEmpty)
        #expect(WebPage(html: "", url: "https://a.example/").title.isEmpty)
    }
}
