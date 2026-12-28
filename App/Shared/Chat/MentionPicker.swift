import Foundation
import Observation
import VaultKit

/// What “@” proposes while a question is written: what is open first, then
/// the bases, and the notes that match once a name is begun.
@MainActor
@Observable
final class MentionPicker {
    struct Option: Identifiable {
        enum Icon {
            case base(SidebarNode)
            case symbol(String)
        }

        let mention: ChatMention
        let icon: Icon
        /// What the name stands for, when it doesn't say.
        var detail: String?
        var id: String { mention.id }

        init(mention: ChatMention, icon: Icon, detail: String? = nil) {
            self.mention = mention
            self.icon = icon
            self.detail = detail
        }

        init(_ item: BaseItem) {
            self.init(mention: ChatMention(id: item.id, name: item.title, isBase: false), icon: .symbol(item.kind.symbol))
        }

        init(_ base: SidebarNode) {
            self.init(mention: ChatMention(id: base.id, name: base.name, isBase: true), icon: .base(base))
        }
    }

    private(set) var options: [Option] = []
    /// The row the arrows are on.
    var selection = 0
    /// Where the name being typed is, “@” included.
    @ObservationIgnored private(set) var range: NSRange?
    /// The “@” Escape was pressed at: nothing is proposed for it again.
    @ObservationIgnored private var dismissed: Int?
    @ObservationIgnored private var search: Task<Void, Never>?

    var isShown: Bool { !options.isEmpty }
    var selected: Option? { options.indices.contains(selection) ? options[selection] : nil }

    static let limit = 5

    /// In a shortcut, This is proposed first: what is open when it is asked.
    private let offersThis: Bool

    init(offersThis: Bool = false) { self.offersThis = offersThis }

    private static let this = Option(mention: .this, icon: .symbol("viewfinder"), detail: String(localized: "What Is Open"))

    /// Follows the text and its caret; nil when text is selected.
    func update(_ draft: ChatDraft, caret: Int?, among names: ChatNames?) {
        search?.cancel()
        guard let names, let caret, let query = draft.query(at: caret) else {
            dismissed = nil
            clear()
            return
        }
        guard query.range.location != dismissed else { return }
        range = query.range
        let named = Set(draft.mentions.map(\.id))
        let text = query.text.trimmingCharacters(in: .whitespaces)
        let known = (offersThis ? [Self.this] : []) + names.open + names.bases.map { Option($0) }
        let matching = Self.unique(known.filter { text.isEmpty || $0.mention.name.localizedStandardContains(text) }, without: named)
        show(matching)
        guard !text.isEmpty else { return }
        search = Task {
            let found = await names.search(text)
            guard !Task.isCancelled else { return }
            // By name only: the search reads the notes' text too.
            let notes = found.filter { !$0.isLocked && $0.title.localizedStandardContains(text) }.map { Option($0) }
            show(Self.unique(matching + notes, without: named))
        }
    }

    func move(_ step: Int) {
        selection = Array(options.indices).stepped(step, from: selection) ?? 0
    }

    /// Escape: closed until another “@”.
    func dismiss() {
        dismissed = range?.location
        clear()
    }

    func clear() {
        search?.cancel()
        range = nil
        if !options.isEmpty { options = [] }
        selection = 0
    }

    private func show(_ found: [Option]) {
        let shown = Array(found.prefix(Self.limit))
        if shown.map(\.id) != options.map(\.id) {
            options = shown
            selection = 0
        }
    }

    private static func unique(_ options: [Option], without named: Set<String>) -> [Option] {
        var seen = named
        return options.filter { seen.insert($0.id).inserted }
    }
}

/// What a question can name in the open vault.
struct ChatNames {
    /// What is open: the notes and bases shown, the one in front first.
    let open: [MentionPicker.Option]
    let bases: [SidebarNode]
    /// The notes a name finds.
    let search: @MainActor (String) async -> [BaseItem]
}
