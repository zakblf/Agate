import AppKit
import SwiftUI
import VaultKit

/// A base's mark: the emoji or the Apple symbol chosen for it, a symbol in
/// the base's color, or a database until one is chosen. A locked base
/// shows its own while it is closed too; one locked the first builds' way,
/// whose settings are all sealed, shows the database, grayed.
struct BaseIcon: View {
    let base: SidebarNode
    /// Nil draws it as big as the symbols of the list around it, as the
    /// sidebar's Home.
    var size: CGFloat?

    var body: some View {
        let isSealed = base.kind == .lockedBase && !base.isOpen && base.lock == nil
        IconImage(
            icon: IconChoice(base.config?.icon ?? base.lock?.icon) ?? .baseDefault,
            style: isSealed ? AnyShapeStyle(.secondary) : AnyShapeStyle(BaseColor(name: base.config?.color ?? base.lock?.color).color),
            size: size)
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
extension ViewConfig {
    /// What the view's symbol is drawn in: its color when one is picked,
    /// else `plain`.
    func iconStyle(_ plain: some ShapeStyle) -> AnyShapeStyle {
        color.map { AnyShapeStyle(BaseColor(name: $0).color) } ?? AnyShapeStyle(plain)
    }
}

struct IconImage: View {
    let icon: IconChoice
    let style: AnyShapeStyle
    /// Nil keeps the font of the views around it.
    var size: CGFloat?

    var body: some View {
        if let size {
            image
                .font(.system(size: size * (isEmoji ? 0.85 : 0.8)))
                .frame(width: size, height: size)
        } else {
            image
        }
    }

    private var isEmoji: Bool {
        if case .emoji = icon { true } else { false }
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

/// A base's icon and color, picked in a popover beside where its menu
/// was opened, which stays open to try others: a click outside closes it.
struct BaseIconPicker: View {
    @Environment(AppModel.self) private var model
    let baseID: String

    var body: some View {
        if let base = model.base(id: baseID) {
            IconPicker(current: base.config?.icon, color: BaseColor(name: base.config?.color)) { icon in
                if let base = model.base(id: baseID) { model.setIcon(icon, for: base) }
            } pickColor: { color in
                if let base = model.base(id: baseID) { model.setColor(color, for: base) }
            } remove: {
                if let base = model.base(id: baseID) { model.setIcon(nil, for: base) }
            }
        }
    }
}

extension View {
    /// Shows a base's icon picker beside this view once Icon & Color is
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
                .background(.secondary.opacity(0.14), in: .capsule)
        }
    }
}

/// Picks what a base or a view is drawn with, plainly: Emoji or Symbols
/// in a capsule on top, a trash on the right to remove the icon, a fine
/// grid, the chosen icon on a soft gray, and at the bottom the emoji's
/// categories or the symbols' colors.
struct IconPicker: View {
    /// The icon's text, as kept: an emoji or a symbol's name.
    let current: String?
    /// The symbols' color, offered above them when `pickColor` is set.
    let color: BaseColor?
    let choose: (String) -> Void
    let pickColor: ((BaseColor) -> Void)?
    /// Goes back to the default icon; nil when there is none to remove.
    let remove: (() -> Void)?
    @State private var tab: Tab
    @State private var query = ""
    /// The emoji's category shown, by its place in `IconCatalog.emojiSections`.
    @State private var section = 0

    enum Tab { case symbols, emoji }

    init(
        current: String?, color: BaseColor? = nil, choose: @escaping (String) -> Void,
        pickColor: ((BaseColor) -> Void)? = nil, remove: (() -> Void)? = nil
    ) {
        self.current = current
        self.color = color
        self.choose = choose
        self.pickColor = pickColor
        self.remove = remove
        if case .emoji? = IconChoice(current) {
            _tab = State(initialValue: .emoji)
        } else {
            _tab = State(initialValue: .symbols)
        }
    }

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 8)
    /// Room on each side of the grid, which the scroll bar takes on the
    /// right instead of covering the last column.
    private static let margin: CGFloat = 12

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                CapsulePicker([Tab.emoji, Tab.symbols], selection: Binding(
                    get: { tab },
                    set: { kind in withAnimation(Theme.motion) { tab = kind } })) { kind in
                    kind == .emoji ? String(localized: "Emoji") : String(localized: "Symbols")
                }
                .controlSize(.small)
                .accessibilityLabel("Kind")
                Spacer(minLength: 0)
                if let remove {
                    Button(action: remove) {
                        Image(systemName: "trash")
                            .font(Theme.glyph)
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 24, height: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Remove Icon"))
                    .accessibilityLabel(String(localized: "Remove Icon"))
                }
            }
            .padding(.horizontal, Self.margin)
            .padding(.top, Self.margin)
            .padding(.bottom, 8)
            // Both grids stay made, so a switch draws no grid anew: the
            // one shown fades in over the other.
            ZStack {
                shown(symbolGrid, isOn: tab == .symbols)
                shown(emojiGrid, isOn: tab == .emoji)
            }
            // At the bottom, as in Apple's emoji picker: the emoji's
            // categories, or the symbols' colors.
            if tab == .emoji || pickColor != nil {
                Group {
                    if tab == .emoji {
                        categories
                    } else if let pickColor {
                        colors(pickColor)
                    }
                }
                .frame(height: 36)
                .padding(.horizontal, 8)
            }
        }
        .frame(width: 280, height: 320)
    }

    /// A grid, hidden while the other kind is picked.
    private func shown(_ grid: some View, isOn: Bool) -> some View {
        grid
            .opacity(isOn ? 1 : 0)
            .allowsHitTesting(isOn)
            .accessibilityHidden(!isOn)
    }

    /// The colors, for a symbol; an emoji has its own.
    private func colors(_ pickColor: @escaping (BaseColor) -> Void) -> some View {
        HStack(spacing: 0) {
            ForEach(BaseColor.allCases) { option in
                Button {
                    pickColor(option)
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(option == color ? option.color : .clear, lineWidth: 1.5)
                            .frame(width: 20, height: 20)
                        Circle()
                            .fill(option.color)
                            .frame(width: 14, height: 14)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(option.label)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(option == color ? .isSelected : [])
            }
        }
    }

    private var symbolGrid: some View {
        let names = foundSymbols
        return grid(isEmpty: names.isEmpty, empty: String(localized: "No Symbol")) {
            ForEach(names, id: \.self) { name in
                IconCell(isChosen: current == name, help: name) { choose(name) } label: {
                    Image(systemName: name)
                        .font(.system(size: 16))
                }
            }
        }
    }

    /// The symbol of each of the emoji's categories, in their order.
    private static let categorySymbols = [
        "clock", "face.smiling", "pawprint", "cup.and.saucer", "basketball", "car", "lightbulb", "heart", "flag",
    ]

    /// The emoji's categories as plain gray symbols, as in Apple's emoji
    /// picker, the one shown in the text's color.
    private var categories: some View {
        HStack(spacing: 0) {
            ForEach(Array(IconCatalog.emojiSections.enumerated()), id: \.offset) { index, category in
                let isOn = index == section
                Button {
                    section = index
                } label: {
                    Image(systemName: index < Self.categorySymbols.count ? Self.categorySymbols[index] : "circle")
                        .font(.system(size: 15))
                        .foregroundStyle(isOn ? Color.primary : Theme.secondaryText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(category.title)
                .accessibilityLabel(category.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    /// The emoji of the category picked.
    private var emojiGrid: some View {
        let sections = IconCatalog.emojiSections
        let shown = sections[min(section, sections.count - 1)]
        return grid(isEmpty: shown.emoji.isEmpty, empty: String(localized: "No Emoji")) {
            emojiCells(shown.emoji.map(\.emoji))
        }
        .id(section)
    }

    private func emojiCells(_ emoji: [String]) -> some View {
        ForEach(emoji, id: \.self) { emoji in
            IconCell(isChosen: IconCatalog.isSame(emoji, current), help: nil) { choose(emoji) } label: {
                Text(emoji)
                    .font(.system(size: 16))
            }
        }
    }

    /// Cells that scroll under the search, clear of the scroll bar.
    private func grid<Cells: View>(isEmpty: Bool, empty: String, @ViewBuilder cells: () -> Cells) -> some View {
        ScrollView {
            LazyVGrid(columns: Self.columns, spacing: 2) {
                cells()
            }
            .padding(.horizontal, Self.margin)
            .padding(.bottom, 4)
        }
        .frame(maxHeight: .infinity)
        .overlay {
            if isEmpty {
                Text(empty)
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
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
                .frame(height: 28)
                .background(isChosen ? Theme.fill : (isHovered ? Theme.hover : .clear),
                            in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help ?? "")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

