import UIKit
import VaultKit

/// True while a script drives the app, for screenshots or to time it:
/// nothing of the AI's settings is saved then.
@MainActor
enum ScriptedRun {
    static var isActive: Bool {
        #if DEBUG || SCRIPTED_RUNS
        SnapshotMode.screen != nil || BenchmarkMode.isActive
        #else
        false
        #endif
    }
}

/// Lets a script take screenshots of the iPhone app in the simulator. A
/// debug build launched with `AGATE_SNAPSHOT` set to a screen's name opens
/// `AGATE_DEMO_VAULT` (made by `scripts/make_demo_vault.py`) and shows that
/// screen; the script takes the picture with `xcrun simctl io booted
/// screenshot`, then launches the app again for the next one. Light or
/// dark is the simulator's own setting.
///
/// The screens: `home`, `recent`, `tabs` (four of them), `search`, Reads as a `list`, `table`,
/// `cards` or `kanban`, Reminders as a `checklist` or a
/// `table-checkboxes`, `empty` (Cryptocurrency, once the script has
/// emptied its folder), `note` (Dune), `note-edit` (Dune, its last line
/// written in, the keyboard up), `note-checkbox` (a reminder),
/// the pages of Options over Reads, as `options-fields` or `options-sort`
/// (their menus open under a finger only), `settings`, `icon` (Reads'
/// icon), `lock`, `import` (an import's report), `conflict` (the banner),
/// `welcome`, and the chat over Reads: `chat` (empty), `chat-none` (no
/// model), `chat-answer`, `chat-mention`, `chat-shortcuts`, `chat-models`,
/// `chat-history`, `chat-edit` and `settings-ai`. `motion` opens and closes
/// the chat, then search, every two seconds, to film them. With `AGATE_AI`
/// set to `off`, AI is off, and `motion` films search alone.
enum SnapshotMode {
    /// The screen asked for; nil in a normal launch.
    static let screen: String? = {
        #if DEBUG
        ProcessInfo.processInfo.environment["AGATE_SNAPSHOT"]
        #else
        nil
        #endif
    }()

    /// Whether AI is on, in a scripted run.
    private static let hasAI = ProcessInfo.processInfo.environment["AGATE_AI"] != "off"

    /// Where a screen is: its tab, what is open over Home, the base's view,
    /// and the pages of Options open over it.
    private struct Scene {
        var tab: AppTab = .home
        var path: [Route] = []
        var view: (base: String, id: String)?
        var options: [OptionsPage]?
    }

    private static let current: Scene? = screen.map(scene(named:))

    /// The pages of Options each screen opens, the last one shown.
    private static let optionsPages: [String: [OptionsPage]] = [
        "options": [.base],
        "options-views": [.base, .views],
        "options-view": [.base, .view("cards")],
        "options-fields": [.fields],
        "options-sort": [.sort],
        "options-filter": [.filter],
        "options-basefields": [.baseFields],
        "options-field": [.baseFields, .field("status")],
        "options-type": [.baseFields, .field("status"), .fieldType("status")],
        "options-templates": [.templates],
        "options-icon": [.viewIcon],
    ]

    private static func scene(named name: String) -> Scene {
        switch name {
        case "recent", "options-recent":
            Scene(path: [.recent])
        case "search":
            Scene(tab: .search)
        case "list", "table", "cards", "kanban":
            Scene(path: [.base("Reads")], view: (base: "Reads", id: name))
        case "checklist":
            Scene(path: [.base("Reminders")], view: (base: "Reminders", id: "checklist"))
        case "table-checkboxes":
            // The view is added by `run`, the first time.
            Scene(path: [.base("Reminders")], view: (base: "Reminders", id: "table"))
        case "empty":
            Scene(path: [.base("Cryptocurrency")], view: (base: "Cryptocurrency", id: "list"))
        case "note", "note-edit":
            Scene(path: [.base("Reads"), .note("Reads/Dune.md")])
        case "note-checkbox":
            Scene(path: [.base("Reminders"), .note("Reminders/Pay the electricity bill.md")])
        case let name where optionsPages[name] != nil:
            Scene(path: [.base("Reads")], view: (base: "Reads", id: "cards"), options: optionsPages[name])
        case let name where name.hasPrefix("chat") || name == "settings-ai":
            // Its panel, about the base open.
            Scene(path: [.base("Reads")], view: (base: "Reads", id: "table"))
        default:
            // Home, and what opens over it.
            Scene()
        }
    }

    /// The tab the app opens on.
    static var tab: AppTab { current?.tab ?? .home }
    /// The screens open over Home.
    static var path: [Route] { current?.path ?? [] }

    /// Opens the demo vault and what the screen needs on top of the tabs.
    @MainActor
    static func run(_ model: MobileModel) async {
        guard let screen, screen != "welcome",
              let vault = ProcessInfo.processInfo.environment["AGATE_DEMO_VAULT"]
        else { return }
        AISettings.shared.isOn = hasAI
        await model.openPicked(URL(fileURLWithPath: vault, isDirectory: true))
        // The bases are read once the vault is open.
        for _ in 0..<50 where model.sidebar.isEmpty {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if screen == "table-checkboxes", let node = model.node(id: "Reminders"),
           model.config(of: node)?.views.contains(where: { $0.id == "table" }) == false {
            await model.addView(.table, to: node)
        }
        if let view = current?.view, let node = model.node(id: view.base) {
            model.selectView(view.id, in: node)
        }
        if let pages = current?.options, let first = pages.first {
            model.options.open("Reads", at: first, then: Array(pages.dropFirst()))
        }
        switch screen {
        case "options-home":
            model.options.open(.home)
        case "options-recent":
            model.options.open(.recent)
        case "tabs":
            for route in [Route.base("Reads"), .note("Reads/Dune.md"), .note("Reminders/Pay the electricity bill.md")] {
                try? await Task.sleep(for: .seconds(1.5))
                model.openInNewTab(route)
            }
            try? await Task.sleep(for: .seconds(1.5))
            model.showTabs()
        case "settings":
            model.showsSettings = true
        case "icon":
            model.basePrompt = .icon("Reads")
        case "rename":
            // Home, its capsule over it.
            model.basePrompt = .rename("Reads")
        case "lock":
            model.isAppLocked = true
        case "import":
            var report = VaultConverter.Report()
            report.bases = ["Reads", "Shows", "Recipes"]
            report.notes = 128
            report.attachments = 34
            report.linksRewritten = 212
            report.notesTagged = 57
            report.templates = 3
            report.skipped = ["Board.canvas"]
            model.importReport = report
        case "conflict":
            model.conflictNotice = ["Reads/Dune (conflict iPhone 2026-10-04).md"]
        #if DEBUG
        case "note-edit":
            // Once the note is on screen.
            try? await Task.sleep(for: .seconds(1.5))
            if let editor = AppAppearance.windows.lazy.compactMap(editor(in:)).first {
                editor.becomeFirstResponder()
                editor.selectedRange = NSRange(location: editor.textStorage.length, length: 0)
            }
        case "motion":
            if hasAI { await showChat("chat", model) }
            for _ in 0..<2 {
                for step in [{ model.showsChat = false }, { model.tab = .search }, { model.tab = .home },
                             { model.showsChat = hasAI }] {
                    try? await Task.sleep(for: .seconds(2))
                    step()
                }
            }
        case let name where name.hasPrefix("chat") || name.hasPrefix("settings-ai"):
            await showChat(name, model)
        case "csv", "csv-existing", "csv-preview":
            await showCSV(screen, model)
        #endif
        default:
            break
        }
    }

    #if DEBUG
    @MainActor
    private static func editor(in view: UIView) -> PastingTextView? {
        view as? PastingTextView ?? view.subviews.lazy.compactMap(editor(in:)).first
    }

    /// The chat filled as it would be: nothing is asked of a model.
    @MainActor
    private static func showChat(_ screen: String, _ model: MobileModel) async {
        let chat = model.chat
        let anthropic = ChatProvider.presets[0], openAI = ChatProvider.presets[1]
        let ollama = ChatProvider(id: "custom-preview", name: "Ollama", format: .openAI,
                                  baseURL: URL(string: "http://my-mac.local:11434/v1")!, needsKey: false)
        let levels = ["low", "medium", "high", "xhigh", "max"]
        let opus = ChatModelRef(provider: anthropic.id, model: "claude-opus-5-6")
        let hasModels = screen != "chat-none"
        AISettings.shared.isOn = true
        AISettings.shared.preview(
            providers: hasModels ? [anthropic, openAI, ollama] : [],
            models: hasModels ? [
                anthropic.id: [ChatModelInfo(id: "claude-opus-5-6", name: "Claude Opus 5.6", efforts: levels),
                               ChatModelInfo(id: "claude-haiku-5-5", name: "Claude Haiku 5.5", efforts: levels)],
                openAI.id: [ChatModelInfo(id: "gpt-6.3", name: "GPT-6.3", efforts: levels)],
                ollama.id: [ChatModelInfo(id: "llama4"), ChatModelInfo(id: "qwen3")],
            ] : [:],
            model: hasModels ? opus : nil, favorites: hasModels ? [opus] : [], efforts: hasModels ? [opus: "high"] : [:])
        if screen == "chat-answer" {
            let (conversation, changes) = ChatSamples.chat(model: opus)
            chat.preview(conversation, pending: changes)
        }
        model.showsChat = true
        if screen.hasPrefix("settings") {
            try? await Task.sleep(for: .seconds(1))
            model.showsAISettings = true
            return
        }
        try? await Task.sleep(for: .seconds(2))
        switch screen {
        case "chat-mention":
            await type("Compare @")
        case "chat-shortcuts":
            await type("/")
        case "chat-models":
            chat.models.toggle()
        case "chat-history":
            // Those of the last time.
            model.chats?.conversations.forEach { model.chats?.delete($0.id) }
            ChatSamples.chats().forEach { model.chats?.save($0) }
            if let first = model.chats?.conversations.first { chat.open(first) }
            chat.showAll()
        case "chat-edit":
            chat.edit(ChatShortcut(title: "Five Stars", question: "Which books of @This did I rate five stars?"))
        default:
            break
        }
    }

    /// Types `text` in the chat's field, its keyboard up. Tried again until
    /// both stay: just after a launch, the sheet may still be settling.
    @MainActor
    private static func type(_ text: String) async {
        func find(_ view: UIView) -> UITextView? {
            if let field = view as? UITextView, field.delegate is ChatField.Coordinator { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        for _ in 0..<10 {
            if let field = AppAppearance.windows.lazy.compactMap(find).first {
                if field.text == text, field.isFirstResponder { return }
                field.becomeFirstResponder()
                field.selectAll(nil)
                field.insertText(text)
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        print("snapshot: the chat's field did not keep “\(text)”")
    }

    /// Opens the CSV import sheet from `AGATE_CSV`, optionally on an existing
    /// base (`AGATE_CSV_BASE`, default "Reads") or pushed to the preview page.
    @MainActor
    private static func showCSV(_ screen: String, _ model: MobileModel) async {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["AGATE_CSV"], !path.isEmpty else { return }
        guard let draft = try? await CSVImportDraft.load(from: URL(fileURLWithPath: path)) else {
            print("snapshot: couldn't read CSV at \(path)")
            return
        }
        if screen == "csv-existing" {
            let bases = CSVImportDraft.unlockedBases(from: model.sidebar)
            let wanted = env["AGATE_CSV_BASE"] ?? "Reads"
            if let base = bases.first(where: { $0.id == wanted || $0.name == wanted }) ?? bases.first {
                draft.setDestination(.base(base))
            }
        }
        await draft.waitForAnalysis()
        model.snapshotCSV = CSVImportPresentation(draft: draft, startsOnPreview: screen == "csv-preview")
    }
    #endif
}
