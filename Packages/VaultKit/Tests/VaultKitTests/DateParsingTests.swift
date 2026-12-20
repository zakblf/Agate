import Foundation
import Testing
@testable import VaultKit

@Suite struct DateParsingTests {
    @Test func fastPathMatchesTheFormatters() {
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime]
        let day = ISO8601DateFormatter()
        day.formatOptions = [.withFullDate]
        day.timeZone = .current
        for text in ["2026-10-07T14:30:00+02:00", "2026-01-31T00:00:00Z", "1999-12-31T23:59:59-05:30", "2024-02-29T12:00:00Z"] {
            #expect(DateParsing.fastParse(text) == full.date(from: text), "\(text)")
        }
        for text in ["2026-10-07", "2024-02-29", "2026-03-29", "1970-01-01", "2026-12-31"] {
            #expect(DateParsing.fastParse(text) == day.date(from: text), "\(text)")
        }
    }

    @Test func otherShapesFallBackToTheFormatters() {
        #expect(DateParsing.fastParse("2026-10-07T14:30:00.250Z") == nil)
        #expect(DateParsing.parse("2026-10-07T14:30:00.250Z") != nil)
        #expect(DateParsing.parse("next week") == nil)
        #expect(DateParsing.parse("2026-13-01") == nil)
    }

    @Test func formatReadsBack() {
        let now = Date(timeIntervalSince1970: 1_791_000_000)
        #expect(DateParsing.parse(DateParsing.format(now)) == now)
    }
}
