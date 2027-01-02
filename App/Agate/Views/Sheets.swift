import SwiftUI
import VaultKit

/// The sheet a window asks for, over that window.
struct AppSheetView: View {
    let sheet: AppSheet

    var body: some View {
        switch sheet {
        case .name(let prompt):
            NamePromptSheet(prompt: prompt)
        case .encryptionSetUp:
            EncryptionSetUpSheet()
        case .recoveryEntry:
            RecoveryEntrySheet()
        case .recoveryWords(let words):
            RecoveryWordsSheet(words: words)
        case .importAssistant(let candidates):
            ImportAssistantSheet(candidates: candidates)
        case .importReport(let report):
            ImportReportSheet(report: report)
        case .versionHistory(let url):
            VersionHistorySheet(url: url)
        case .conflict(let url):
            ConflictSheet(url: url)
        #if DEBUG
        case .csvImport(let draft):
            ImportAssistantSheet(candidates: nil, initialCSV: draft)
        #endif
        }
    }
}

/// What the name sheet is asking for.
enum NamePrompt {
    /// A base, in the category named, if any.
    case newBase(in: String?)
    /// A collection, the base given put in it.
    case newCategory(with: String? = nil)
    case renameFolder(SidebarNode)
    case renameCategory(String)
    case renameNote(BaseItem)
    /// A view of the open base.
    case renameView(ViewConfig)
    case renameSpace(Space)

    var id: String {
        switch self {
        case .newBase(let category): "base-\(category ?? "")"
        case .newCategory: "category"
        case .renameFolder(let node): "folder-\(node.id)"
        case .renameCategory(let name): "category-\(name)"
        case .renameNote(let item): "note-\(item.id)"
        case .renameView(let view): "view-\(view.id)"
        case .renameSpace(let space): "space-\(space.id)"
        }
    }

    var title: String {
        switch self {
        case .newBase: String(localized: "New Base")
        case .newCategory: String(localized: "New Collection")
        case .renameFolder: String(localized: "Rename Base")
        case .renameCategory: String(localized: "Rename Collection")
        case .renameNote(let item): item.kind == .note ? String(localized: "Rename Note") : String(localized: "Rename File")
        case .renameView: String(localized: "Rename View")
        case .renameSpace: String(localized: "Rename Vault")
        }
    }

    /// What the field says while empty.
    var placeholder: String {
        switch self {
        case .newBase, .renameFolder: String(localized: "Base Name")
        case .newCategory, .renameCategory: String(localized: "Collection Name")
        case .renameNote(let item): item.kind == .note ? String(localized: "Note Name") : String(localized: "File Name")
        case .renameView: String(localized: "View Name")
        case .renameSpace: String(localized: "Vault Name")
        }
    }

    var confirmTitle: String {
        switch self {
        case .newBase, .newCategory: String(localized: "Create")
        default: String(localized: "Rename")
        }
    }

    var initialName: String {
        switch self {
        case .newBase, .newCategory: ""
        case .renameFolder(let node): node.name
        case .renameCategory(let name): name
        case .renameNote(let item): item.title
        case .renameView(let view): view.name
        case .renameSpace(let space): space.name
        }
    }
}

/// The name a window asks for, in a capsule floating over the page.
struct NamePromptSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let prompt: NamePrompt
    @State private var name: String

    init(prompt: NamePrompt) {
        self.prompt = prompt
        _name = State(initialValue: prompt.initialName)
    }

    var body: some View {
        NameCapsule(
            title: prompt.title, placeholder: prompt.placeholder, action: prompt.confirmTitle,
            name: $name, isValid: !trimmed.isEmpty, icon: {
                if case .renameFolder(let node) = prompt {
                    BaseIcon(base: node)
                        .font(.title3)
                }
            }, submit: confirm)
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    private func confirm() {
        let name = trimmed
        guard !name.isEmpty else { return }
        window.sheet = nil
        switch prompt {
        case .newBase(let category): model.createBase(named: name, in: category)
        case .newCategory(let baseID):
            let isTaken = model.vaultConfig.hasCategory(name)
            model.createCategory(named: name)
            if !isTaken, let base = baseID.flatMap(model.base(id:)) {
                model.move(base, to: name, before: nil)
            }
        case .renameFolder(let node): model.renameFolder(node, to: name)
        case .renameCategory(let old): model.renameCategory(old, to: name)
        case .renameNote(let item): model.renameItem(item, to: name)
        case .renameView(let view): model.renameView(view, to: name)
        case .renameSpace(let space): model.renameSpace(space.id, to: name)
        }
    }
}

