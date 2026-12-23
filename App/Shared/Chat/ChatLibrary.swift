import Foundation
import Observation
import VaultKit

/// The chats of the open vault, kept on this device, newest first: what
/// the chat lists and opens again. Not in the vault: a chat is
/// kept as a note only when the person saves it as one.
@MainActor
@Observable
final class ChatLibrary {
    private(set) var conversations: [ChatConversation] = []
    @ObservationIgnored private let folder: URL

    /// The chats of the vault whose space is `spaceID`, read while the
    /// vault opens, which doesn't wait for them.
    init(spaceID: String) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = support.appending(path: "Agate/Chats/\(spaceID)", directoryHint: .isDirectory)
        self.folder = folder
        Task { [weak self] in
            let kept = await Task.detached(priority: .userInitiated) { Self.read(folder) }.value
            guard let self else { return }
            // One had meanwhile is newer than its file.
            let known = Set(conversations.map(\.id))
            conversations = (conversations + kept.filter { !known.contains($0.id) }).sorted { $0.updated > $1.updated }
        }
    }

    nonisolated private static func read(_ folder: URL) -> [ChatConversation] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(ChatConversation.self, from: Data(contentsOf: $0)) }
    }

    func save(_ conversation: ChatConversation) {
        guard !conversation.messages.isEmpty else { return }
        conversations.removeAll { $0.id == conversation.id }
        // Where it was, when only looked at again.
        let place = conversations.firstIndex { $0.updated <= conversation.updated } ?? conversations.endIndex
        conversations.insert(conversation, at: place)
        // Not written, it stays in the list until Agate quits.
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(conversation).write(to: file(of: conversation.id), options: .atomic)
    }

    func delete(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: file(of: id))
    }

    private func file(of id: UUID) -> URL { folder.appending(path: id.uuidString + ".json") }
}

// MARK: Save as Note

extension ChatSession {
    /// A chat as a note in the base “Chats”, made the first time; `open` is
    /// given the note's path.
    func saveAsNote(_ conversation: ChatConversation, in place: ChatPlace, open: @escaping (String) -> Void) {
        guard !conversation.messages.isEmpty else { return }
        let modelName = conversation.model.map { AISettings.shared.name(of: $0) } ?? ""
        Task {
            do {
                let path = try await Task.detached {
                    try Self.writeNote(conversation, modelName: modelName, in: place)
                }.value
                open(path)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    nonisolated private static let chatsBase = "Chats"

    nonisolated private static func writeNote(_ conversation: ChatConversation, modelName: String, in place: ChatPlace) throws -> String {
        let tools = place.tools
        if !FileManager.default.fileExists(atPath: place.store.root.appending(path: chatsBase).path) {
            let config = BaseConfig(icon: "bubble.left.and.text.bubble.right", fields: [
                FieldDefinition(id: "model", name: "Model", type: .text),
            ])
            let settings = try ToolValue.parse(JSONEncoder().encode(config))
            _ = try tools.call("create_base", arguments: ["name": .string(chatsBase), "settings": settings])
        }
        var arguments: [String: ToolValue] = [
            "base": .string(chatsBase),
            "title": .string(conversation.displayTitle),
            "body": .string(transcript(of: conversation)),
        ]
        if !modelName.isEmpty { arguments["properties"] = ["model": .string(modelName)] }
        let result = try tools.call("create_note", arguments: .object(arguments))
        guard let path = result["path"]?.string else { throw ChatError.badResponse("The note was not made.") }
        return path
    }

    /// The questions and answers, as Markdown: what the tools did is left
    /// out.
    nonisolated static func transcript(of conversation: ChatConversation) -> String {
        conversation.messages.compactMap { message in
            let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return message.role == .user ? "> " + text.replacingOccurrences(of: "\n", with: "\n> ") : text
        }
        .joined(separator: "\n\n")
    }
}
