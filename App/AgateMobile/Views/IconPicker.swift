import SwiftUI
import UIKit
import VaultKit

/// A base's icon, as on the Mac: one search field on top, the base's
/// colors for a symbol, then Apple's symbols or every emoji, which have
/// their own colors. Which of the two is shown at the bottom.
struct IconPicker: View {
    let current: String?
    let color: BaseColor?
    let choose: (String) -> Void
    /// Sets the symbol's color; nil offers none, as for a view.
    let pickColor: ((BaseColor) -> Void)?
    /// On the glass of Options, which shows through.
    let isInPanel: Bool
    @State private var isEmoji: Bool
    @State private var query = ""

    init(current: String?, color: BaseColor?, isInPanel: Bool = false, choose: @escaping (String) -> Void, pickColor: ((BaseColor) -> Void)? = nil) {
        self.current = current
        self.color = color
        self.choose = choose
        self.pickColor = pickColor
        self.isInPanel = isInPanel
        if case .emoji? = IconChoice(current) {
            _isEmoji = State(initialValue: true)
        } else {
            _isEmoji = State(initialValue: false)
        }
    }

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Theme.secondaryText)
                    TextField(isEmoji ? String(localized: "Search Emoji") : String(localized: "Search Symbols"), text: $query)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Theme.tertiaryText)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear")
                    }
                }
                .font(.callout)
                .padding(.horizontal, 12)
                .frame(minHeight: Theme.buttonSize)
                .background(Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
                if !isEmoji, let pickColor {
                    colors(pickColor)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 8)
            .padding(.bottom, 10)

            ScrollView {
                if isEmoji {
                    emojiGrid
                } else {
                    symbolGrid
                }
            }
            .scrollDismissesKeyboard(.immediately)

            Picker("Kind", selection: $isEmoji) {
                Text("Symbols").tag(false)
                Text("Emoji").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Theme.margin)
            .padding(.vertical, 10)
        }
        .background(isInPanel ? .clear : Theme.page)
    }

    /// The base's colors, for its symbol; an emoji has its own.
    private func colors(_ pickColor: @escaping (BaseColor) -> Void) -> some View {
        HStack(spacing: 0) {
            ForEach(BaseColor.allCases) { option in
                Button {
                    pickColor(option)
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(option == color ? option.color : .clear, lineWidth: 2)
                            .frame(width: 32, height: 32)
                        Circle()
                            .fill(option.color)
                            .frame(width: 24, height: 24)
                        if option == color {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(option == color ? .isSelected : [])
            }
        }
    }

    private var symbolGrid: some View {
        let names = foundSymbols
        return grid(isEmpty: names.isEmpty, empty: String(localized: "No Symbol")) {
            ForEach(names, id: \.self) { name in
                cell(isSelected: current == name) { choose(name) } label: {
                    Image(systemName: name)
                        .font(.system(size: 19))
                        .foregroundStyle(Color.primary)
                }
                .accessibilityLabel(name)
            }
        }
    }

    @ViewBuilder
    private var emojiGrid: some View {
        if trimmedQuery.isEmpty {
            LazyVGrid(columns: Self.columns, spacing: 6) {
                ForEach(IconCatalog.emojiSections, id: \.title) { section in
                    Section {
                        emojiCells(section.emoji.map(\.emoji))
                    } header: {
                        SectionTitle(section.title)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, section.title == IconCatalog.emojiSections.first?.title ? 0 : 10)
                    }
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 8)
        } else {
            let found = foundEmoji
            grid(isEmpty: found.isEmpty, empty: String(localized: "No Emoji")) {
                emojiCells(found)
            }
        }
    }

    private func emojiCells(_ emoji: [String]) -> some View {
        ForEach(emoji, id: \.self) { emoji in
            cell(isSelected: IconCatalog.isSame(emoji, current)) { choose(emoji) } label: {
                Text(emoji)
                    .font(.system(size: 26))
            }
        }
    }

    private func grid<Cells: View>(isEmpty: Bool, empty: String, @ViewBuilder cells: () -> Cells) -> some View {
        LazyVGrid(columns: Self.columns, spacing: 6) {
            cells()
        }
        .padding(.horizontal, Theme.margin)
        .padding(.bottom, 8)
        .overlay(alignment: .top) {
            if isEmpty {
                Text(empty)
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.top, 40)
            }
        }
    }

    /// A symbol or an emoji, outlined when it is the one chosen.
    private func cell<Label: View>(
        isSelected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .choiceOutline(isSelected, cornerRadius: Theme.smallRadius)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// The symbols whose name or words hold what is searched, after the
    /// symbol of that very name when Apple has one not offered here.
    private var foundSymbols: [String] {
        let query = trimmedQuery
        guard !query.isEmpty else { return IconCatalog.symbols.map(\.name) }
        var names = IconCatalog.symbols.filter { $0.name.contains(query) || $0.words.contains(query) }.map(\.name)
        let exact = query.replacingOccurrences(of: " ", with: ".")
        if !names.contains(exact), UIImage(systemName: exact) != nil {
            names.insert(exact, at: 0)
        }
        return names
    }

    private var foundEmoji: [String] {
        let query = trimmedQuery
        guard !query.isEmpty else { return IconCatalog.emoji.map(\.emoji) }
        return IconCatalog.emoji.filter { $0.words.contains(query) || IconCatalog.isSame($0.emoji, query) }.map(\.emoji)
    }
}

/// The icon picker of a base, saving each pick at once.
struct BaseIconPicker: View {
    @Environment(MobileModel.self) private var model
    let baseID: String
    var isInPanel = false

    var body: some View {
        if let node = model.node(id: baseID) {
            let config = model.config(of: node)
            IconPicker(current: config?.icon, color: config?.color.flatMap(BaseColor.init(rawValue:)), isInPanel: isInPanel) { icon in
                Task { await model.setIcon(icon, for: node) }
            } pickColor: { color in
                Task { await model.setColor(color, for: node) }
            }
        }
    }
}
