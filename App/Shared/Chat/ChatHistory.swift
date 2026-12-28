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

    /// The hour of today's and yesterday's, the day of the week's, the date
    /// of the others.
    static func time(of date: Date, now: Date = Date()) -> String {
        switch date.days(until: now) {
        case ...1: date.formatted(date: .omitted, time: .shortened)
        case ...6: date.formatted(.dateTime.weekday(.wide))
        default: date.formatted(.dateTime.day().month(.abbreviated))
        }
    }
}
