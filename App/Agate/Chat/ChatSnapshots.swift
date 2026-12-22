import AppKit
import SwiftUI
import VaultKit

#if DEBUG || SCRIPTED_RUNS
/// The chat's screenshots (`AGATE_SNAPSHOT_CHAT`): the card empty, the
/// panes of Settings, a conversation with changes to review, in light and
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

        // Settings, the AI pane page by page, in a window as the app's.
        await captureSettings("settings-4-ai-empty", SettingsView(pane: .ai), model: model, output: output)
        let reference = previewModels()
        await captureSettings("settings-1-general", SettingsView(), model: model, output: output)
        await captureSettings("settings-5-ai", SettingsView(pane: .ai), model: model, output: output)
        await captureSettings("settings-7-ai-add", SettingsView(pane: .ai, aiPage: .add), model: model, output: output)
        await captureSettings("settings-8-ai-key", SettingsView(pane: .ai, aiPage: .form("openai")), model: model, output: output)
        await captureSettings("settings-9-ai-source", SettingsView(pane: .ai, aiPage: .source("anthropic")), model: model, output: output)
        await captureSettings("settings-10-ai-other-apps", SettingsView(pane: .ai, aiPage: .otherApps), model: model, output: output)
        settings.isOn = false
        await captureSettings("settings-6-ai-off", SettingsView(pane: .ai), model: model, output: output)
        settings.isOn = true

        try? await Task.sleep(for: .seconds(1))
        capture(window, to: output.appendingPathComponent("chat-5-suggestions.png"))
        NSApp.appearance = NSAppearance(named: .darkAqua)
        await captureSettings("settings-11-ai-dark", SettingsView(pane: .ai), model: model, output: output)
        await captureSettings("settings-12-ai-add-dark", SettingsView(pane: .ai, aiPage: .add), model: model, output: output)
        capture(window, to: output.appendingPathComponent("chat-12-suggestions-dark.png"))
        windowModel.isChatWide = true
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("chat-13-empty-page-dark.png"))
        windowModel.isChatWide = false
        NSApp.appearance = NSAppearance(named: .aqua)
        try? await Task.sleep(for: .seconds(1))

        let (conversation, changes) = sampleChat(model: reference)
        windowModel.chat.preview(conversation, pending: changes)
        model.chats?.save(conversation)
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("chat-6-changes.png"))
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("chat-7-changes-dark.png"))
        windowModel.isChatWide = true
        try? await Task.sleep(for: .seconds(2))
        capture(window, to: output.appendingPathComponent("chat-11-page-dark.png"))
        NSApp.appearance = NSAppearance(named: .aqua)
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

    /// Providers and an agent, as if the person had added them; the model
    /// picked among theirs.
    static func previewModels() -> ChatModelRef {
        let anthropic = ChatProvider.presets[0]
        let ollama = ChatProvider(id: "custom-preview", name: "Ollama", format: .openAI,
                                  baseURL: URL(string: "http://localhost:11434/v1")!, needsKey: false)
        let opus = ChatModelInfo(id: "claude-opus-5-6", name: "Claude Opus 5.6")
        let reference = ChatModelRef(provider: anthropic.id, model: opus.id)
        AISettings.shared.preview(
            providers: [anthropic, ollama], agents: [.claudeCode],
            models: [anthropic.id: [opus, ChatModelInfo(id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6"),
                                    ChatModelInfo(id: "claude-haiku-5-5", name: "Claude Haiku 5.5")],
                     ollama.id: [ChatModelInfo(id: "llama4"), ChatModelInfo(id: "qwen3")]],
            model: reference)
        return reference
    }

    private static func captureSettings(_ name: String, _ view: SettingsView, model: AppModel, output: URL) async {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 560),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.contentView = NSHostingView(rootView: view.environment(model))
        window.orderFront(nil)
        try? await Task.sleep(for: .seconds(1.5))
        capture(window, to: output.appendingPathComponent(name + ".png"))
        window.orderOut(nil)
    }

    /// A question about the Reads table, the tools the answer used, and two
    /// changes to review.
    static func sampleChat(model: ChatModelRef) -> (ChatConversation, [ProposedChange]) {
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
