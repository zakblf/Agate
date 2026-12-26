import AppKit
import SwiftUI
import VaultKit

/// A base's mark: the emoji or the Apple symbol chosen for it, a symbol in
/// gray as a vault's, or a database until one is chosen. A locked base
/// shows its own while it is closed too; one locked the first builds' way,
/// whose settings are all sealed, shows the database.
struct BaseIcon: View {
    let base: SidebarNode
    /// Nil draws it as big as the symbols of the list around it, as the
    /// sidebar's Home.
    var size: CGFloat?

    var body: some View {
        IconImage(icon: IconChoice(base.config?.icon ?? base.lock?.icon) ?? .baseDefault, style: AnyShapeStyle(.secondary), size: size)
    }
}

/// The small padlock after a locked base's name, open while its notes
/// can be read; a click on the open one locks them again.
struct LockMark: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode

    var body: some View {
        if base.kind == .lockedBase {
            if base.isOpen {
                Button { model.relock(base) } label: { padlock("lock.open.fill") }
                    .buttonStyle(.plain)
                    .help("Lock again")
                    .accessibilityLabel("Lock Now")
            } else {
                padlock("lock.fill")
                    .accessibilityLabel("Locked")
            }
        }
    }

    private func padlock(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.caption2)
            .foregroundStyle(.secondary)
    }
}

/// An emoji, or a symbol drawn in `style`.
struct IconImage: View {
    let icon: IconChoice
    let style: AnyShapeStyle
    /// Nil keeps the font of the views around it.
    var size: CGFloat?

    var body: some View {
        if let size {
            image
                .font(.system(size: size * (icon.isEmoji ? 0.85 : 0.8)))
                .frame(width: size, height: size)
        } else {
            image
        }
    }

    @ViewBuilder
    private var image: some View {
        switch icon {
        case .emoji(let emoji):
            Text(emoji)
        case .symbol(let name):
            Image(systemName: name)
                .foregroundStyle(style)
        }
    }
}

/// A base's icon, picked in a popover beside where its menu
/// was opened, which stays open to try others: a click outside closes it.
struct BaseIconPicker: View {
    @Environment(AppModel.self) private var model
    let baseID: String

    var body: some View {
        if let base = model.base(id: baseID) {
            IconPicker(current: base.config?.icon) { icon in
                if let base = model.base(id: baseID) { model.setIcon(icon, for: base) }
            } remove: {
                if let base = model.base(id: baseID) { model.setIcon(nil, for: base) }
            }
        }
    }
}

extension View {
    /// Shows a base's icon picker beside this view once Icon is
    /// picked from the base's menu opened here.
    func iconPicker(for baseID: String, at anchor: IconPicking.Anchor) -> some View {
        modifier(IconPickerPopover(picking: IconPicking(baseID: baseID, anchor: anchor)))
    }
}

private struct IconPickerPopover: ViewModifier {
    @Environment(WindowModel.self) private var window
    let picking: IconPicking

    func body(content: Content) -> some View {
        content.popover(
            isPresented: Binding(
                get: { window.iconPicking == picking },
                set: { if !$0, window.iconPicking == picking { window.iconPicking = nil } }),
            arrowEdge: .trailing
        ) {
            BaseIconPicker(baseID: picking.baseID)
        }
    }
}

/// After a note's title, what sets it apart, as the list and the table
/// draw it: a small "PDF" on a PDF, its extension on an image ("PNG",
/// "JPG"), a padlock on a locked note. Notes have none.
struct KindMark: View {
    let item: BaseItem

    var body: some View {
        if item.isLocked {
            Image(systemName: item.isClosed ? "lock.fill" : "lock.open")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Locked")
        } else if let badge = item.fileBadge {
            Text(verbatim: badge)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .frame(height: 14)
                .background(Theme.fill, in: .capsule)
        }
    }
}

/// Picks what a base, a view or a vault is drawn with, as on the iPhone:
/// Symbols or Emoji on top, a search, then the icons under the names of
/// their categories, the one in use on a soft gray. A trash after the
/// search takes the icon off.
struct IconPicker: View {
    /// The icon's text, as kept: an emoji or a symbol's name.
    let current: String?
    let choose: (String) -> Void
    /// Goes back to the default icon; nil when there is none to remove.
    let remove: (() -> Void)?
    @State private var isEmoji: Bool
    @State private var query = ""

    init(current: String?, choose: @escaping (String) -> Void, remove: (() -> Void)? = nil) {
        self.current = current
        self.choose = choose
        self.remove = remove
        _isEmoji = State(initialValue: IconChoice(current)?.isEmoji == true)
    }

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 8)

    var body: some View {
        VStack(spacing: 10) {
            SegmentPicker(options: [false, true], selection: $isEmoji, symbol: { $0 ? "face.smiling" : "star" }) {
                $0 ? String(localized: "Emoji") : String(localized: "Symbols")
            }
            HStack(spacing: 6) {
                field
                if let remove {
                    Button(String(localized: "Remove Icon"), systemImage: "trash", action: remove)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.circle)
                        .help(String(localized: "Remove Icon"))
                }
            }
            icons
        }
        .padding([.top, .horizontal], OptionsPanel.margin)
        .frame(width: OptionsPanel.width, height: 400)
    }

    private var field: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
            TextField(isEmoji ? String(localized: "Search Emoji") : String(localized: "Search Symbols"), text: $query)
                .textFieldStyle(.plain)
            if !query.isEmpty {
                Button(String(localized: "Clear"), systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Theme.fill, in: .capsule)
    }

    private var icons: some View {
        ScrollView {
            LazyVGrid(columns: Self.columns, spacing: 2) {
                if isEmoji {
                    if search.isEmpty {
                        ForEach(IconCatalog.emojiSections, id: \.title) { category in
                            section(category.title) { emojiCells(category.emoji.map(\.emoji)) }
                        }
                    } else {
                        emojiCells(IconCatalog.emoji(matching: search))
                    }
                } else if search.isEmpty {
                    ForEach(IconCatalog.symbolSections, id: \.title) { category in
                        section(category.title) { symbolCells(category.symbols.map(\.name)) }
                    }
                } else {
                    symbolCells(foundSymbols)
                }
            }
            .padding(.bottom, OptionsPanel.margin)
        }
        .scrollIndicators(.never)
        // From the top of the other kind.
        .id(isEmoji)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .top) {
            if !search.isEmpty, isEmoji ? IconCatalog.emoji(matching: search).isEmpty : foundSymbols.isEmpty {
                Text(isEmoji ? "No Emoji" : "No Symbol")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.top, 40)
            }
        }
    }

    private func section<Cells: View>(_ title: String, @ViewBuilder cells: () -> Cells) -> some View {
        Section {
            cells()
        } header: {
            SectionTitle(title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 6)
                .padding(.top, 8)
        }
    }

    private func symbolCells(_ names: [String]) -> some View {
        ForEach(names, id: \.self) { name in
            IconCell(isChosen: current == name, help: name) { choose(name) } label: {
                Image(systemName: name)
                    .font(.system(size: 17))
            }
        }
    }

    private func emojiCells(_ emoji: [String]) -> some View {
        ForEach(emoji, id: \.self) { emoji in
            IconCell(isChosen: IconCatalog.isSame(emoji, current), help: nil) { choose(emoji) } label: {
                Text(emoji)
                    .font(.system(size: 20))
            }
        }
    }

    private var search: String { query.trimmingCharacters(in: .whitespaces).lowercased() }

    /// The symbols whose name or words hold what is searched, after the
    /// symbol of that very name when Apple has one not offered here.
    private var foundSymbols: [String] {
        var names = IconCatalog.symbols(matching: search)
        let exact = search.replacingOccurrences(of: " ", with: ".")
        if !names.contains(exact), NSImage(systemSymbolName: exact, accessibilityDescription: nil) != nil {
            names.insert(exact, at: 0)
        }
        return names
    }
}

/// A symbol or an emoji to pick, on a soft gray when it is the one chosen.
private struct IconCell<Content: View>: View {
    let isChosen: Bool
    let help: String?
    let action: () -> Void
    @ViewBuilder let label: Content
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity)
                .frame(height: 35)
                .background(isChosen ? Theme.pressed : (isHovered ? Theme.hover : .clear),
                            in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help ?? "")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

