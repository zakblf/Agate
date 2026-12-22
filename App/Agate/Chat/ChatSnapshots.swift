import AppKit
import SwiftUI
import VaultKit

#if DEBUG || SCRIPTED_RUNS
/// The chat's screenshots (`AGATE_SNAPSHOT_CHAT`): the card empty, Settings
/// › AI on and off, a conversation with changes to review, in light and
/// dark, as a page, and the window with AI off. Nothing is asked of a model: the chat
/// is filled as it would be.
extension SnapshotMode {
    static func captureChat(_ window: NSWindow, windowModel: WindowModel, model: AppModel, output: URL) async {
        let settings = AISettings.shared
        settings.isOn = true
        settings.preview(providers: [], agents: [], models: [:], model: nil)
        settings.isPreview = false
        model.selectedBaseID = "Reads"
        model.selectView("table")
        windowModel.isChatVisible = true
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("chat-1-empty.png"))

        // Settings › AI, in its own window as the app's.
        SettingsRoute.shared.pane = .ai
        let settingsWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 560),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        settingsWindow.isReleasedWhenClosed = false
        settingsWindow.titlebarAppearsTransparent = true
        settingsWindow.contentView = NSHostingView(rootView: SettingsView().environment(model))
        settingsWindow.orderFront(nil)
        try? await Task.sleep(for: .seconds(2))
        capture(settingsWindow, to: output.appendingPathComponent("chat-2-settings-empty.png"))
        let anthropic = ChatProvider.presets[0]
        let ollama = ChatProvider(id: "custom-preview", name: "Ollama", format: .openAI,
                                  baseURL: URL(string: "http://localhost:11434/v1")!, needsKey: false)
        let opus = ChatModelInfo(id: "claude-opus-5-6", name: "Claude Opus 5.6")
        settings.preview(
            providers: [anthropic, ollama], agents: [.claudeCode],
            models: [anthropic.id: [opus, ChatModelInfo(id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6"),
                                    ChatModelInfo(id: "claude-haiku-5-5", name: "Claude Haiku 5.5")],
                     ollama.id: [ChatModelInfo(id: "llama4"), ChatModelInfo(id: "qwen3")]],
            model: ChatModelRef(provider: anthropic.id, model: opus.id))
        try? await Task.sleep(for: .seconds(1))
        capture(settingsWindow, to: output.appendingPathComponent("chat-3-settings.png"))
        settings.isOn = false
        try? await Task.sleep(for: .seconds(1))
        capture(settingsWindow, to: output.appendingPathComponent("chat-4-settings-off.png"))
        settings.isOn = true
        settingsWindow.orderOut(nil)

        try? await Task.sleep(for: .seconds(1))
        capture(window, to: output.appendingPathComponent("chat-5-suggestions.png"))

        let (conversation, changes) = sampleChat(model: ChatModelRef(provider: anthropic.id, model: opus.id))
        windowModel.chat.preview(conversation, pending: changes)
        model.chats?.save(conversation)
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("chat-6-changes.png"))
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("chat-7-changes-dark.png"))
        NSApp.appearance = NSAppearance(named: .aqua)
        windowModel.isChatWide = true
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("chat-10-page.png"))
        windowModel.isChatWide = false

        var answered = conversation
        answered.messages.append(ChatMessage(role: .assistant, blocks: [.text(
            "Done: **Dune** and **Foundation** are now Reading, next to [[Project Hail Mary]] and [[The Three-Body Problem]].")]))
        windowModel.chat.preview(answered, draft: "Which of them is the shortest?")
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("chat-8-answered.png"))

        settings.isOn = false
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("chat-9-ai-off.png"))
        settings.isOn = true
        model.chats?.delete(conversation.id)
    }

    /// A question about the Reads table, the tools the answer used, and two
    /// changes to review.
    private static func sampleChat(model: ChatModelRef) -> (ChatConversation, [ProposedChange]) {
        let list = ChatToolCall(id: "call-1", name: "query_view", arguments: ["base": "Reads", "view": "table"])
        let dune = ChatToolCall(id: "call-2", name: "update_note", arguments: ["path": "Reads/Dune.md", "properties": ["status": "Reading"]])
        let foundation = ChatToolCall(id: "call-3", name: "update_note", arguments: ["path": "Reads/Foundation.md", "properties": ["status": "Reading"]])
        let conversation = ChatConversation(model: model, messages: [
            ChatMessage(role: .user, blocks: [.text("I'm reading Dune and Foundation again. Which books am I reading now? Put those two in Reading too.")],
                        context: "The person is looking at the base “Reads”, in its view “Table”."),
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
