import SwiftUI
import UIKit
import VaultKit

/// The icon of a base, a view or a vault, the same everywhere: Symbols or
/// Emoji on top, in the app's bar of tabs, then the icons in categories, and
/// a field at the bottom to search them, where the app's search is.
struct IconPicker: View {
    let current: String?
    let choose: (String) -> Void
    /// On the glass of Options, which shows through.
    let isInPanel: Bool
    @State private var isEmoji: Bool
    @State private var query = ""

    init(current: String?, isInPanel: Bool = false, choose: @escaping (String) -> Void) {
        self.current = current
        self.choose = choose
        self.isInPanel = isInPanel
        _isEmoji = State(initialValue: IconChoice(current)?.isEmoji ?? false)
    }

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 6)

    var body: some View {
        if isInPanel {
            // Flat, they would not hide icons that went under them.
            VStack(spacing: 0) {
                top
                icons
                bottom
            }
        } else {
            icons
                .safeAreaInset(edge: .top, spacing: 0) { top }
                .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
                .background(Theme.page)
        }
    }

    private var top: some View {
        kinds
            .padding(.vertical, 6)
    }

    private var bottom: some View {
        field
            .padding(.horizontal, Theme.margin)
            .padding(.vertical, 8)
    }

    private var icons: some View {
        ScrollView {
            if isEmoji {
                emojiGrid
            } else {
                symbolGrid
            }
        }
        // From the top of the other kind.
        .id(isEmoji)
        .scrollDismissesKeyboard(.immediately)
    }

    /// Flat on the glass of a panel, which has no glass over it.
    @ViewBuilder
    private var kinds: some View {
        let names = [(false, String(localized: "Symbols")), (true, String(localized: "Emoji"))]
        if isInPanel {
            CapsulePicker(names.map(\.0), selection: $isEmoji) { $0 ? names[1].1 : names[0].1 }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin)
        } else {
            TabStrip(names.map { TabItem(id: $0.0, title: $0.1) }, selection: $isEmoji)
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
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
                        .frame(width: Theme.buttonSize, height: Theme.buttonSize)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, query.isEmpty ? 14 : 0)
        .frame(height: Theme.buttonSize)
        .dynamicTypeSize(...Theme.controlTypeLimit)
        .modifier(FieldGround(isFlat: isInPanel))
    }

    private struct FieldGround: ViewModifier {
        let isFlat: Bool

        func body(content: Content) -> some View {
            if isFlat {
                content.background(Theme.fill, in: .capsule)
            } else {
                content.glassEffect(.regular.interactive(), in: .capsule)
            }
        }
    }

    @ViewBuilder
    private var symbolGrid: some View {
        if trimmedQuery.isEmpty {
            categories(IconCatalog.symbolSections.map { ($0.title, $0.symbols.map(\.name)) }, cells: symbolCells)
        } else {
            let found = foundSymbols
            grid(isEmpty: found.isEmpty, empty: String(localized: "No Symbol")) {
                symbolCells(found)
            }
        }
    }

    @ViewBuilder
    private var emojiGrid: some View {
        if trimmedQuery.isEmpty {
            categories(IconCatalog.emojiSections.map { ($0.title, $0.emoji.map(\.emoji)) }, cells: emojiCells)
        } else {
            let found = IconCatalog.emoji(matching: trimmedQuery)
            grid(isEmpty: found.isEmpty, empty: String(localized: "No Emoji")) {
                emojiCells(found)
            }
        }
    }

    /// Every icon, under the title of its category.
    private func categories<Cells: View>(_ categories: [(title: String, icons: [String])], cells: @escaping ([String]) -> Cells) -> some View {
        LazyVGrid(columns: Self.columns, spacing: 6) {
            ForEach(categories, id: \.title) { category in
                Section {
                    cells(category.icons)
                } header: {
                    SectionTitle(category.title)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, category.title == categories.first?.title ? 0 : 10)
                }
            }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.bottom, 8)
    }

    private func symbolCells(_ names: [String]) -> some View {
        ForEach(names, id: \.self) { name in
            cell(isSelected: current == name) { choose(name) } label: {
                Image(systemName: name)
                    .font(.system(size: 22))
                    .foregroundStyle(Color.primary)
            }
            .accessibilityLabel(name)
        }
    }

    private func emojiCells(_ emoji: [String]) -> some View {
        ForEach(emoji, id: \.self) { emoji in
            cell(isSelected: IconCatalog.isSame(emoji, current)) { choose(emoji) } label: {
                Text(emoji)
                    .font(.system(size: 30))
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

    /// A symbol or an emoji, on gray when it is the one chosen.
    private func cell<Label: View>(
        isSelected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(isSelected ? Theme.fill : .clear, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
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
        var names = IconCatalog.symbols(matching: query)
        let exact = query.replacingOccurrences(of: " ", with: ".")
        if !names.contains(exact), UIImage(systemName: exact) != nil {
            names.insert(exact, at: 0)
        }
        return names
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
            IconPicker(current: config?.icon, isInPanel: isInPanel) { icon in
                Task { await model.setIcon(icon, for: node) }
            }
        }
    }
}
