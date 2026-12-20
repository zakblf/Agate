import Testing
@testable import VaultKit

@Suite struct MarkdownTableTextTests {
    @Test func readsAndWritesATable() throws {
        let table = try #require(MarkdownTableText(markdown: """
            | Name | Year | Score |
            | :--- | :-: | ---: |
            | **Dune** | 1965 | 5 |
            | A \\| B | 1951 |
            """))
        #expect(table.header == ["Name", "Year", "Score"])
        #expect(table.alignments == [.left, .center, .right])
        #expect(table.rows == [["**Dune**", "1965", "5"], ["A | B", "1951", ""]])
        #expect(table.markdown == """
            | Name | Year | Score |
            | :--- | :---: | ---: |
            | **Dune** | 1965 | 5 |
            | A \\| B | 1951 |  |
            """)
        // Written back, it reads the same.
        #expect(MarkdownTableText(markdown: table.markdown) == table)
    }

    @Test func readsAShortLineOfDashes() throws {
        let table = try #require(MarkdownTableText(markdown: "|A|B|\n|-|:--|\n|1|2|"))
        #expect(table.header == ["A", "B"])
        #expect(table.alignments == [.none, .left])
        #expect(table.rows == [["1", "2"]])
    }

    @Test func refusesTextWithoutALineOfDashes() {
        #expect(MarkdownTableText(markdown: "| a | b |\n| c | d |") == nil)
        #expect(MarkdownTableText(markdown: "| a | b |") == nil)
    }

    @Test func editsCellsRowsAndColumns() throws {
        var table = try #require(MarkdownTableText(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |"))
        table.setCell(row: 0, column: 1, to: "Title")
        table.setCell(row: 1, column: 0, to: "one\ntwo")
        #expect(table.header == ["A", "Title"])
        #expect(table.cell(row: 1, column: 0) == "one two")

        table.insertRow(at: 1)
        table.setCell(row: 2, column: 1, to: "x")
        #expect(table.rows == [["one two", "2"], ["", "x"]])

        table.insertColumn(at: 1)
        #expect(table.header == ["A", "", "Title"])
        #expect(table.rows[1] == ["", "", "x"])
        #expect(table.alignments.count == 3)

        table.removeColumn(at: 0)
        table.removeRow(at: 0)
        #expect(table.markdown == "| | Title |\n| --- | --- |\n|  | x |".replacingOccurrences(of: "| |", with: "|  |"))

        // The last column stays.
        table.removeColumn(at: 0)
        table.removeColumn(at: 0)
        #expect(table.columnCount == 1)
    }
}
