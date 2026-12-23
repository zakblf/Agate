import Foundation
import Observation
import VaultKit

/// Every chat of the vault: whether its list shows, and what is searched
/// in it.
@MainActor
@Observable
final class ChatHistory {
    private(set) var isShown = false
    var query = ""
    /// The row lit: under the pointer, or where the arrows are.
    var selection: UUID?
    /// The row the arrows went to last, for the list to scroll to it.
    private(set) var reached: UUID?

    func toggle() {
        isShown.toggle()
        query = ""
        selection = nil
    }

    func open() {
        if !isShown { toggle() }
    }

    func close() {
        if isShown { toggle() }
    }

    /// The chats with what is searched in their title or in what was said.
    func matches(in chats: [ChatConversation]) -> [ChatConversation] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return chats }
        return chats.filter { chat in
            chat.displayTitle.localizedStandardContains(text)
                || chat.messages.contains { $0.text.localizedStandardContains(text) }
        }
    }

    func move(_ step: Int, in chats: [ChatConversation]) {
        selection = chats.map(\.id).stepped(step, from: selection)
        reached = selection
    }

    /// The chats of one stretch of time, under its name.
    struct Section: Identifiable {
        let title: String
        var chats: [ChatConversation]
        var id: String { title }
    }

    /// `chats`, newest first, by day, then by week, month and year.
    static func sections(of chats: [ChatConversation], now: Date = Date()) -> [Section] {
        var sections: [Section] = []
        for chat in chats {
            let title = heading(for: chat.updated, now: now)
            if sections.last?.title == title {
                sections[sections.count - 1].chats.append(chat)
            } else {
                sections.append(Section(title: title, chats: [chat]))
            }
        }
        return sections
    }

    private static func heading(for date: Date, now: Date) -> String {
        let calendar = Calendar.current
        switch days(from: date, to: now) {
        case ...0: return String(localized: "Today")
        case 1: return String(localized: "Yesterday")
        case ...7: return String(localized: "Previous 7 Days")
        case ...30: return String(localized: "Previous 30 Days")
        default:
            return calendar.isDate(date, equalTo: now, toGranularity: .year)
                ? date.formatted(.dateTime.month(.wide)) : date.formatted(.dateTime.year())
        }
    }

    /// The hour of today's and yesterday's, the day of the week's, the date
    /// of the others.
    static func time(of date: Date, now: Date = Date()) -> String {
        switch days(from: date, to: now) {
        case ...1: date.formatted(date: .omitted, time: .shortened)
        case ...6: date.formatted(.dateTime.weekday(.wide))
        default: date.formatted(.dateTime.day().month(.abbreviated))
        }
    }

    private static func days(from date: Date, to now: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }
}
