import Foundation
import Testing
@testable import VaultKit

@Suite struct LinksAndTemplatesTests {
    @Test func linkTargetsDropAliasesAndHeadings() {
        let text = "Voir [[Dune|le livre]], [[Fondation#Résumé]] et [[dune]] puis [[ ]]."
        #expect(WikiLinks.targets(in: text) == ["Dune", "Fondation"])
        #expect(WikiLinks.targets(in: "Pas de lien") == [])
    }

    @Test func templateFillsPlaceholdersAndDefaults() throws {
        let now = try #require(DateParsing.parse("2026-10-04"))
        let note = NoteTemplate.render("---\nstatus: À lire\nsource: \"{{title}}\"\n---\n# {{title}}\n\nLu le {{date}}\n", title: "Dune", now: now)
        #expect(note.frontmatter["status"] == .text("À lire"))
        #expect(note.frontmatter["source"] == .text("Dune"))
        #expect(note.body == "# Dune\n\nLu le 2026-10-04\n")
        #expect(NoteTemplate.render(nil, title: "x").body == "")
    }

    @Test func aTitleNeverBreaksATemplatesValues() {
        let template = "---\nsource: {{title}}\nstatus: To read\naliases: [\"{{title}}\"]\nlinks:\n  main: {{title}}\n---\n# {{title}}\n"
        for title in ["Dune: Part Two", "[Draft] #1", "\"Quoted\"", "---"] {
            let note = NoteTemplate.render(template, title: title)
            #expect(note.frontmatter["source"] == .text(title))
            #expect(note.frontmatter["status"] == .text("To read"))
            #expect(note.frontmatter["aliases"] == .list([title]))
            #expect(note.body == "# \(title)\n")
            let written = (try? NoteCodec.encode(note)) ?? ""
            #expect(NoteCodec.decode(written).frontmatter == note.frontmatter)
        }
    }

    @Test func templateFencesTypedAsDashesStillWork() {
        let note = NoteTemplate.render("\u{2014}-\nstatus: To read\n\u{2014}\nBody", title: "x")
        #expect(note.frontmatter["status"] == .text("To read"))
        #expect(note.body == "Body")
        #expect(NoteTemplate.defaults(of: "---\nstatus: To read\nrating: 3\n---\n").keys == ["status", "rating"])
        #expect(NoteTemplate.normalize("- item\n---") == "- item\n---")
    }

    @Test func newNotesUseTheBaseTemplate() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        var config = try store.baseConfig(at: store.inboxURL)
        config.template = "---\nstatus: À lire\ncreated: ignored\n---\n## {{title}}\n"
        try store.saveBaseConfig(config, at: store.inboxURL)

        let url = try store.createNote(inBase: store.inboxURL, title: "Dune", properties: [Property(key: "status", value: .text("Lu"))])
        let note = try store.readNote(at: url)
        #expect(note.frontmatter.keys == ["created", "status"])
        #expect(note.frontmatter["status"] == .text("Lu"))
        #expect(note.created != nil)
        #expect(note.body == "## Dune\n")
    }

    @Test func backlinksAndTitleLookup() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let reads = try store.createBase(named: "Reads")
        try store.createNote(inBase: reads, title: "Dune")
        let review = try store.createNote(inBase: store.inboxURL, title: "Critique")
        var note = try store.readNote(at: review)
        note.body = "J'ai relu [[dune|Dune]] hier."
        try store.writeNote(note, at: review)

        let index = try SearchIndex(url: nil)
        try index.refreshAll(in: store)
        #expect(try index.backlinks(to: "Dune", in: store).map(\.title) == ["Critique"])
        #expect(try index.item(titled: "DUNE", in: store)?.id == "Reads/Dune.md")
        #expect(try index.titles(matching: "du") == ["Dune"])
        #expect(try index.titles(matching: "iti") == ["Critique"])

        note.body = "Plus de lien."
        try store.writeNote(note, at: review)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(10)], ofItemAtPath: review.path)
        try index.refresh(base: store.inboxURL, in: store)
        #expect(try index.backlinks(to: "Dune", in: store).isEmpty)
    }
}

/// Audit N2 (8 November): renaming rewrites the links of the notes that
/// hold one, found without reading every note the careful way.
@Suite struct LinkRewriteFilterTests {
    @Test func onlyNotesThatMayLinkAreKept() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let linking = try store.createNote(inBase: store.inboxURL, title: "A")
        let other = try store.createNote(inBase: store.inboxURL, title: "B")
        try store.writeNote(Note(body: "See [[dune|the book]]"), at: linking)
        try store.writeNote(Note(body: "Dune, but no link"), at: other)
        let missing = store.inboxURL.appendingPathComponent("Gone.md")
        let kept = VaultStore.mayLink(to: "Dune", among: [linking, other, missing])
        #expect(kept == [linking, missing])
        _ = try store.createNote(inBase: store.inboxURL, title: "Dune")
        try store.renameNote(at: store.inboxURL.appendingPathComponent("Dune.md"), to: "Arrakis")
        #expect(try store.readNote(at: linking).body == "See [[Arrakis|the book]]")
        #expect(try store.readNote(at: other).body == "Dune, but no link")
    }
}
