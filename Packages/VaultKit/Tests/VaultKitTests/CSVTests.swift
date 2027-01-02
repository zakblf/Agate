import Foundation
import Testing
@testable import VaultKit

@Suite struct CSVTests {
    private func file(_ text: String) throws -> CSVFile { try CSVFile(Data(text.utf8)) }

    private func writing(_ values: [String], separator: Character = ",", isDayFirst: Bool = true) -> CSVWriting {
        CSVWriting(of: values, separator: separator, isDayFirst: isDayFirst)
    }

    /// What the columns become: `title`, `content`, `skipped`, or a field's type.
    private func targets(_ text: String, for config: BaseConfig? = nil) throws -> [String] {
        CSVColumn.columns(of: try file(text), for: config).map {
            if case .field(let field) = $0.target { field.type.rawValue } else { "\($0.target)" }
        }
    }

    // MARK: The file

    @Test func readsQuotesNewLinesAndSeparatorsInValues() throws {
        let csv = try file("Title,Review\r\n\"Dune, 1965\",\"He said \"\"read it\"\".\r\nI did.\"\r\nEmma,\r\n")
        #expect(csv.columns == ["Title", "Review"])
        #expect(csv.rows == [["Dune, 1965", "He said \"read it\".\r\nI did."], ["Emma", ""]])
    }

    @Test func findsTheSeparator() throws {
        #expect(try file("a,b\n1,2\n").separator == ",")
        #expect(try file("Titre;Prix\nDune;12,50\nEmma;8,00\n").separator == ";")
        #expect(try file("a\tb, c\n1\t2\n").separator == "\t")
        let told = try file("sep=;\nTitre;Prix\nDune;12,50\n")
        #expect(told.separator == ";" && told.columns == ["Titre", "Prix"] && told.rows.count == 1)
        #expect(try file("Title\nDune\nEmma").rows == [["Dune"], ["Emma"]])
    }

    @Test func readsOtherEncodings() throws {
        let text = "Titre;Été\nL’Étranger;oui\n"
        for (encoding, mark) in [(String.Encoding.utf8, [0xEF, 0xBB, 0xBF]), (.utf16LittleEndian, [0xFF, 0xFE]),
                                 (.utf16BigEndian, [0xFE, 0xFF]), (.windowsCP1252, [])] as [(String.Encoding, [UInt8])] {
            let csv = try CSVFile(Data(mark) + #require(text.data(using: encoding)))
            #expect(csv.columns == ["Titre", "Été"], "\(encoding)")
            #expect(csv.rows == [["L’Étranger", "oui"]], "\(encoding)")
        }
    }

    @Test func keepsUnevenLinesWhole() throws {
        let csv = try file("Title,,title,\nDune,x\n,,,\nEmma,y,z,,more,\n")
        #expect(csv.columns == ["Title", "Column 2", "title 2", "Column 4", "Column 5"])
        #expect(csv.rows == [["Dune", "x", "", "", ""], ["Emma", "y", "z", "", "more"]])
        #expect(throws: VaultError.emptyCSV) { try file("\n\n") }
    }

    // MARK: The columns

    @Test func guessesWhatColumnsBecome() throws {
        let text = """
            Titre;Auteur;Statut;Note;Date de lecture;Genres;Mon avis;Prix;Possédé;Site;ISBN;Vide
            Dune;Frank Herbert;Lu;4/5;14/03/2026;"SF; Classique";"Le désert.
            La foi.";12,50;oui;https://a.fr/1;9782266320481;
            Emma;Jane Austen;À lire;5/5;02/01/2026;Classique;;8,00;non;https://a.fr/2;9782266320482;
            1984;George Orwell;Lu;3/5;11/11/2025;SF;;7,10;oui;https://a.fr/3;9782266320483;

            """
        let columns = CSVColumn.columns(of: try file(text))
        #expect(try targets(text) == [
            "title", "text", "select", "rating", "date", "multiSelect", "content", "number", "checkbox", "url", "text", "skipped",
        ])
        #expect(columns[6].example == "Le désert. La foi.")
        guard case .field(let genres) = columns[5].target else { return #expect(Bool(false), "no field") }
        #expect(genres.id == "genres" && genres.options == ["SF", "Classique"])
        guard case .field(let read) = columns[4].target else { return #expect(Bool(false), "no field") }
        #expect(read.id == "date_de_lecture" && read.name == "Date de lecture")
    }

    @Test func takesTheFieldsOfABase() throws {
        let config = BaseConfig(fields: [
            FieldDefinition(id: "etat", name: "Statut", type: .select, options: ["Lu"]),
            FieldDefinition(id: "pages", name: "Length", type: .number),
        ], views: [])
        let columns = CSVColumn.columns(of: try file("Name,STATUT,Pages,Etat\nDune,Lu,412,neuf\n"), for: config)
        #expect(columns.map(\.target).prefix(3) == [.title, .field(config.fields[0]), .field(config.fields[1])])
        // Its field is taken already: a new one, with an id of its own.
        guard case .field(let other) = columns[3].target else { return #expect(Bool(false), "no field") }
        #expect(other.id == "etat_2")
    }

    @Test func findsATitleWithoutItsName() throws {
        #expect(try targets("Date,Film\n2026-01-01,Alien\n2026-01-02,Heat\n") == ["date", "title"])
        #expect(try targets("Name,Created time\nDune,\"March 14, 2026 6:30 PM\"\n") == ["title", "created"])
    }

    // MARK: The values

    @Test func readsDates() {
        let french = writing(["03/04/2026", "14/03/2026"])
        #expect(french.isDayFirst && !french.isDayFirstUnsure)
        #expect(french.value(of: "03/04/2026", as: .date) == .text("2026-04-03"))
        #expect(french.value(of: "3.4.26", as: .date) == .text("2026-04-03"))
        #expect(french.value(of: "14 mars 2026", as: .date) == .text("2026-03-14"))
        #expect(french.value(of: "1er août 2026", as: .date) == .text("2026-08-01"))
        #expect(french.value(of: "March 14, 2026", as: .date) == .text("2026-03-14"))
        #expect(french.value(of: "2026/03/14", as: .date) == .text("2026-03-14"))
        #expect(french.value(of: "2026-03-14", as: .date) == .text("2026-03-14"))
        #expect(french.value(of: "31/02/2026", as: .date) == nil)
        #expect(french.value(of: "soon", as: .date) == nil)

        let american = writing(["03/04/2026", "03/14/2026"])
        #expect(!american.isDayFirst && !american.isDayFirstUnsure)
        #expect(american.value(of: "03/04/2026", as: .date) == .text("2026-03-04"))

        var unsure = writing(["03/04/2026"], isDayFirst: false)
        #expect(!unsure.isDayFirst && unsure.isDayFirstUnsure)
        unsure.isDayFirst = true
        #expect(unsure.value(of: "03/04/2026", as: .date) == .text("2026-04-03"))
        #expect(!writing(["04/04/2026"]).isDayFirstUnsure)
    }

    @Test func readsTimes() throws {
        let writing = writing(["14/03/2026"])
        #expect(writing.value(of: "14/03/2026 00:00", as: .date) == .text("2026-03-14"))
        let day = try #require(DateParsing.parse("2026-03-14"))
        for text in ["14/03/2026 18:30", "2026-03-14T18:30:00", "2026-03-14 18:30", "March 14, 2026 6:30 PM", "14 mars 2026 à 18:30"] {
            let written = try #require(writing.value(of: text, as: .date)?.textValue, "\(text)")
            #expect(DateParsing.parse(written) == day.addingTimeInterval(18.5 * 3600), "\(text)")
        }
        #expect(writing.value(of: "14/03/2026 25:00", as: .date) == nil)
        // Whole already: kept as they are.
        for text in ["2026-03-14T18:30:00Z", "2026-03-14T18:30:00.000Z", "2026-03-14T18:30:00+02:00"] {
            #expect(writing.value(of: text, as: .date) == .text(text))
        }
    }

    @Test func readsNumbers() {
        let french = writing(["12,50", "1 234,5"])
        #expect(french.value(of: "12,50", as: .number) == .number(12.5))
        #expect(french.value(of: "1\u{202F}234,5", as: .number) == .number(1234.5))
        #expect(writing(["1.234,50"]).value(of: "1.234,50", as: .number) == .number(1234.5))
        let english = writing(["1,234.50", "1,234"])
        #expect(english.value(of: "1,234", as: .number) == .number(1234))
        #expect(english.value(of: "-3.25", as: .number) == .number(-3.25))
        #expect(writing(["1,234"], separator: ";").value(of: "1,234", as: .number) == .number(1.234))
        for code in ["0612345678", "+33612345678", "9782266320481", "12 rue", "1.2.3"] {
            #expect(english.value(of: code, as: .number) == nil, "\(code)")
        }
    }

    @Test func readsRatingsListsAndBoxes() {
        #expect(writing(["7/10", "9/10"]).stars == 10)
        let stars = writing(["★★★☆☆", "⭐️⭐️"])
        #expect(stars.stars == 5)
        #expect(stars.value(of: "★★★☆☆", as: .rating) == .number(3))
        #expect(stars.value(of: "⭐️⭐️", as: .rating) == .number(2))

        #expect(writing(["SF, Classic", "SF"]).value(of: "SF, Classic", as: .multiSelect) == .list(["SF", "Classic"]))
        // As many words in each: places, not lists.
        #expect(writing(["Paris, France", "Lyon, France"]).listMark == nil)
        // A name written backwards among others, one of them twice.
        #expect(writing(["Emily Brontë", "O'Brien, Flann", "Jane Austen", "Emily Brontë"]).listMark == nil)
        #expect(writing(["O'Brien, Flann", "O'Brien, Flann", "Emma"]).listMark == nil)
        #expect(writing(["A long text, with a comma, about this", "A long text"]).listMark == nil)

        let boxes = writing(["x"])
        #expect(boxes.value(of: "Oui", as: .checkbox) == .bool(true))
        #expect(boxes.value(of: "FALSE", as: .checkbox) == .bool(false))
        #expect(boxes.value(of: "✔️", as: .checkbox) == .bool(true))
        #expect(boxes.value(of: "maybe", as: .checkbox) == nil)
        #expect(boxes.value(of: "  ", as: .text) == nil)
    }
}
