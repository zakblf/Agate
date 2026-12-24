import Foundation
import Testing
@testable import VaultKit

/// What both apps' Options show, from one place.
@Suite struct ViewOptionsTests {
    let config = BaseConfig(fields: [
        FieldDefinition(id: "status", name: "Status", type: .select, options: ["To read", "Read"]),
        FieldDefinition(id: "due", name: "Due", type: .date),
        FieldDefinition(id: "done", name: "Done", type: .checkbox),
        FieldDefinition(id: "cover", name: "Cover", type: .image),
    ])

    @Test func sortSummaryNamesTheFirstFieldAndCountsTheOthers() {
        var view = ViewConfig(id: "v", name: "Table", type: .table)
        #expect(view.sortSummary(in: config) == nil)
        view.sort = ViewConfig.defaultList.sort
        #expect(!view.hasCustomSort)
        #expect(view.sortSummary(in: config) == nil)
        view.sort = [SortRule(field: "due", dir: .asc)]
        #expect(view.sortSummary(in: config) == "Due")
        view.sort = [SortRule(field: "due", dir: .asc), SortRule(field: "status", dir: .desc)]
        #expect(view.sortSummary(in: config) == "Due +1")
    }

    @Test func filterSummarySaysTheOneFilterOrHowMany() {
        var view = ViewConfig(id: "v", name: "Table", type: .table)
        #expect(view.filterSummary(in: config) == nil)
        view.filter = [FilterRule(field: "status", op: .is, value: "Read")]
        #expect(view.filterSummary(in: config) == "Status: Read")
        view.filter = [FilterRule(field: "status", op: .isNot, value: "Read")]
        #expect(view.filterSummary(in: config) == "Status is not Read")
        view.filter = [FilterRule(field: "due", op: .isEmpty)]
        #expect(view.filterSummary(in: config) == "Due is empty")
        view.filter = [FilterRule(field: "status", op: .is, value: " ")]
        #expect(view.filterSummary(in: config) == "Status is")
        view.filter = [FilterRule(field: "due", op: .isEmpty), FilterRule(field: "done", op: .is, value: "true")]
        #expect(view.filterSummary(in: config) == "2 filters")
    }

    @Test func aNewFilterTakesTheValueItMostLikelyWants() throws {
        let fields = config.fields
        let now = try #require(DateParsing.parse("2026-11-07"))
        #expect(FilterRule.new(for: fields[0], now: now) == FilterRule(field: "status", op: .is, value: "To read"))
        #expect(FilterRule.new(for: fields[1], now: now) == FilterRule(field: "due", op: .is, value: "2026-11-07"))
        #expect(FilterRule.new(for: fields[2], now: now) == FilterRule(field: "done", op: .is, value: "true"))
        #expect(FilterRule.Operator.available(for: .checkbox) == [.is, .isNot])
        #expect(FilterRule.Operator.available(for: .rating).contains(.before))
        #expect(!FilterRule.Operator.available(for: .text).contains(.before))
        #expect(!FilterRule.Operator.isEmpty.needsValue)
    }

    @Test func eachLayoutOffersItsFieldSettings() {
        #expect(ViewChoice.choices(for: .cards) == [.cover, .columns])
        var board = ViewConfig(id: "b", name: "Board", type: .cards)
        #expect(ViewChoice.columns.value(of: board, in: config) == "None")
        board.groupBy = "status"
        #expect(ViewChoice.columns.value(of: board, in: config) == "Status")
        #expect(ViewChoice.checkbox.value(of: board, in: config) == "None")
        #expect(ViewChoice.choices(for: .list) == [.cover, .checkbox, .group])
        #expect(ViewChoice.columns.types == [.select])
        #expect(!FieldType.choosable.contains(.link))
    }
}
