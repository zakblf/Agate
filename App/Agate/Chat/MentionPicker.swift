import SwiftUI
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
    func update(_ draft: ChatDraft, caret: Int?, model: AppModel, window: WindowModel) {
        search?.cancel()
        guard let caret, let query = draft.query(at: caret) else {
            dismissed = nil
            clear()
            return
        }
        guard query.range.location != dismissed else { return }
        range = query.range
        let named = Set(draft.mentions.map(\.id))
        let text = query.text.trimmingCharacters(in: .whitespaces)
        let known = (offersThis ? [Self.this] : []) + Self.open(in: window, model: model) + Self.bases(of: model)
        let matching = Self.unique(known.filter { text.isEmpty || $0.mention.name.localizedStandardContains(text) }, without: named)
        guard !text.isEmpty else {
            show(matching)
            return
        }
        show(matching)
        search = Task {
            let found = await model.search(text)
            guard !Task.isCancelled else { return }
            // By name only: the search reads the notes' text too.
            let notes = found.filter { !$0.isLocked && $0.title.localizedStandardContains(text) }.map(Self.option(for:))
            show(Self.unique(matching + notes, without: named))
        }
    }

    func move(_ step: Int) {
        guard !options.isEmpty else { return }
        selection = (selection + step + options.count) % options.count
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

    /// The note open and its base, then those of the other tabs.
    private static func open(in window: WindowModel, model: AppModel) -> [Option] {
        let places = [window.place] + window.tabs.filter { $0.id != window.activeTabID }.map(\.place)
        return places.flatMap { place -> [Option] in
            var options: [Option] = []
            if let path = place.itemID, let item = model.item(atPath: path), !item.isLocked { options.append(option(for: item)) }
            if let id = place.baseID, let base = model.base(id: id), base.isBase { options.append(option(for: base)) }
            return options
        }
    }

    private static func bases(of model: AppModel) -> [Option] {
        model.sidebar.flatMap(\.allBases).filter(\.isBase).map(option(for:))
    }

    private static func option(for item: BaseItem) -> Option {
        Option(mention: ChatMention(id: item.id, name: item.title, isBase: false), icon: .symbol(item.kind.symbol))
    }

    private static func option(for base: SidebarNode) -> Option {
        Option(mention: ChatMention(id: base.id, name: base.name, isBase: true), icon: .base(base))
    }

    private static func unique(_ options: [Option], without named: Set<String>) -> [Option] {
        var seen = named
        return options.filter { seen.insert($0.id).inserted }
    }
}

/// The names proposed, on one panel of glass over the field.
struct MentionList: View {
    @Bindable var picker: MentionPicker
    let pick: (MentionPicker.Option) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(picker.options.enumerated()), id: \.element.id) { index, option in
                HStack(spacing: 10) {
                    Group {
                        switch option.icon {
                        case .base(let base):
                            BaseIcon(base: base, size: 18)
                        case .symbol(let name):
                            Image(systemName: name)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .frame(width: 18)
                    Text(option.mention.name)
                        .font(.system(size: 13.5))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let detail = option.detail {
                        Text(detail)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.tertiaryText)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(index == picker.selection ? Theme.fill : .clear, in: .rect(cornerRadius: 12, style: .continuous))
                .contentShape(.rect)
                .onHover { if $0 { picker.selection = index } }
                .onTapGesture { pick(option) }
            }
        }
        .padding(6)
        .frame(width: 220)
        .glassEffect(.regular, in: .rect(cornerRadius: 18, style: .continuous))
    }
}
