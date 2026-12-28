import Foundation
import Testing
@testable import VaultKit

/// Random chains of operations on a vault (create notes with or without
/// images, edit, rename, move, lock, unlock, trash then put back, and PDFs
/// tagged, locked, renamed and moved): after each step, no text, image or
/// PDF value is lost. A few chains run by default; `AGATE_FUZZ_SEEDS=200
/// swift test --filter Invariants` runs more.
@Suite struct InvariantsTests {
    static let seeds = Array(1...(Int(ProcessInfo.processInfo.environment["AGATE_FUZZ_SEEDS"] ?? "") ?? 5))

    struct RNG: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state }
    }
    struct NoteModel {
        var url: URL
        var marker: String
        var image: String?      // content expected for the note's image
        var lock: Unlocked?     // set while locked
    }
    struct PDFModel { var url: URL; var tag: String; var lock: Unlocked? }

    @Test(arguments: seeds) func randomChainsLoseNothing(seed: Int) throws {
        var rng = RNG(state: UInt64(seed) &* 7919)
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let bases = [store.inboxURL, try store.createBase(named: "B2"), try store.createBase(named: "B3")]
        let vaultKey = VaultKey()
        var notes: [NoteModel] = []
        var pdfs: [PDFModel] = []
        var counter = 0
        var log: [String] = []

        func imageRef(of body: String) -> String? {
            guard let r = body.range(of: "![](") else { return nil }
            let rest = body[r.upperBound...]
            guard let end = rest.firstIndex(of: ")") else { return nil }
            return String(rest[..<end]).removingPercentEncoding
        }
        func check() throws {
            for n in notes where n.lock == nil {
                let body = try store.readNote(at: n.url).body
                #expect(body.contains(n.marker), "seed \(seed) text lost in \(n.url.lastPathComponent) after \(log.suffix(3))")
                if let expected = n.image {
                    let ref = imageRef(of: body)
                    let data = ref.flatMap { try? String(contentsOf: n.url.deletingLastPathComponent().appendingPathComponent($0), encoding: .utf8) }
                    #expect(data == expected, "seed \(seed) image lost for \(n.url.lastPathComponent) ref \(ref ?? "nil") after \(log.suffix(3))")
                }
            }
            // A locked note opens with its key and holds its text.
            for n in notes {
                guard let lock = n.lock else { continue }
                var keyring = Keyring()
                keyring.insert(lock.key, for: lock.id)
                let opened = try store.readNote(at: n.url).opened(with: keyring)
                #expect(opened?.body.contains(n.marker) == true, "seed \(seed) locked text lost in \(n.url.lastPathComponent) after \(log.suffix(3))")
            }
            for p in pdfs where p.lock == nil {
                let tags = try store.baseConfig(at: p.url.deletingLastPathComponent()).files[p.url.lastPathComponent]?.tags
                #expect(tags == [p.tag], "seed \(seed) PDF values lost for \(p.url.lastPathComponent) after \(log.suffix(3))")
            }
        }

        for _ in 0..<120 {
            counter += 1
            let op = Int.random(in: 0..<12, using: &rng)
            let base = bases.randomElement(using: &rng)!
            switch op {
            case 0, 1: // new note, often with an image, sometimes a shared name
                let marker = "text-\(counter)"
                let url = try store.createNote(inBase: base, title: ["Dune", "Note \(counter)", "Shared"].randomElement(using: &rng)!)
                var body = marker
                var image: String?
                if Bool.random(using: &rng) {
                    let name = Bool.random(using: &rng) ? "photo.png" : "img-\(counter).png"
                    let path = base.appendingPathComponent(".assets/\(name)")
                    if !FileIO.exists(path) {
                        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try Data("IMG-\(counter)".utf8).write(to: path)
                    }
                    image = try String(contentsOf: path, encoding: .utf8)
                    body += "\n![](.assets/\(name))"
                }
                try store.writeNote(Note(body: body), at: url)
                notes.append(NoteModel(url: url, marker: marker, image: image))
                log.append("create \(url.lastPathComponent)")
            case 2: // edit
                guard let i = notes.indices.filter({ notes[$0].lock == nil }).randomElement(using: &rng) else { continue }
                var note = try store.readNote(at: notes[i].url)
                note.body += "\nedit-\(counter)"
                try store.writeNote(note, at: notes[i].url)
                log.append("edit \(notes[i].url.lastPathComponent)")
            case 3: // rename
                guard let i = notes.indices.filter({ notes[$0].lock == nil }).randomElement(using: &rng) else { continue }
                // A name already taken in the base is refused, as it should be.
                guard let new = try? store.renameNote(at: notes[i].url, to: ["Dune", "Arrakis \(counter)", "Shared"].randomElement(using: &rng)!) else { continue }
                log.append("rename \(notes[i].url.lastPathComponent) -> \(new.lastPathComponent)")
                notes[i].url = new
            case 4: // move
                guard let i = notes.indices.filter({ notes[$0].lock == nil }).randomElement(using: &rng),
                      notes[i].url.deletingLastPathComponent().standardizedFileURL != base.standardizedFileURL else { continue }
                let new = try store.move(notes[i].url, toBase: base)
                log.append("move \(notes[i].url.lastPathComponent) -> \(base.lastPathComponent)")
                notes[i].url = new
            case 5: // lock
                guard let i = notes.indices.filter({ notes[$0].lock == nil }).randomElement(using: &rng) else { continue }
                notes[i].lock = try Locker(store: store, key: vaultKey).lockItem(at: notes[i].url)
                notes[i].url = notes[i].lock!.url
                log.append("lock \(notes[i].url.lastPathComponent)")
            case 6: // unlock
                guard let i = notes.indices.filter({ notes[$0].lock != nil }).randomElement(using: &rng), let lock = notes[i].lock else { continue }
                try Locker(store: store, key: lock.key).unlockNote(at: notes[i].url)
                notes[i].lock = nil
                log.append("unlock \(notes[i].url.lastPathComponent)")
            case 7: // delete, then put back
                guard let i = notes.indices.filter({ notes[$0].lock == nil }).randomElement(using: &rng) else { continue }
                let aside = try store.setAside(notes[i].url)
                notes[i].url = try store.putBack(aside, at: notes[i].url)
                log.append("trash+undo \(notes[i].url.lastPathComponent)")
            case 8: // new tagged PDF
                let url = store.uniqueFileURL(in: base, title: "Doc \(counter)", extension: "pdf")
                try Data("%PDF-\(counter)".utf8).write(to: url)
                let tag = "t-\(counter)"
                try store.updateProperties(at: url) { $0.tags = [tag] }
                pdfs.append(PDFModel(url: url, tag: tag))
                log.append("pdf \(url.lastPathComponent)")
            case 9: // lock or unlock a PDF
                guard let i = pdfs.indices.randomElement(using: &rng) else { continue }
                if let lock = pdfs[i].lock {
                    pdfs[i].url = try Locker(store: store, key: lock.key).unlockItem(at: pdfs[i].url)
                    pdfs[i].lock = nil
                    log.append("unlock pdf \(pdfs[i].url.lastPathComponent)")
                } else {
                    pdfs[i].lock = try Locker(store: store, key: vaultKey).lockItem(at: pdfs[i].url)
                    pdfs[i].url = pdfs[i].lock!.url
                    log.append("lock pdf \(pdfs[i].url.lastPathComponent)")
                }
            case 10: // rename a PDF, locked or not
                guard let i = pdfs.indices.randomElement(using: &rng) else { continue }
                let title = "Renamed \(counter)"
                pdfs[i].url = pdfs[i].lock != nil
                    ? try Locker.renameLockedFile(at: pdfs[i].url, to: title)
                    : try store.renameNote(at: pdfs[i].url, to: title)
                if pdfs[i].lock != nil { pdfs[i].lock!.url = pdfs[i].url }
                log.append("rename pdf -> \(pdfs[i].url.lastPathComponent)")
            default: // move a PDF, locked or not
                guard let i = pdfs.indices.randomElement(using: &rng),
                      pdfs[i].url.deletingLastPathComponent().standardizedFileURL != base.standardizedFileURL else { continue }
                pdfs[i].url = try store.move(pdfs[i].url, toBase: base)
                if pdfs[i].lock != nil { pdfs[i].lock!.url = pdfs[i].url }
                log.append("move pdf -> \(base.lastPathComponent)/\(pdfs[i].url.lastPathComponent)")
            }
            try check()
        }
        // Everything unlocked at the end is whole too.
        for i in notes.indices where notes[i].lock != nil {
            try Locker(store: store, key: notes[i].lock!.key).unlockNote(at: notes[i].url)
            notes[i].lock = nil
        }
        for i in pdfs.indices where pdfs[i].lock != nil {
            pdfs[i].url = try Locker(store: store, key: pdfs[i].lock!.key).unlockItem(at: pdfs[i].url)
            pdfs[i].lock = nil
        }
        log.append("unlock all")
        try check()
    }
}
