import Foundation
import VaultKit

#if DEBUG || SCRIPTED_RUNS
/// Chats as they would have been had in the demo vault, for screenshots.
enum ChatSamples {
    /// Chats of the last days, for the list of them all.
    static func chats() -> [ChatConversation] {
        [(2, "Notes to file this week"), (12, "Compare Dune and Foundation"), (26, "Missing covers in Shows"),
         (31, "Fix spelling in Paris trip"), (80, "Budget by month"), (100, "Docker cheat sheet"),
         (290, "What to watch tonight")].map { hours, title in
            var chat = ChatConversation(title: title, messages: [ChatMessage(role: .user, blocks: [.text(title)])])
            chat.updated = Date(timeIntervalSinceNow: -Double(hours) * 3600)
            return chat
        }
    }

    /// A question about the Reads table, the tools the answer used, and two
    /// changes to review.
    static func chat(model: ChatModelRef) -> (ChatConversation, [ProposedChange]) {
        let list = ChatToolCall(id: "call-1", name: "query_view", arguments: ["base": "Reads", "view": "table"])
        let dune = ChatToolCall(id: "call-2", name: "update_note", arguments: ["path": "Reads/Dune.md", "properties": ["status": "Reading"]])
        let foundation = ChatToolCall(id: "call-3", name: "update_note", arguments: ["path": "Reads/Foundation.md", "properties": ["status": "Reading"]])
        let conversation = ChatConversation(model: model, messages: [
            ChatMessage(role: .user, blocks: [.text("@Reads I'm reading Dune and Foundation again. Which books am I reading now? Put those two in Reading too.")],
                        mentions: [ChatMention(id: "Reads", name: "Reads", isBase: true)]),
            ChatMessage(role: .assistant, blocks: [.toolCall(list)]),
            ChatMessage(role: .user, blocks: [.toolResult(ChatToolResult(callID: list.id, content: "{}"))]),
            ChatMessage(role: .assistant, blocks: [
                .text("You are reading [[Project Hail Mary]] by Andy Weir and [[The Three-Body Problem]] by Liu Cixin. **Dune** and **Foundation** are marked Done: here is the change to put them in Reading."),
                .toolCall(dune), .toolCall(foundation),
            ]),
        ])
        guard let update = AgateTools.definition(named: "update_note") else { return (conversation, []) }
        let changes = [dune, foundation].map { call in
            ProposedChange(call: call, definition: update, preview: .object([:]), before: ["properties": ["status": "Done"]])
        }
        return (conversation, changes)
    }
}
#endif
