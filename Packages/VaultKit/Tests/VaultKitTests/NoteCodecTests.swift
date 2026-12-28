import Foundation
import Testing
@testable import VaultKit

@Suite struct NoteCodecTests {
    let sample = """
        ---
        created: 2026-10-04T13:05:00+02:00
        tags: [sf, classique]
        author: Frank Herbert
        rating: 5
        status: Lu
        done: true
        cover: .assets/dune.jpg
        # un commentaire gardé tel quel
        ---

        ## Résumé

        Sur Arrakis… Voir aussi [[Fondation]].
        """

    @Test func parsesProperties() {
        let note = NoteCodec.decode(sample)
        #expect(note.frontmatter.keys == ["created", "tags", "author", "rating", "status", "done", "cover"])
        #expect(note.tags == ["sf", "classique"])
        #expect(note.frontmatter["author"] == .text("Frank Herbert"))
        #expect(note.frontmatter["rating"] == .number(5))
        #expect(note.frontmatter["done"] == .bool(true))
        #expect(note.frontmatter["created"] == .text("2026-10-04T13:05:00+02:00"))
        #expect(note.created != nil)
        #expect(note.body.hasPrefix("\n## Résumé"))
    }

    @Test func aliasesStandingForBillionsOfValuesAreNotRead() throws {
        // Each line holds ten of the one before: 10^9 values in the last.
        var lines = ["a0: &a0 [x, x, x, x, x, x, x, x, x, x]"]
        for level in 1...9 {
            let refs = Array(repeating: "*a\(level - 1)", count: 10).joined(separator: ", ")
            lines.append("a\(level): &a\(level) [\(refs)]")
        }
        let text = "---\n" + lines.joined(separator: "\n") + "\n---\nBody\n"
        let note = NoteCodec.decode(text)
        // Read and written back without the values being spelled out.
        #expect(try NoteCodec.encode(note).utf8.count < 10_000)
    }

    @Test func unchangedNoteRoundTripsExactly() throws {
        let note = NoteCodec.decode(sample)
        #expect(try NoteCodec.encode(note) == sample)
    }

    @Test func editedBodyKeepsFrontmatterText() throws {
        var note = NoteCodec.decode(sample)
        note.body += "\nUne ligne de plus."
        let text = try NoteCodec.encode(note)
        #expect(text.contains("# un commentaire gardé tel quel"))
        #expect(text.hasSuffix("Une ligne de plus."))
    }

    @Test func editedPropertyKeepsOrderAndUnicode() throws {
        var note = NoteCodec.decode(sample)
        note.frontmatter["status"] = .text("À relire")
        note.frontmatter["year"] = .number(1965)
        let text = try NoteCodec.encode(note)
        let reread = NoteCodec.decode(text)
        #expect(reread.frontmatter.keys == ["created", "tags", "author", "rating", "status", "done", "cover", "year"])
        #expect(reread.frontmatter["status"] == .text("À relire"))
        #expect(reread.frontmatter["year"] == .number(1965))
        #expect(reread.tags == ["sf", "classique"])
        #expect(text.contains("À relire"))
        #expect(text.contains("tags: [sf, classique]"))
        #expect(reread.body == note.body)
    }

    @Test func ambiguousTextIsQuoted() throws {
        var note = Note(body: "Corps")
        note.frontmatter["answer"] = .text("true")
        note.frontmatter["code"] = .text("007")
        note.frontmatter["person"] = .text("[[Frank Herbert]]")
        note.frontmatter["empty"] = .text("")
        note.frontmatter["colon"] = .text("a: b")
        let reread = NoteCodec.decode(try NoteCodec.encode(note))
        #expect(reread.frontmatter["answer"] == .text("true"))
        #expect(reread.frontmatter["code"] == .text("007"))
        #expect(reread.frontmatter["person"] == .text("[[Frank Herbert]]"))
        #expect(reread.frontmatter["empty"] == .text(""))
        #expect(reread.frontmatter["colon"] == .text("a: b"))
        #expect(reread.body == "Corps")
    }

    @Test func noteWithoutFrontmatter() throws {
        let note = NoteCodec.decode("# Titre\n\nTexte")
        #expect(note.frontmatter.isEmpty)
        #expect(note.body == "# Titre\n\nTexte")
        #expect(try NoteCodec.encode(note) == "# Titre\n\nTexte")
    }

    @Test func invalidYAMLIsKeptInBody() throws {
        let text = "---\ntags: [unclosed\n---\nTexte"
        let note = NoteCodec.decode(text)
        #expect(note.frontmatter.isEmpty)
        #expect(try NoteCodec.encode(note) == text)
    }

    @Test func dateLikeTextStaysText() {
        let note = NoteCodec.decode("---\nread_on: 2026-09-12\nversion: 1.2.3\n---\n")
        #expect(note.frontmatter["read_on"] == .text("2026-09-12"))
        #expect(note.frontmatter["version"] == .text("1.2.3"))
    }

    @Test func nestedValuesSurvive() throws {
        let text = "---\nmeta:\n  a: 1\n  b: deux\ntitle: X\n---\nCorps"
        var note = NoteCodec.decode(text)
        note.frontmatter["title"] = .text("Y")
        let reread = NoteCodec.decode(try NoteCodec.encode(note))
        guard case .raw = reread.frontmatter["meta"] else {
            Issue.record("meta should stay a nested value")
            return
        }
        #expect(reread.frontmatter["title"] == .text("Y"))
    }

    @Test func excerptStripsMarkdown() {
        let excerpt = Excerpt.make(from: "## Titre\n\n- [ ] **Acheter** du `pain`\n> Citation [[Lien]]")
        #expect(excerpt == "Titre Acheter du pain Citation Lien")
    }

    @Test func excerptEndsBetweenTwoWords() {
        #expect(Excerpt.make(from: "Trois mots seulement", limit: 14) == "Trois mots…")
        #expect(Excerpt.make(from: "Anticonstitutionnellement", limit: 4) == "Anti…")
    }

    @Test func excerptKeepsOnlyTheWords() {
        let body = """
            > [!note] Rappel
            ![[photo.png|300]] Voir *ceci*, [le site](https://example.com) et [[Dune|le livre]].
            ![](.assets/Pasted%201.png)

            | Nom | Prix |
            | --- | :-: |
            | Pain | 2 |
            ---
            1. ~~Barré~~ et ==surligné==[^1]
            ```swift
            let code = 1
            ```
            snake_case reste
            """
        #expect(Excerpt.make(from: body)
            == "Rappel Voir ceci, le site et le livre. Nom · Prix Pain · 2 Barré et surligné snake_case reste")
    }

    @Test func linkRewriter() {
        let text = "Voir [[Dune]], [[Dune|le livre]] et [[Dune#Fin]] mais pas [[Dune Messiah]]."
        let result = LinkRewriter.rewrite(text, from: "Dune", to: "Dune (1965)")
        #expect(result == "Voir [[Dune (1965)]], [[Dune (1965)|le livre]] et [[Dune (1965)#Fin]] mais pas [[Dune Messiah]].")
    }

    @Test func linkRewriterLeavesCodeAndMatchesAnyCase() {
        let text = "[[dune]] et `[[Dune]]` et ``a `[[Dune]]` b`` puis [[DUNE|x]]\n```\n[[Dune]]\n```\n~~~~\n[[Dune]]\n~~~~\nfin [[Dune]]"
        let result = LinkRewriter.rewrite(text, from: "Dune", to: "Arrakis")
        #expect(result == "[[Arrakis]] et `[[Dune]]` et ``a `[[Dune]]` b`` puis [[Arrakis|x]]\n```\n[[Dune]]\n```\n~~~~\n[[Dune]]\n~~~~\nfin [[Arrakis]]")
    }

    @Test func linkRewriterKeepsAnUnclosedBacktick() {
        let result = LinkRewriter.rewrite("un ` seul, [[Dune]]", from: "Dune", to: "Arrakis")
        #expect(result == "un ` seul, [[Arrakis]]")
    }

    // MARK: Numbers as written

    @Test(arguments: ["+33612345678", "12.50", "1.10", "4970101234567890", "12345678901234567890", "9782070612758", "0.30", "5."])
    func aNumberKeepsItsFormWhenAnotherPropertyChanges(_ written: String) throws {
        var note = NoteCodec.decode("---\nvalue: \(written)\nstatus: todo\n---\nBody")
        note.frontmatter["status"] = .text("done")
        #expect(try NoteCodec.encode(note) == "---\nvalue: \(written)\nstatus: done\n---\nBody")
    }

    @Test func aNumberChangedIsWrittenAsTheNewOne() throws {
        var note = NoteCodec.decode("---\nprice: 12.50\n---\nBody")
        note.frontmatter["price"] = .number(13)
        #expect(try NoteCodec.encode(note) == "---\nprice: 13\n---\nBody")
    }

    @Test func aNumberThatWouldLoseDigitsStaysTextAndCountsAsANumber() {
        let note = NoteCodec.decode("---\nphone: +33612345678\ncard: 4970101234567890\nprice: 12.50\n---\n")
        #expect(note.frontmatter["phone"] == .text("+33612345678"))
        #expect(note.frontmatter["phone"]?.numberValue == 33_612_345_678)
        #expect(note.frontmatter["card"]?.textValue == "4970101234567890")
        #expect(note.frontmatter["price"] == .number(12.5))
    }

    // MARK: Windows line endings

    @Test func aNoteFromWindowsReadsAsAnyOther() throws {
        let plain = "---\ntags: [a, b]\nstatus: todo\n---\nHello\nworld\n"
        let note = NoteCodec.decode(plain.replacingOccurrences(of: "\n", with: "\r\n"))
        #expect(note.hasSameContent(as: NoteCodec.decode(plain)))
        #expect(note.tags == ["a", "b"])
        var changed = note
        changed.frontmatter["status"] = .text("done")
        #expect(try NoteCodec.encode(changed) == "---\ntags: [a, b]\nstatus: done\n---\nHello\nworld\n")
    }

    @Test func aNoteFromWindowsMerges() throws {
        func windows(_ text: String) -> Note { NoteCodec.decode(text.replacingOccurrences(of: "\n", with: "\r\n")) }
        let base = windows("one\ntwo\nthree\nfour")
        let merged = NoteMerge.merge(
            base: base, mine: NoteCodec.decode("ONE\ntwo\nthree\nfour"), theirs: windows("one\ntwo\nthree\nFOUR"))
        #expect(merged?.body == "ONE\ntwo\nthree\nFOUR")
    }
}
