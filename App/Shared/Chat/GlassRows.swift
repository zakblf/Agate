import SwiftUI

/// The sizes of every menu of glass, `radius` the Options panel's and the
/// “/” menu's too: for a pointer on the Mac, for a finger on iPhone.
enum GlassRows {
    #if os(macOS)
    static let width: CGFloat = 250
    /// With a search on top.
    static let searchWidth: CGFloat = 336
    static let rowHeight: CGFloat = 34
    static let titleHeight: CGFloat = 30
    static let padding: CGFloat = 6
    static let radius: CGFloat = 18
    static let searchHeight: CGFloat = 36
    static let buttonSize: CGFloat = 26
    static let font = Theme.body
    static let chosen = Theme.pressed
    /// Under the pointer, beside what is chosen: lighter than it.
    static let hover = Theme.hover
    #else
    static let width: CGFloat = 270
    static let searchWidth: CGFloat = 370
    static let rowHeight: CGFloat = 44
    static let titleHeight: CGFloat = 36
    static let padding: CGFloat = 8
    static let radius: CGFloat = 24
    static let searchHeight: CGFloat = 44
    static let buttonSize: CGFloat = 36
    static let font = Theme.chat
    static let chosen = Theme.fill
    static let hover = Theme.fill.opacity(0.6)
    #endif
    /// Around the search's capsule.
    static let searchRadius = searchHeight / 2 + padding
}

/// The look of every menu of glass, the chat's lists as what Settings › AI
/// adds: one panel, rows of an icon and a name, the one lit in gray.
extension View {
    /// Under the pointer beside one that is chosen, a row is only
    /// `isHovered`. One that ends with a button has less room after it.
    func glassMenuRow(isLit: Bool, isHovered: Bool = false, endsWithButton: Bool = false) -> some View {
        font(GlassRows.font)
            .lineLimit(1)
            .padding(.leading, 10)
            .padding(.trailing, endsWithButton ? 5 : 10)
            .frame(height: GlassRows.rowHeight)
            .background(isLit ? GlassRows.chosen : isHovered ? GlassRows.hover : .clear, in: .rect(cornerRadius: GlassRows.radius - GlassRows.padding, style: .continuous))
            .contentShape(.rect)
    }

    /// The name of the rows under it.
    func glassMenuTitle() -> some View {
        font(Theme.sectionTitle)
            .foregroundStyle(Theme.tertiaryText)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
            .frame(height: GlassRows.titleHeight, alignment: .bottomLeading)
    }

    func glassMenuPanel(width: CGFloat = GlassRows.width, radius: CGFloat = GlassRows.radius) -> some View {
        padding(GlassRows.padding)
            .frame(width: width)
            .glassEffect(.regular, in: .rect(cornerRadius: radius, style: .continuous))
    }
}

/// What a row can do, at its end: a symbol alone.
struct RowButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: GlassRows.buttonSize * 0.46, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: GlassRows.buttonSize, height: GlassRows.buttonSize)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// The search on top of a list, in a capsule of glass: it leaves the
/// arrows, Return and Escape to the list. On the Mac it has the keys as
/// soon as it shows; on iPhone the keyboard waits for a tap.
struct GlassSearch: View {
    let prompt: String
    @Binding var text: String
    let move: (Int) -> Void
    let pick: () -> Void
    let close: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(Theme.chatControl)
                .foregroundStyle(Theme.tertiaryText)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(GlassRows.font)
                .focused($isFocused)
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onSubmit(pick)
                #if os(macOS)
                .onExitCommand(perform: close)
                #endif
        }
        .padding(.horizontal, 13)
        .frame(height: GlassRows.searchHeight)
        .glassEffect(.regular, in: .capsule)
        .contentShape(.capsule)
        .onTapGesture { isFocused = true }
        #if os(macOS)
        .onAppear { isFocused = true }
        #endif
    }
}

/// A small round button: Send, an arrow on the accent, Stop in its place
/// while the answer comes, Save where something is written; Cancel, in gray.
struct DiscButton: View {
    let symbol: String
    let help: String
    var isProminent = true
    let action: () -> Void

    #if os(macOS)
    static let size: CGFloat = 26
    #else
    static let size: CGFloat = 32
    #endif

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: Self.size * 0.42, weight: .bold))
                .foregroundStyle(isProminent ? Theme.onAccent : Theme.secondaryText)
                .frame(width: Self.size, height: Self.size)
                .background(isProminent ? Theme.accent : Theme.fill, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
