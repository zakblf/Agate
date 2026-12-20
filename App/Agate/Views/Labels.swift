import Foundation
import VaultKit

// How the app names and draws VaultKit's types: one symbol and one label
// for each, used by every view and menu.

extension FieldDefinition {
    /// The symbol drawn next to the field's name.
    var symbol: String { id == "title" ? "textformat" : type.symbol }
}

extension ViewType {
    var symbol: String {
        switch self {
        case .list: "list.bullet"
        case .table: "tablecells"
        case .cards: "square.grid.2x2"
        }
    }
}

extension ViewConfig {
    /// What the view is drawn with: the icon picked for it, or its
    /// layout's symbol.
    var iconChoice: IconChoice { IconChoice(icon) ?? .symbol(type.symbol) }

    /// A symbol, for what cannot draw an emoji: the one picked, or the
    /// layout's.
    var symbol: String {
        if case .symbol(let name) = iconChoice { name } else { type.symbol }
    }
}

extension ItemKind {
    var symbol: String {
        switch self {
        case .note: "doc.text"
        case .pdf: "doc.richtext"
        case .image: "photo"
        case .locked: "lock.doc"
        }
    }
}

extension Date {
    /// "Today 08:32" or "03/12/2025 22:42".
    @MainActor
    var listLabel: String {
        DateLabels.list.label(self) { date in
            let time = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            if Calendar.current.isDateInToday(date) {
                return String(localized: "Today \(time)")
            }
            return date.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year()) + " " + time
        }
    }

    /// As Mail puts it beside a message: "08:32" today, "Yesterday", "8 Oct"
    /// this year, else "8 Oct 2025".
    @MainActor
    var compactLabel: String {
        DateLabels.compact.label(self) { date in
            let calendar = Calendar.current
            if calendar.isDateInToday(date) {
                return date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            }
            if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
            if calendar.isDate(date, equalTo: Date(), toGranularity: .year) {
                return date.formatted(.dateTime.day().month(.abbreviated))
            }
            return date.formatted(.dateTime.day().month(.abbreviated).year())
        }
    }

    /// "4 Oct 2026".
    @MainActor
    var shortLabel: String {
        DateLabels.short.label(self) { $0.formatted(.dateTime.day().month(.abbreviated).year()) }
    }
}

/// The labels of dates already shown: cells draw them again on each
/// redraw, and formatting a date costs more than the rest of a cell.
@MainActor
private final class DateLabels {
    static let list = DateLabels()
    static let short = DateLabels()
    static let compact = DateLabels()

    private var labels: [Date: String] = [:]
    /// The day the labels were made on, as "Today" changes at midnight.
    private var day = Calendar.current.startOfDay(for: Date())

    func label(_ date: Date, make: (Date) -> String) -> String {
        let today = Calendar.current.startOfDay(for: Date())
        if today != day {
            day = today
            labels = [:]
        }
        if let label = labels[date] { return label }
        if labels.count > 20_000 { labels = [:] }
        let label = make(date)
        labels[date] = label
        return label
    }
}
