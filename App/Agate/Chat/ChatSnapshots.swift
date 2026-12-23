import AppKit
import SwiftUI
import VaultKit

#if DEBUG || SCRIPTED_RUNS
/// The chat's screenshots (`AGATE_SNAPSHOT_CHAT`): the card empty, a name
/// being typed after “@”, the shortcuts and one being changed, a
/// conversation with changes to review, each in light and dark and as a
/// page, the AI pane of Settings and what it asks, and the window with AI
/// off. Nothing is asked of a model: the chat is
/// filled as it would be.
extension SnapshotMode {
    static func captureChat(_ window: NSWindow, windowModel: WindowModel, model: AppModel, output: URL) async {
        let settings = AISettings.shared
        settings.isOn = true
        settings.preview(providers: [], models: [:], model: nil)
        settings.previewApps([])
        settings.isPreview = false
        model.selectedBaseID = "Reads"
        model.selectView("table")
        windowModel.isChatVisible = true
        func shoot(_ name: String) async {
            try? await Task.sleep(for: .seconds(1.5))
            capture(window, to: output.appendingPathComponent(name + ".png"))
        }
        func sheet(_ name: String, _ view: some View) async {
            await captureView(name, view, size: NSSize(width: 420, height: 340), model: model, output: output)
        }
        func settingsPage(_ name: String, adding entry: SourceEntry? = nil, menu: String? = nil) async {
            await captureView(name, SettingsView(pane: .ai, aiEntry: entry, aiMenu: menu), size: NSSize(width: 700, height: 560), model: model, output: output)
        }
        for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            await shoot("chat-00-no-model-\(mode)")
            windowModel.isChatWide = true
            await shoot("chat-00-no-model-page-\(mode)")
            windowModel.isChatWide = false
            try? await Task.sleep(for: .seconds(1))
        }
        await settingsPage("settings-0-nothing")

        let reference = previewModels()
        let (conversation, changes) = sampleChat(model: reference)
        model.chats?.save(conversation)
        let others = sampleChats()
        others.forEach { model.chats?.save($0) }
        for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            await settingsPage("settings-1-\(mode)")
            await settingsPage("settings-2-add-key-\(mode)", adding: SourceEntry(.key(ChatProvider.presets[1])))
            for menu in ["app", "key", "server", "anthropic"] {
                await settingsPage("settings-8-menu-\(menu)-\(mode)", menu: menu)
            }
            await sheet("settings-3-find-\(mode)", FindAppsSheet())
            await sheet("settings-4-stop-\(mode)", StopFindingSheet())
            await settingsPage("settings-5-change-app-\(mode)", adding: SourceEntry(.app(.codex), isChanging: true))
            await settingsPage("settings-7-add-server-\(mode)", adding: .server(name: "LM Studio", address: URL(string: "http://localhost:1234/v1")!))

            windowModel.chat.startNew()
            await shoot("chat-1-empty-\(mode)")
            windowModel.isChatWide = true
            await shoot("chat-2-empty-page-\(mode)")
            windowModel.isChatWide = false
            try? await Task.sleep(for: .seconds(1))
            typeText("Compare @", in: window)
            await shoot("chat-3-mention-\(mode)")
            typeText("Compare @du", in: window)
            await shoot("chat-4-mention-typed-\(mode)")
            typeText("/", in: window)
            await shoot("chat-9-shortcuts-\(mode)")
            typeText("", in: window)
            windowModel.chat.shortcuts.isArranging = true
            await shoot("chat-12-arrange-\(mode)")
            windowModel.chat.shortcuts.isArranging = false
            windowModel.chat.models.toggle()
            windowModel.chat.models.selection = ChatModelRef(provider: CLITool.claudeCode.id, model: "fable")
            await shoot("chat-15-models-\(mode)")
            windowModel.chat.models.filter = .api
            await shoot("chat-19-models-api-\(mode)")
            windowModel.chat.models.query = "opus"
            await shoot("chat-20-models-search-\(mode)")
            windowModel.chat.models.query = ""
            windowModel.chat.models.filter = .local
            await shoot("chat-21-models-local-\(mode)")
            // Codex has the most levels.
            windowModel.chat.models.filter = .app
            AISettings.shared.model = ChatModelRef(provider: CLITool.codex.id, model: "gpt-6.3-astra")
            await shoot("chat-22-models-levels-\(mode)")
            // As the name of the level changes.
            AISettings.shared.setEffort("max", of: ChatModelRef(provider: CLITool.codex.id, model: "gpt-6.3-astra"))
            try? await Task.sleep(for: .milliseconds(120))
            capture(window, to: output.appendingPathComponent("chat-23-effort-changing-\(mode).png"))
            AISettings.shared.setEffort(nil, of: ChatModelRef(provider: CLITool.codex.id, model: "gpt-6.3-astra"))
            // Claude Code doesn't say its own.
            AISettings.shared.model = ChatModelRef(provider: CLITool.claudeCode.id, model: "fable")
            await shoot("chat-24-effort-auto-\(mode)")
            AISettings.shared.model = reference
            windowModel.chat.models.close()
            windowModel.chat.history.toggle()
            await shoot("chat-16-history-\(mode)")
            windowModel.chat.history.query = "cover"
            await shoot("chat-17-history-search-\(mode)")
            windowModel.isChatWide = true
            windowModel.chat.preview(conversation)
            try? await Task.sleep(for: .milliseconds(500))
            windowModel.chat.history.toggle()
            windowModel.chat.history.selection = others[0].id
            await shoot("chat-18-history-page-\(mode)")
            windowModel.isChatWide = false
            windowModel.chat.startNew()
            let fiveStars = ChatShortcut(
                title: "Five Stars", question: "Which books of @This did I rate five stars, and why did I like them?")
            windowModel.chat.edit(fiveStars)
            await shoot("chat-10-edit-\(mode)")
            windowModel.chat.editing = nil
            windowModel.chat.newShortcut()
            await shoot("chat-11-new-\(mode)")
            windowModel.isChatWide = true
            windowModel.chat.edit(fiveStars)
            await shoot("chat-13-edit-page-\(mode)")
            windowModel.isChatWide = false
            windowModel.chat.preview(conversation)
            await shoot("chat-14-edit-in-chat-\(mode)")
            windowModel.chat.editing = nil

            windowModel.chat.preview(conversation, pending: changes)
            await shoot("chat-5-changes-\(mode)")
            windowModel.isChatWide = true
            await shoot("chat-6-changes-page-\(mode)")
            windowModel.isChatWide = false
            var answered = conversation
            answered.messages.append(ChatMessage(role: .assistant, blocks: [.text(
                "Done: **Dune** and **Foundation** are now Reading, next to [[Project Hail Mary]] and [[The Three-Body Problem]].")]))
            windowModel.chat.preview(answered, draft: ChatDraft(text: "Which of them is the shortest?"))
            await shoot("chat-7-answered-\(mode)")
        }
        NSApp.appearance = NSAppearance(named: .aqua)
        settings.isOn = false
        await settingsPage("settings-6-off")
        await shoot("chat-8-ai-off")
        settings.isOn = true
        ([conversation] + others).forEach { model.chats?.delete($0.id) }
    }

    /// Types `text` in the chat's field, in place of what it holds.
    private static func typeText(_ text: String, in window: NSWindow) {
        func find(_ view: NSView) -> NSTextView? {
            if let field = view as? NSTextView, field.delegate is ChatField.Coordinator { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        guard let field = window.contentView.flatMap(find) else {
            print("snapshot: the chat's field was not found")
            return
        }
        field.insertText(text, replacementRange: NSRange(location: 0, length: (field.string as NSString).length))
    }

    /// Providers and the apps, as if the person had added and allowed them;
    /// the model picked among theirs.
    static func previewModels() -> ChatModelRef {
        let anthropic = ChatProvider.presets[0]
        let ollama = ChatProvider(id: "custom-preview", name: "Ollama", format: .openAI,
                                  baseURL: URL(string: "http://localhost:11434/v1")!, needsKey: false)
        let levels = ["low", "medium", "high", "xhigh", "max"]
        func model(_ id: String, _ name: String, more: [String] = [], isDefault: Bool = false) -> ChatModelInfo {
            ChatModelInfo(id: id, name: name, efforts: levels + more, defaultEffort: more.isEmpty ? nil : "low", isDefault: isDefault)
        }
        let reference = ChatModelRef(provider: CLITool.claudeCode.id, model: "opus")
        AISettings.shared.preview(
            providers: [anthropic, ollama],
            models: [CLITool.claudeCode.id: [model("opus", "Opus 5.6", isDefault: true), model("fable", "Fable 5.2"),
                                             model("sonnet", "Sonnet 5.6"), model("haiku", "Haiku 5.5")],
                     CLITool.codex.id: [model("gpt-6.3-astra", "GPT-6.3-Astra", more: ["ultra"], isDefault: true),
                                        model("gpt-6.2-sol", "GPT-6.2-Sol", more: ["ultra"])],
                     anthropic.id: [model("claude-opus-5-6", "Claude Opus 5.6"), model("claude-haiku-5-5", "Claude Haiku 5.5")],
                     ollama.id: [ChatModelInfo(id: "llama4"), ChatModelInfo(id: "qwen3")]],
            model: reference,
            favorites: [reference, ChatModelRef(provider: ollama.id, model: "qwen3")],
            efforts: [reference: "high"])
        AISettings.shared.previewApps([.claudeCode, .codex])
        return reference
    }

    private static func captureView(_ name: String, _ view: some View, size: NSSize, model: AppModel, output: URL) async {
        let window = KeyWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.contentView = NSHostingView(rootView: view.environment(model))
        window.orderFront(nil)
        try? await Task.sleep(for: .seconds(1.5))
        capture(window, to: output.appendingPathComponent(name + ".png"))
        window.orderOut(nil)
    }

    /// Chats of the last days, for the list of them all.
    private static func sampleChats() -> [ChatConversation] {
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
    static func sampleChat(model: ChatModelRef) -> (ChatConversation, [ProposedChange]) {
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

/// A window drawn as the one in use, its switches and buttons in the
/// accent, without taking the keys from the person's.
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}
#endif
