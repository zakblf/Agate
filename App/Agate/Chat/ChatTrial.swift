import AppKit
import VaultKit

#if DEBUG || SCRIPTED_RUNS
/// Real questions to the command-line agents of this Mac, with the
/// person's own accounts (`AGATE_TRY_CHAT`, the agents' ids between commas,
/// each with `=` and its path when it isn't the one Terminal finds), about
/// the demo vault: one to answer, then a change to propose, allow and undo.
/// What comes back is printed, and shown in screenshots. It uses the
/// accounts' quota, so it is only run by hand, on a copy.
extension SnapshotMode {
    static func tryChat(_ list: String, _ window: NSWindow, windowModel: WindowModel, model: AppModel, output: URL) async {
        guard let store = model.store else { return print("trial: no vault") }
        let picked: [CLITool: ChatModelInfo] = [
            .claudeCode: ChatModelInfo(id: "sonnet", name: "Sonnet", efforts: ["low", "medium", "high"]),
            .codex: ChatModelInfo(id: "gpt-6.3-astra", name: "GPT-6.3 Astra", efforts: ["low", "medium", "high"]),
        ]
        model.selectedBaseID = "Reads"
        model.selectView("table")
        windowModel.isChatVisible = true
        // The field names the base first, as it opens.
        try? await Task.sleep(for: .seconds(1))
        let chat = windowModel.chat
        let reads = ChatMention(id: "Reads", name: "Reads", isBase: true)

        for entry in list.split(separator: ",") {
            let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
            guard let app = parts.first.flatMap(CLITool.init(rawValue:)) else {
                print("trial: no app is named \(entry)")
                continue
            }
            let info = picked[app] ?? app.models[0]
            let ref = ChatModelRef(provider: app.id, model: info.id)
            AISettings.shared.isOn = true
            AISettings.shared.preview(providers: [], models: [app.id: [info]], model: ref,
                                      efforts: info.efforts.isEmpty ? [:] : [ref: "low"])
            AISettings.shared.previewApps([app])
            if parts.count > 1 { AISettings.shared.add(app, at: parts[1]) }
            chat.startNew()
            let start = VaultCheckpoint(of: store)

            func shoot(_ step: String) async {
                try? await Task.sleep(for: .seconds(1.5))
                capture(window, to: output.appendingPathComponent("trial-\(app.id)-\(step).png"))
            }
            func answer(_ step: String) async {
                let began = Date()
                while chat.isRunning, Date().timeIntervalSince(began) < 240 { try? await Task.sleep(for: .milliseconds(200)) }
                let last = chat.conversation.messages.last
                print("""
                    trial: \(app.id) \(step), \(String(format: "%.1f", Date().timeIntervalSince(began))) s\(chat.isRunning ? ", NOT ENDED" : "")
                      said: \(last?.role == .assistant ? last?.text ?? "" : "NOTHING")
                      steps: \(last?.steps ?? [])
                      error: \(chat.error ?? "none")
                      asks to change: \(chat.agentEdits?.files ?? [])
                      changed since the start: \(start.changes().map(\.path))
                    """)
                if chat.isRunning { chat.stop() }
            }
            func ask(_ question: String, _ step: String) async {
                chat.draft = ChatDraft(text: question, mentions: [reads])
                chat.send(in: windowModel.chatPlace)
                await answer(step)
                await shoot(step)
            }

            await ask("Which books in @Reads are rated five stars? Titles only.", "1-question")
            await ask("In @Reads, set the status of Dune to Reading. Change nothing else.", "2-proposal")
            guard chat.agentEdits != nil else {
                print("trial: \(app.id) proposed nothing to allow")
                continue
            }
            chat.decide(true)
            await answer("3-allowed")
            for change in start.changes() {
                print("trial: \(change.path) is now\n\(change.after.map { String(decoding: $0, as: UTF8.self) } ?? "deleted")")
            }
            print("trial: \(app.id) Undo offered: \(chat.changed?.line ?? "no")")
            await shoot("3-allowed")
            chat.undoChanges()
            await shoot("4-undone")
            print("trial: \(app.id) as at the start after Undo: \(start.changes().isEmpty), error: \(chat.error ?? "none")")
        }
        chat.startNew()
    }
}
#endif
