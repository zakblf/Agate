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

    @Test func eachLayoutShowsItsDefaults() {
        #expect(ShownFields.ids(for: ViewConfig(id: "l", name: "L", type: .list), config: config) == ["modified"])
        #expect(ShownFields.ids(for: ViewConfig(id: "t", name: "T", type: .table), config: config) == ["author", "status", "cover", "rating"])
        var cards = ViewConfig(id: "k", name: "K", type: .cards)
        cards.cover = "cover"
        #expect(ShownFields.ids(for: cards, config: config) == ["author", "status", "rating"])
        // The board's columns are not repeated on its cards.
        #expect(ShownFields.ids(for: ViewConfig(id: "b", name: "B", type: .cards, groupBy: "status"), config: config) == ["author", "cover", "rating"])
    }

    @Test func theTitleIsNeverAShownField() {
        var view = ViewConfig(id: "t", name: "T", type: .table)
        view.show = ["title", "author"]
        #expect(ShownFields.ids(for: view, config: config) == ["author"])
    }

    @Test func togglingAFieldStartsFromWhatTheViewShows() {
        var view = ViewConfig(id: "t", name: "T", type: .table)
        view.toggleShown("status", config: config)
        #expect(view.show == ["author", "cover", "rating"])
        view.toggleShown("modified", config: config)
        #expect(view.show == ["author", "cover", "rating", "modified"])
    }
}
