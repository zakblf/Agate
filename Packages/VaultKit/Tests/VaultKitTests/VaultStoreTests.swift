import Foundation
import Testing
@testable import VaultKit

/// A throwaway folder deleted when the test ends.
extension VaultStore {
    /// The base most tests put their notes in.
    var inboxURL: URL { root.appendingPathComponent("Inbox") }

    /// A new vault with one base named Inbox.
    static func makeTestVault(at url: URL) throws -> VaultStore {
        let store = try create(at: url)
        try store.createBase(named: "Inbox")
        return store
    }
}

final class TemporaryFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("VaultKitTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

@Suite struct VaultStoreTests {
    @Test func aNoteKeepsTheDayItWasMadeAsItIsSaved() throws {
        let folder = try TemporaryFolder()
        let url = folder.url.appendingPathComponent("Note.md")
        try FileIO.write("First", to: url)
        let made = Date(timeIntervalSinceReferenceDate: 700_000_000)
        try FileManager.default.setAttributes([.creationDate: made], ofItemAtPath: url.path)
        try FileIO.write("Second", to: url)
        let created = try FileManager.default.attributesOfItem(atPath: url.path)[.creationDate] as? Date
        #expect(created == made)
        #expect(try FileIO.readString(url) == "Second")
    }

    @Test func createVaultStartsEmpty() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.create(at: folder.url.appendingPathComponent("Personal"))
        #expect(try store.sidebar().isEmpty)
        #expect(FileManager.default.fileExists(atPath: store.root.appendingPathComponent(".agate/vault.json").path))
    }

    @Test func createVaultRefusesNonEmptyFolder() throws {
        let folder = try TemporaryFolder()
        try "x".write(to: folder.url.appendingPathComponent("note.md"), atomically: true, encoding: .utf8)
        #expect(throws: VaultError.self) { try VaultStore.makeTestVault(at: folder.url) }
    }

    @Test func sidebarHasCategoriesAndBases() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        try store.createBase(named: "Crypto", config: BaseConfig(color: "yellow"))
        try store.createBase(named: "Investment")
        var config = try store.vaultConfig()
        config.setBases(["Crypto", "Investment"], in: "Finance")
        try store.saveVaultConfig(config)
        try FileManager.default.createDirectory(at: store.root.appendingPathComponent(".obsidian"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: store.root.appendingPathComponent("Loose"), withIntermediateDirectories: true)

        let sidebar = try store.sidebar()
        #expect(sidebar.map(\.name) == ["Inbox", "Finance"])
        let category = try #require(sidebar.last)
        #expect(category.kind == .category)
        #expect(category.id == SidebarNode.categoryID("Finance"))
        #expect(category.children.map(\.name) == ["Crypto", "Investment"])
        #expect(category.children.first?.config?.color == "yellow")
        #expect(category.children.first?.id == "Crypto")
    }

    @Test func changingCategoryMovesNoFolder() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        var config = try store.vaultConfig()
        config.add(base: "Inbox", to: "Work")
        try store.saveVaultConfig(config)
        #expect(try store.sidebar().map(\.name) == ["Work"])
        #expect(try store.sidebar().first?.children.map(\.name) == ["Inbox"])
        #expect(store.isBase(store.inboxURL))

        config.removeCategory("Work")
        try store.saveVaultConfig(config)
        #expect(try store.sidebar().map(\.name) == ["Inbox"])
    }

    @Test func renamingABaseKeepsItsCategoryAndFavorite() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        var config = try store.vaultConfig()
        config.add(base: "Inbox", to: "Work")
        config.favorites = ["Inbox"]
        try store.saveVaultConfig(config)
        try store.renameFolder(store.inboxURL, to: "Box")
        config = try store.vaultConfig()
        #expect(config.categories == [VaultCategory(name: "Work", bases: ["Box"])])
        #expect(config.favorites == ["Box"])
    }

    @Test func droppedFilesAreCopiedIntoTheBase() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let outside = folder.url.appendingPathComponent("Desktop", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let markdown = outside.appendingPathComponent("Ideas.markdown")
        let pdf = outside.appendingPathComponent("Paper.PDF")
        let other = outside.appendingPathComponent("Sheet.xlsx")
        try Data("# Ideas\n".utf8).write(to: markdown)
        try Data("%PDF".utf8).write(to: pdf)
        try Data().write(to: other)
        try store.createNote(inBase: store.inboxURL, title: "Ideas")

        let note = try #require(try store.copyItem(from: markdown, toBase: store.inboxURL))
        #expect(note.lastPathComponent == "Ideas 2.md")
        #expect(try store.readNote(at: note).body.contains("# Ideas"))
        #expect(try store.copyItem(from: pdf, toBase: store.inboxURL)?.lastPathComponent == "Paper.pdf")
        #expect(try store.copyItem(from: other, toBase: store.inboxURL) == nil)
        #expect(FileManager.default.fileExists(atPath: markdown.path))
        #expect(FileManager.default.fileExists(atPath: pdf.path))
    }

    @Test func createNoteUsesTemplateAndUniqueTitle() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let books = try store.createBase(named: "Reads", config: BaseConfig(template: "## Résumé\n"))
        let first = try store.createNote(inBase: books)
        let second = try store.createNote(inBase: books)
        #expect(first.lastPathComponent == "Untitled.md")
        #expect(second.lastPathComponent == "Untitled 2.md")
        let note = try store.readNote(at: first)
        #expect(note.body == "## Résumé\n")
        #expect(note.created != nil)
    }

    @Test func itemFilesAreFlatAndTyped() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = store.inboxURL
        for name in ["a.md", "b.pdf", "c.png", "d.locked", "e.txt", ".hidden.md"] {
            try "x".write(to: base.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try FileManager.default.createDirectory(at: base.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try "x".write(to: base.appendingPathComponent("sub/f.md"), atomically: true, encoding: .utf8)

        let kinds = try store.itemFiles(inBase: base).map(\.kind).sorted { $0.rawValue < $1.rawValue }
        #expect(kinds == [.image, .locked, .note, .pdf])
    }

    @Test func renameNoteUpdatesLinks() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let dune = try store.createNote(inBase: store.inboxURL, title: "Dune")
        let other = try store.createNote(inBase: store.inboxURL, title: "Fondation")
        var note = try store.readNote(at: other)
        note.body = "Voir [[Dune]]."
        try store.writeNote(note, at: other)

        let renamed = try store.renameNote(at: dune, to: "Dune (1965)")
        #expect(renamed.lastPathComponent == "Dune (1965).md")
        #expect(!FileManager.default.fileExists(atPath: dune.path))
        #expect(try store.readNote(at: other).body == "Voir [[Dune (1965)]].")
    }

    @Test func sanitizeNames() throws {
        #expect(try VaultStore.sanitize("  a/b:c  ") == "a-b-c")
        #expect(try VaultStore.sanitize("..secret") == "secret")
        #expect(throws: VaultError.self) { try VaultStore.sanitize("   ") }
    }

    /// A file name holds 255 bytes, not 255 characters: 200 accented
    /// letters or emoji would not fit.
    @Test func aLongNameFitsAFileName() throws {
        let folder = try TemporaryFolder()
        for long in [String(repeating: "é", count: 300), String(repeating: "🦊", count: 300), String(repeating: "書", count: 300)] {
            let clean = try VaultStore.sanitize(long)
            #expect(clean.decomposedStringWithCanonicalMapping.utf8.count <= 200)
            #expect(long.hasPrefix(clean))
            let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent(UUID().uuidString))
            let url = try store.createNote(inBase: store.inboxURL, title: long)
            #expect(FileManager.default.fileExists(atPath: url.path))
        }
        #expect(try VaultStore.sanitize(String(repeating: "a", count: 300)).count == 200)
    }

    @Test func baseConfigFromPlanExample() throws {
        let json = """
            {
              "version": 1, "icon": "book", "color": "green",
              "fields": [
                { "id": "author", "name": "Auteur", "type": "text" },
                { "id": "rating", "name": "Note", "type": "rating", "max": 5 },
                { "id": "status", "name": "Statut", "type": "select", "options": ["À lire", "En cours", "Lu"] },
                { "id": "weird", "name": "?", "type": "hologram" }
              ],
              "template": "## Résumé\\n",
              "views": [
                { "id": "board", "name": "Avancement", "type": "kanban", "groupBy": "status" }
              ],
              "files": { "Article.pdf": { "tags": ["sf"] } }
            }
            """
        let config = try JSONCoding.decode(BaseConfig.self, from: Data(json.utf8))
        #expect(config.fields.count == 4)
        #expect(config.field("rating")?.max == 5)
        #expect(config.field("weird")?.type == .text)
        // A board reads as Cards in columns.
        #expect(config.views.first?.type == .cards)
        #expect(config.views.first?.groupBy == "status")
        #expect(config.files["Article.pdf"]?.tags == ["sf"])
        #expect(config.encrypted == false)

        let again = try JSONCoding.decode(BaseConfig.self, from: JSONCoding.encode(config))
        #expect(again == config)
    }

    @Test func iconIsAnEmojiOrASymbol() {
        #expect(IconChoice("book") == .symbol("book"))
        #expect(IconChoice("cylinder.split.1x2") == .symbol("cylinder.split.1x2"))
        #expect(IconChoice("📚") == .emoji("📚"))
        #expect(IconChoice("1️⃣") == .emoji("1️⃣"))
        #expect(IconChoice("❤️") == .emoji("❤️"))
        #expect(IconChoice("") == nil)
        #expect(IconChoice(nil) == nil)
        #expect(BaseConfig().iconChoice == .baseDefault)
        #expect(BaseConfig(icon: "📚").iconChoice == .emoji("📚"))
    }

    @Test func emptyBaseJSONGetsDefaults() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        try "{}".write(to: store.inboxURL.appendingPathComponent("base.json"), atomically: true, encoding: .utf8)
        let config = try store.baseConfig(at: store.inboxURL)
        #expect(config.views == [.defaultList])
    }

    @Test func sidebarFollowsTheSavedOrder() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        try store.createBase(named: "Books")
        try store.createBase(named: "Movies")
        var config = try store.vaultConfig()
        config.addCategory("Work")
        try store.saveVaultConfig(config)
        #expect(try store.sidebar().map(\.name) == ["Books", "Inbox", "Movies", "Work"])

        config.baseOrder = ["Movies", "Inbox"]
        try store.saveVaultConfig(config)
        #expect(try store.sidebar().map(\.name) == ["Movies", "Inbox", "Books", "Work"])
    }

    @Test func groupFoldersBecomeCategories() throws {
        let folder = try TemporaryFolder()
        let root = folder.url.appendingPathComponent("V")
        let store = try VaultStore.makeTestVault(at: root)
        func base(_ path: String) throws {
            let url = root.appendingPathComponent(path, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try store.saveBaseConfig(BaseConfig(), at: url)
            try "x".write(to: url.appendingPathComponent("Note.md"), atomically: true, encoding: .utf8)
        }
        try base("Reads")
        try base("Entertainments/Reads")
        try base("Entertainments/Movies")
        try base("Work/Deep/Projects")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Empty"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Obsidian"), withIntermediateDirectories: true)
        try "x".write(to: root.appendingPathComponent("Obsidian/a.md"), atomically: true, encoding: .utf8)
        try store.saveVaultConfig(VaultConfig(
            version: 1, favorites: ["Entertainments/Reads"],
            folderOrder: ["": ["Work", "Entertainments", "Inbox"], "Entertainments": ["Movies", "Reads"]]))

        let moves = try store.bringBasesToTop()
        #expect(moves.map(\.from) == ["Work/Deep/Projects", "Entertainments/Movies", "Entertainments/Reads"])
        #expect(moves.map(\.to) == ["Projects", "Movies", "Reads 2"])
        let config = try store.vaultConfig()
        #expect(config.version == 2)
        #expect(config.folderOrder.isEmpty)
        #expect(config.categories == [
            VaultCategory(name: "Work", bases: ["Projects"]),
            VaultCategory(name: "Entertainments", bases: ["Movies", "Reads 2"]),
            VaultCategory(name: "Empty"),
        ])
        #expect(config.favorites == ["Reads 2"])
        #expect(config.baseOrder == ["Inbox"])
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { !$0.hasPrefix(".") }.sorted()
        #expect(names == ["Inbox", "Movies", "Obsidian", "Projects", "Reads", "Reads 2"])
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Reads 2/Note.md").path))
        #expect(try store.sidebar().map(\.name) == ["Inbox", "Reads", "Work", "Entertainments", "Empty"])
        #expect(try store.bringBasesToTop().isEmpty)
    }

    @Test func aBaseNamedLikeItsGroupKeepsItsName() throws {
        let folder = try TemporaryFolder()
        let root = folder.url.appendingPathComponent("V")
        let store = try VaultStore.create(at: root)
        let reads = root.appendingPathComponent("Reads/Reads", isDirectory: true)
        try FileManager.default.createDirectory(at: reads, withIntermediateDirectories: true)
        try store.saveBaseConfig(BaseConfig(), at: reads)
        try store.saveVaultConfig(VaultConfig(version: 1))

        let moves = try store.bringBasesToTop()
        #expect(moves.map(\.to) == ["Reads"])
        #expect(store.isBase(root.appendingPathComponent("Reads")))
        #expect(try store.vaultConfig().categories == [VaultCategory(name: "Reads", bases: ["Reads"])])
    }

    /// The fast path gives what `standardizedFileURL` gives, or nothing.
    @Test func pathsStandardizedWithoutTheDisk() {
        let paths = [
            "/Users/zak/Notes/Books/Dune.md", "/Users/zak/Notes/Books/", "/Users/zak/./Notes",
            "/Users/zak/../zak/Notes", "/Users//zak", "/private/var/folders/x", "/tmp/a.md",
            "/Users/zak/Notes/.agate/vault.json", "/Users/zak/Notes/Le café.md", "/Users/zak/..",
        ]
        for path in paths {
            guard let fast = VaultStore.standardized(path) else { continue }
            #expect(fast == URL(fileURLWithPath: path).standardizedFileURL.path, "\(path)")
        }
        #expect(VaultStore.standardized("/Users/zak/Notes/Books/Dune.md") == "/Users/zak/Notes/Books/Dune.md")
        #expect(VaultStore.standardized("/Users/zak/./Notes") == nil)
        #expect(VaultStore.standardized("/private/var/folders/x") == nil)
        for odd in ["/", "/a//b", "/a/./b", "/a/../b", "/a/", "/a/.", "/a/.."] {
            #expect(VaultStore.standardized(odd) == nil, "\(odd)")
        }
        for plain in ["/a/.b", "/a/..b", "/a/.../b", "/a/b.", "/a/b..c"] {
            #expect(VaultStore.standardized(plain) == plain, "\(plain)")
        }
    }
}

/// Audit N3 (8 November): a move says which images could not come along.
@Suite struct MoveImagesTests {
    @Test func anImageThatCannotBeCarriedIsReported() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let other = try store.createBase(named: "Other")
        let assets = store.inboxURL.appendingPathComponent(".assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try Data("pic".utf8).write(to: assets.appendingPathComponent("pic.png"))
        let note = try store.createNote(inBase: store.inboxURL, title: "Photo")
        try store.writeNote(Note(body: "![](.assets/pic.png)"), at: note)
        // The new base's images folder can't be made: a file is in its way.
        try Data().write(to: other.appendingPathComponent(".assets"))
        let moved = try store.moveItem(note, toBase: other)
        #expect(moved.imagesLeft == ["Inbox/.assets/pic.png"])
        #expect(FileIO.exists(assets.appendingPathComponent("pic.png")))

        // Carried as usual, nothing to report.
        try FileManager.default.removeItem(at: other.appendingPathComponent(".assets"))
        let back = try store.moveItem(moved.url, toBase: store.inboxURL)
        let again = try store.moveItem(back.url, toBase: other)
        #expect(again.imagesLeft.isEmpty)
    }

    /// A cover's image still in iCloud is listed by its own name, so
    /// `[[cover.png]]` finds it before it comes down.
    @Test func imagesStillInICloudAreFoundByName() throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("Vault"))
        let attachments = store.inboxURL.appendingPathComponent("Pictures")
        try FileIO.createDirectory(attachments)
        try FileIO.write(Data([0]), to: attachments.appendingPathComponent(".Cover.PNG.icloud"))
        try FileIO.write(Data([0]), to: attachments.appendingPathComponent("here.jpg"))
        let files = store.imageFilesByName()
        #expect(files["cover.png"]?.lastPathComponent == "Cover.PNG")
        #expect(files["here.jpg"] != nil)
        #expect(files[".cover.png.icloud"] == nil)
    }
}
