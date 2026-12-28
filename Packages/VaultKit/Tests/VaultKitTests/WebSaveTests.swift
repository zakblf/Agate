import Foundation
import Testing
@testable import VaultKit

/// Save to Agate: the links the browser extension opens, the notes they
/// make, and the configuration Agate gives it.
@Suite struct WebSaveTests {
    static let key = "q8Zt3hV0mR7cXyL2aP5sWn9bK4fJ1uE6"

    /// As the extension writes a message in a link.
    static func encodeBase64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// A link as the extension opens it, for a JSON message.
    static func link(_ json: String) -> URL {
        URL(string: "agate://save?d=" + encodeBase64URL(Data(json.utf8)))!
    }

    /// A vault with a base Lectures, its fields and its template, as in
    /// the contract's example.
    static func readingVault(in folder: TemporaryFolder) throws -> (VaultStore, URL) {
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        var config = BaseConfig(icon: "📚", fields: [
            FieldDefinition(id: "source", name: "Source", type: .url),
            FieldDefinition(id: "auteur", name: "Auteur", type: .text),
            FieldDefinition(id: "couverture", name: "Couverture", type: .image),
            FieldDefinition(id: "statut", name: "Statut", type: .select, options: ["À lire", "En cours", "Lu"]),
            FieldDefinition(id: "genres", name: "Genres", type: .multiSelect, options: ["Essai", "Roman", "Tech"]),
            FieldDefinition(id: "note", name: "Note", type: .rating, max: 5),
            FieldDefinition(id: "lu", name: "Lu", type: .checkbox),
            FieldDefinition(id: "publie", name: "Publié", type: .date),
            FieldDefinition(id: "pages", name: "Pages", type: .number),
            FieldDefinition(id: "suite", name: "Suite", type: .link),
        ])
        config.template = "---\nstatut: À lire\nlu: false\n---\n## Mon avis\n"
        let base = try store.createBase(named: "Lectures", config: config)
        return (store, base)
    }

    // MARK: The link

    @Test func aLinkCarriesThePage() throws {
        let url = Self.link("""
            {"agate": 1, "key": "\(Self.key)", "vault": "6F1C", "base": "Lectures", "rev": "7c41e0",
             "title": "Comment Defuddle nettoie une page", "fields": {"source": "https://stephango.com/defuddle", "note": 4, "lu": true,
             "genres": ["Tech"]}, "content": "Texte", "page": {"url": "https://stephango.com/defuddle", "title": "Defuddle"}, "open": false,
             "plusTard": "ignoré"}
            """)
        let request = try WebSaveLink.request(from: url, clipboard: { nil })
        #expect(request.key == Self.key)
        #expect(request.base == "Lectures")
        #expect(request.fields["note"] == .number(4))
        #expect(request.fields["lu"] == .bool(true))
        #expect(request.fields["genres"] == .list(["Tech"]))
        #expect(request.page?.title == "Defuddle")
        #expect(request.open == false)
    }

    @Test func aLinkOpensTheNoteUnlessToldNot() throws {
        let request = try WebSaveLink.request(from: Self.link(#"{"agate": 1, "key": "k", "vault": "v", "base": "B"}"#), clipboard: { nil })
        #expect(request.open)
        #expect(request.fields.isEmpty)
    }

    @Test func linksAgateCannotReadAreRefused() {
        #expect(throws: WebSaveError.unreadable) { try WebSaveLink.request(from: URL(string: "agate://save")!, clipboard: { nil }) }
        #expect(throws: WebSaveError.unreadable) { try WebSaveLink.request(from: URL(string: "agate://save?d=***")!, clipboard: { nil }) }
        #expect(throws: WebSaveError.unreadable) { try WebSaveLink.request(from: Self.link("not json"), clipboard: { nil }) }
        #expect(throws: WebSaveError.unreadable) { try WebSaveLink.request(from: Self.link(#"{"agate": 1}"#), clipboard: { nil }) }
        #expect(throws: WebSaveError.unreadable) { try WebSaveLink.request(from: URL(string: "agate://other?d=e30")!, clipboard: { nil }) }
        #expect(!WebSaveLink.isSaveLink(URL(string: "https://save")!))
    }

    @Test func aNewerFormatAsksForANewerAgate() {
        #expect(throws: WebSaveError.newerFormat) {
            try WebSaveLink.request(from: Self.link(#"{"agate": 2, "something": "else"}"#), clipboard: { nil })
        }
        #expect(throws: WebSaveError.newerFormat) {
            try WebSaveLink.request(from: URL(string: "agate://save?clipboard=1")!, clipboard: { #"{"agate": 2}"# })
        }
    }

    @Test func aLongPageWaitsInTheClipboard() throws {
        let message = #"{"agate": 1, "key": "k", "vault": "v", "base": "B", "ticket": 48213, "content": "Long"}"#
        let url = URL(string: "agate://save?clipboard=48213")!
        #expect(try WebSaveLink.request(from: url, clipboard: { message }).content == "Long")
        // Copied over since, or never there: nothing is made.
        #expect(throws: WebSaveError.clipboardChanged) { try WebSaveLink.request(from: url, clipboard: { "Autre chose" }) }
        #expect(throws: WebSaveError.clipboardChanged) { try WebSaveLink.request(from: url, clipboard: { nil }) }
        let other = URL(string: "agate://save?clipboard=11111")!
        #expect(throws: WebSaveError.clipboardChanged) { try WebSaveLink.request(from: other, clipboard: { message }) }
    }

    @Test func base64URLKeepsAccents() throws {
        let text = "Café — « là » ? / + ="
        let encoded = Self.encodeBase64URL(Data(text.utf8))
        #expect(!encoded.contains("+") && !encoded.contains("/") && !encoded.contains("="))
        #expect(WebSaveLink.decodeBase64URL(encoded).map { String(decoding: $0, as: UTF8.self) } == text)
    }

    // MARK: The key

    @Test func onlyTheKeyMatches() {
        let key = WebExtensionKey.generate()
        #expect(key.count == 32)
        #expect(key != WebExtensionKey.generate())
        #expect(WebExtensionKey.matches(key, key))
        #expect(!WebExtensionKey.matches(String(key.dropLast()) + "!", key))
        #expect(!WebExtensionKey.matches("", key))
        #expect(!WebExtensionKey.matches("", ""))
        #expect(!WebExtensionKey.matches(key + "x", key))
    }

    // MARK: The note

    @Test func aPageBecomesANoteOfItsBase() throws {
        let folder = try TemporaryFolder()
        let (store, base) = try Self.readingVault(in: folder)
        let config = try store.baseConfig(at: base)
        let request = WebSaveRequest(
            key: Self.key, vault: "v", base: "Lectures", rev: config.webExtensionRev(templateID: nil),
            title: "Comment Defuddle nettoie une page",
            fields: [
                "source": .string("https://stephango.com/defuddle"), "auteur": .string("Steph\nAngo"),
                "couverture": .string("https://stephango.com/images/defuddle.png"), "note": .number(4),
                "publie": .string("2025-03-02"), "lu": .bool(true),
            ],
            content: "Defuddle retire les menus.\n\n## Comment ça marche\n…")
        let now = try #require(DateParsing.parse("2026-11-14T17:42:10+01:00"))
        let result = try WebSaveImporter.save(request, inBase: base, store: store, now: now)

        #expect(result.url.lastPathComponent == "Comment Defuddle nettoie une page.md")
        #expect(result.title == "Comment Defuddle nettoie une page")
        #expect(!result.isStale)
        let note = try store.readNote(at: result.url)
        // `created`, the template's values, then the values sent, which
        // win in place.
        #expect(note.frontmatter.keys == ["created", "statut", "lu", "source", "auteur", "couverture", "note", "publie"])
        #expect(note.frontmatter["statut"] == .text("À lire"))
        #expect(note.frontmatter["lu"] == .bool(true))
        #expect(note.frontmatter["auteur"] == .text("Steph Ango"))
        #expect(note.frontmatter["note"] == .number(4))
        #expect(note.frontmatter["publie"] == .text("2025-03-02"))
        #expect(note.body == "## Mon avis\n\nDefuddle retire les menus.\n\n## Comment ça marche\n…\n")
    }

    @Test func aSecondSaveOfThePageMakesASecondNote() throws {
        let folder = try TemporaryFolder()
        let (store, base) = try Self.readingVault(in: folder)
        let request = WebSaveRequest(key: Self.key, vault: "v", base: "Lectures", title: "Dune")
        let first = try WebSaveImporter.save(request, inBase: base, store: store)
        let second = try WebSaveImporter.save(request, inBase: base, store: store)
        #expect(first.url.lastPathComponent == "Dune.md")
        #expect(second.url.lastPathComponent == "Dune 2.md")
    }

    @Test func aPageGoesInALockedBaseSealed() throws {
        let folder = try TemporaryFolder()
        let (store, base) = try Self.readingVault(in: folder)
        let rev = try store.baseConfig(at: base).webExtensionRev(templateID: nil)
        let unlocked = try Locker(store: store, key: VaultKey()).lockBase(at: base)
        // The extension names the base as before it was locked.
        #expect(WebSaveImporter.base(at: "Lectures", in: store) == nil)
        let locked = try #require(WebSaveImporter.lockedBase(at: "Lectures", in: store))
        #expect(locked.lastPathComponent == "Lectures.lockedbase")
        #expect(WebSaveImporter.path(ofBase: locked, in: store) == "Lectures")
        #expect(WebSaveImporter.lockedBase(at: "Autre", in: store) == nil)
        #expect(WebSaveImporter.lockedBase(at: "../Lectures", in: store) == nil)

        let request = WebSaveRequest(
            key: Self.key, vault: "v", base: "Lectures", rev: rev, title: "Un secret",
            fields: ["note": .number(4)], content: "Texte à cacher")
        let result = try WebSaveImporter.save(request, inLockedBase: locked, key: unlocked.key, store: store)
        #expect(result.title == "Un secret")
        #expect(!result.isStale)
        #expect(result.url.pathExtension == VaultLayout.lockedNoteExtension)
        #expect(result.url.deletingLastPathComponent().lastPathComponent == "Lectures.lockedbase")
        // Nothing of it is in clear.
        let bytes = String(decoding: try Data(contentsOf: result.url), as: UTF8.self)
        #expect(!bytes.contains("cacher"))
        #expect(!bytes.contains("secret"))
        // With the base's key: the template's values, the values sent,
        // the template's text then the page's.
        let (title, note) = try Locker(store: store, key: unlocked.key).readNote(at: result.url)
        #expect(title == "Un secret")
        #expect(note.frontmatter["statut"] == .text("À lire"))
        #expect(note.frontmatter["note"] == .number(4))
        #expect(note.body == "## Mon avis\n\nTexte à cacher\n")
        // Another key writes nothing.
        let before = try FileManager.default.contentsOfDirectory(atPath: locked.path).count
        #expect(throws: LockError.self) {
            try WebSaveImporter.save(request, inLockedBase: locked, key: VaultKey(), store: store)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: locked.path).count == before)
    }

    @Test func aBasesPathIsTheSameLockedOrNot() throws {
        let folder = try TemporaryFolder()
        let (store, base) = try Self.readingVault(in: folder)
        #expect(WebSaveImporter.path(ofBase: base, in: store) == "Lectures")
        #expect(WebSaveImporter.lockedBase(at: "Lectures", in: store) == nil)
    }

    @Test func valuesTakeTheirFieldsShape() {
        func value(_ sent: WebValue, _ type: FieldType, max: Int? = nil) -> PropertyValue? {
            WebSaveImporter.value(sent, for: FieldDefinition(id: "f", name: "F", type: type, max: max))
        }
        #expect(value(.string("  Un\r\ntexte "), .text) == .text("Un texte"))
        #expect(value(.string("   "), .text) == nil)
        #expect(value(.number(12), .text) == .text("12"))
        #expect(value(.string("Lu"), .select) == .text("Lu"))
        #expect(value(.string("Pas une option"), .select) == .text("Pas une option"))
        #expect(value(.list(["Essai", " ", "Tech"]), .multiSelect) == .list(["Essai", "Tech"]))
        #expect(value(.string("Essai"), .multiSelect) == .list(["Essai"]))
        #expect(value(.list([]), .multiSelect) == nil)
        #expect(value(.number(3.5), .number) == .number(3.5))
        #expect(value(.string("42"), .number) == .number(42))
        #expect(value(.string("beaucoup"), .number) == nil)
        #expect(value(.number(9), .rating, max: 5) == .number(5))
        #expect(value(.number(3), .rating) == .number(3))
        #expect(value(.number(0), .rating) == nil)
        #expect(value(.number(-2), .rating) == nil)
        #expect(value(.string("2025-03-02"), .date) == .text("2025-03-02"))
        #expect(value(.string("hier"), .date) == nil)
        #expect(value(.bool(false), .checkbox) == .bool(false))
        #expect(value(.string("true"), .checkbox) == .bool(true))
        #expect(value(.number(1), .checkbox) == nil)
        #expect(value(.string("https://a.fr/i.png"), .image) == .text("https://a.fr/i.png"))
        #expect(value(.string("Dune"), .link) == nil)
        #expect(value(.null, .text) == nil)
    }

    @Test func aChangedBaseIsNoticed() throws {
        let folder = try TemporaryFolder()
        let (store, base) = try Self.readingVault(in: folder)
        var config = try store.baseConfig(at: base)
        let rev = config.webExtensionRev(templateID: nil)

        // A field gone since: the note is made, without it, and Agate
        // says the configuration is out of date.
        let request = WebSaveRequest(
            key: Self.key, vault: "v", base: "Lectures", rev: rev, title: "Dune",
            fields: ["auteur": .string("Frank Herbert"), "ancien": .string("x")])
        let result = try WebSaveImporter.save(request, inBase: base, store: store)
        #expect(result.isStale)
        #expect(result.unknownFields == ["ancien"])
        #expect(try store.readNote(at: result.url).frontmatter["auteur"] == .text("Frank Herbert"))

        // A field added: the print changes.
        config.fields.append(FieldDefinition(id: "isbn", name: "ISBN", type: .text))
        try store.saveBaseConfig(config, at: base)
        let later = try WebSaveImporter.save(
            WebSaveRequest(key: Self.key, vault: "v", base: "Lectures", rev: rev, title: "Dune"), inBase: base, store: store)
        #expect(later.isStale)
    }

    @Test func theBasesPrintFollowsWhatTheExtensionKnows() {
        var config = BaseConfig(fields: [FieldDefinition(id: "statut", name: "Statut", type: .select, options: ["À lire", "Lu"])])
        let rev = config.webExtensionRev(templateID: nil)
        #expect(rev.count == 6)
        #expect(rev == config.webExtensionRev(templateID: nil))

        var hidden = config
        hidden.fields[0].visibility = .never
        #expect(hidden.webExtensionRev(templateID: nil) == rev)

        var options = config
        options.fields[0].options = ["À lire", "Lu", "Abandonné"]
        #expect(options.webExtensionRev(templateID: nil) != rev)

        var renamed = config
        renamed.fields[0].name = "État"
        #expect(renamed.webExtensionRev(templateID: nil) != rev)

        config.template = "---\nstatut: Lu\n---\n"
        #expect(config.webExtensionRev(templateID: nil) != rev)
    }

    @Test func theTitleFallsBackToThePageThenItsSite() {
        func title(_ sent: String?, page: String? = nil, url: String? = nil) -> String {
            WebSaveImporter.title(of: WebSaveRequest(key: "", vault: "", base: "", title: sent, page: .init(url: url, title: page)))
        }
        #expect(title("Dune") == "Dune")
        #expect(title("  ", page: "Dune — Wikipédia") == "Dune — Wikipédia")
        #expect(title(nil, url: "https://www.example.com/a") == "example.com")
        #expect(title(nil) == L10n.untitled)
    }

    @Test func noTemplateTextLeavesThePageAlone() {
        #expect(WebSaveImporter.body(template: "", content: "Texte") == "Texte\n")
        #expect(WebSaveImporter.body(template: "## Mon avis\n\n", content: "Texte") == "## Mon avis\n\nTexte\n")
        #expect(WebSaveImporter.body(template: "## Mon avis\n", content: nil) == "## Mon avis\n")
        #expect(WebSaveImporter.body(template: "## Mon avis\n", content: "  \n") == "## Mon avis\n")
    }

    @Test func onlyBasesInsideTheVaultAreFound() throws {
        let folder = try TemporaryFolder()
        let (store, base) = try Self.readingVault(in: folder)
        #expect(WebSaveImporter.base(at: "Lectures", in: store)?.standardizedFileURL == base.standardizedFileURL)
        #expect(WebSaveImporter.base(at: "/Lectures/", in: store) != nil)
        #expect(WebSaveImporter.base(at: "Disparue", in: store) == nil)
        #expect(WebSaveImporter.base(at: "../V/Lectures", in: store) == nil)
        #expect(WebSaveImporter.base(at: ".agate", in: store) == nil)
        #expect(WebSaveImporter.base(at: "", in: store) == nil)
    }

    // MARK: The configuration

    @Test func theConfigurationGivesOnlyWhatIsPicked() throws {
        let folder = try TemporaryFolder()
        let (store, base) = try Self.readingVault(in: folder)
        let config = try store.baseConfig(at: base)
        let choice = WebExtensionConfig.Choice(
            path: "Lectures", name: "Lectures", config: config, fieldIDs: ["note", "statut", "source", "suite"], content: false)
        let now = try #require(DateParsing.parse("2026-11-14T17:30:00+01:00"))
        let made = WebExtensionConfig(
            key: Self.key, vaultID: "6F1C", vaultName: "Mes notes", choices: [choice],
            look: WebExtensionConfig.Look(theme: "dark", accent: "sky", boring: false),
            colorOf: { $0 == "Lu" ? "green" : nil }, now: now)

        #expect(made.agate == 1)
        // Agate's look, and the color of each choice that has one.
        #expect(made.look == WebExtensionConfig.Look(theme: "dark", accent: "sky", boring: false))
        #expect(made.vault.name == "Mes notes")
        let lectures = try #require(made.bases.first)
        #expect(lectures.icon == "📚")
        #expect(!lectures.content)
        #expect(lectures.rev == config.webExtensionRev(templateID: nil))
        // In the base's order, without the link to another note.
        #expect(lectures.fields.map(\.id) == ["source", "statut", "note"])
        #expect(lectures.fields[1].options == ["À lire", "En cours", "Lu"])
        #expect(lectures.fields[1].colors == ["Lu": "green"])
        #expect(lectures.fields[0].colors == nil)
        #expect(lectures.fields[1].default == .string("À lire"))
        #expect(lectures.fields[2].max == 5)
        #expect(lectures.fields[0].options == nil)

        // The text to copy reads back the same.
        let json = made.json
        #expect(json.contains("\"agate\" : 1"))
        #expect(try JSONDecoder().decode(WebExtensionConfig.self, from: Data(json.utf8)) == made)
    }

    @Test func symbolIconsAreLeftToTheColor() {
        #expect(WebExtensionConfig.emoji("📚") == "📚")
        #expect(WebExtensionConfig.emoji("1️⃣") == "1️⃣")
        #expect(WebExtensionConfig.emoji("book.closed") == nil)
        #expect(WebExtensionConfig.emoji("") == nil)
    }
}
