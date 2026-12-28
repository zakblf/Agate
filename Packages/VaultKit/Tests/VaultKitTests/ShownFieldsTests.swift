import Foundation
import Testing
@testable import VaultKit

struct ShownFieldsTests {
    let config = BaseConfig(fields: [
        FieldDefinition(id: "author", name: "Author", type: .text),
        FieldDefinition(id: "status", name: "Status", type: .select, options: ["To read", "Read"]),
        FieldDefinition(id: "cover", name: "Cover", type: .image),
        FieldDefinition(id: "rating", name: "Rating", type: .rating),
    ])

    @Test func aValueWithNoFieldKeepsItsShape() {
        let types = [PropertyValue.list(["a"]), .bool(true), .number(5), .text("5"), .raw("a:\n  b: 1\n")]
            .map { Property(key: "extra", value: $0).impliedField.type }
        #expect(types == [.multiSelect, .checkbox, .number, .text, .text])
    }

    @Test func aRatingIsAlwaysAFewStars() {
        // What a note, or a page saved from the web, can hold.
        let numbers = ["nan", "inf", "-inf", "1e30", "-3", "3.9", "4", "words"]
        #expect(numbers.map { PropertyValue.text($0).stars } == [0, 0, 0, 10, 0, 3, 4, 0])
        #expect(ViewEngine.typedValue("nan", for: FieldDefinition(id: "n", name: "N", type: .number)) == .text("nan"))
        func count(_ max: Int?) -> Int { FieldDefinition(id: "r", name: "R", type: .rating, max: max).starCount }
        #expect([nil, 0, -4, 7, 1_000_000].map(count) == [5, 1, 1, 7, 10])
    }

    @Test func aBlankValueShowsAsEmpty() {
        #expect(PropertyValue.isBlank(nil) && PropertyValue.isBlank(.null) && PropertyValue.isBlank(.text("  ")) && PropertyValue.isBlank(.list([])))
        #expect(!PropertyValue.isBlank(.bool(false)) && !PropertyValue.isBlank(.number(0)) && !PropertyValue.isBlank(.raw("a: 1")))
    }

    @Test func eachLayoutShowsItsDefaults() {
        #expect(ShownFields.ids(for: ViewConfig(id: "l", name: "L", type: .list), config: config) == ["modified"])
        #expect(ShownFields.ids(for: ViewConfig(id: "t", name: "T", type: .table), config: config) == ["author", "status", "rating"])
        var cards = ViewConfig(id: "k", name: "K", type: .cards)
        cards.cover = "cover"
        #expect(ShownFields.ids(for: cards, config: config) == ["@content", "author", "status", "rating"])
        // The board's columns are not repeated on its cards.
        #expect(ShownFields.ids(for: ViewConfig(id: "b", name: "B", type: .cards, groupBy: "status"), config: config) == ["@content", "author", "cover", "rating"])
    }

    @Test func theTitleIsNeverAShownField() {
        var view = ViewConfig(id: "t", name: "T", type: .table)
        view.show = ["title", "author"]
        #expect(ShownFields.ids(for: view, config: config) == ["author"])
    }

    @Test func theTextOfCardsMovesAndHidesAsAField() {
        var view = ViewConfig(id: "c", name: "C", type: .cards, show: ["author", "status"])
        #expect(ShownFields.fields(for: view, config: config).map(\.name) == ["Content", "Author", "Status"])
        view.setShown(["author", "@content"])
        #expect(ShownFields.ids(for: view, config: config) == ["author", "@content"] && view.showsContent == nil)
        // Hidden, as builds that do not list it read it.
        view.toggleShown("@content", config: config)
        #expect(ShownFields.ids(for: view, config: config) == ["author"] && view.showsContent == false)
        #expect(ShownFields.hidden(for: view, config: config).map(\.id) == ["@content", "status", "cover", "rating", "created", "modified"])
        view.toggleShown("@content", config: config)
        #expect(ShownFields.ids(for: view, config: config) == ["author", "@content"])
        // Only cards have room for it.
        view.type = .table
        #expect(ShownFields.ids(for: view, config: config) == ["author"])
        #expect(!ShownFields.hidden(for: view, config: config).contains(ShownFields.content))
    }

    @Test func togglingAFieldStartsFromWhatTheViewShows() {
        var view = ViewConfig(id: "t", name: "T", type: .table)
        view.toggleShown("status", config: config)
        #expect(view.show == ["author", "rating"])
        view.toggleShown("modified", config: config)
        #expect(view.show == ["author", "rating", "modified"])
    }
}
