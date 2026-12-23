import SwiftUI
import VaultKit

/// What a chat offers in a list: a right click, or a long press.
struct ChatMenu: View {
    @Environment(ChatHost.self) private var host
    let conversation: ChatConversation

    var body: some View {
        Button(String(localized: "Save as Note"), systemImage: "doc.text") { host.saveAsNote(conversation) }
        Button(String(localized: "Delete Chat"), systemImage: "trash", role: .destructive) { host.deleteChat(conversation) }
    }
}
