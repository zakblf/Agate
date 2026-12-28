import AppKit
import SwiftUI

@MainActor @Observable
final class SlashMenuModel {
    var items: [SlashItem] = []
    var selected = 0
    @ObservationIgnored var choose: (SlashItem) -> Void = { _ in }
}

/// The menu that opens when "/" is typed at the start of a line or after
/// a space. Typing filters it, the arrows move in it, Return picks and
/// Escape closes it, leaving the "/" typed.
@MainActor
final class SlashMenu {
    static let rowHeight: CGFloat = 32
    static let width: CGFloat = 260

    private let model = SlashMenuModel()
    private var host: OverlayHostingView<SlashMenuView>?
    private weak var textView: MarkdownTextView?
    /// Where the "/" is.
    private(set) var anchor: Int?

    var isOpen: Bool { anchor != nil }

    init(textView: MarkdownTextView) {
        self.textView = textView
        model.choose = { [weak self] item in self?.choose(item) }
    }

    func open(at slash: Int) {
        anchor = slash
        model.selected = 0
        update()
    }

    func close() {
        anchor = nil
        host?.removeFromSuperview()
        host = nil
    }

    /// Filters the menu by what was typed after "/", or closes it once the
    /// caret left it or nothing matches.
    func update() {
        guard let anchor, let textView else { return }
        let text = textView.string as NSString
        let caret = textView.selectedRange()
        guard anchor < text.length, text.character(at: anchor) == 47 /* / */,
              caret.length == 0, caret.location > anchor else { return close() }
        let query = text.substring(with: NSRange(location: anchor + 1, length: caret.location - anchor - 1))
        guard !query.contains("\n"), query.count <= 24 else { return close() }
        let items = SlashItem.all.filter {
            if case .image = $0.action, textView.saveImage == nil { return false }
            return $0.matches(query.trimmingCharacters(in: .whitespaces))
        }
        guard !items.isEmpty else { return close() }
        model.items = items
        model.selected = min(model.selected, items.count - 1)
        place()
        // The line just typed may not be laid out yet.
        DispatchQueue.main.async { [weak self] in self?.place() }
    }

    /// Below the caret, or above it when the editor has no room under it.
    private func place() {
        guard let anchor, let textView, let scrollView = textView.enclosingScrollView,
              let rect = textView.rect(for: NSRange(location: anchor, length: 1)) else { return }
        let host = self.host ?? {
            let host = OverlayHostingView(rootView: SlashMenuView(model: model))
            scrollView.addSubview(host)
            self.host = host
            return host
        }()
        let height = min(CGFloat(model.items.count), 8.5) * Self.rowHeight + 12
        let caret = scrollView.convert(textView.lineRect(rect), from: textView)
        let bounds = scrollView.bounds
        let x = min(max(caret.minX - 8, bounds.minX + 8), bounds.maxX - Self.width - 8)
        host.frame = overlayFrame(NSSize(width: Self.width, height: height), x: x, above: caret, below: caret,
                                  preferAbove: false, in: scrollView)
    }

    /// The menu's keys, while it is open.
    func handle(_ selector: Selector) -> Bool {
        guard isOpen, !model.items.isEmpty else { return false }
        switch selector {
        case #selector(NSResponder.moveDown(_:)):
            model.selected = (model.selected + 1) % model.items.count
        case #selector(NSResponder.moveUp(_:)):
            model.selected = (model.selected - 1 + model.items.count) % model.items.count
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            choose(model.items[model.selected])
        case #selector(NSResponder.cancelOperation(_:)):
            close()
        default:
            return false
        }
        return true
    }

    /// Removes "/" and what was typed after it, then makes the block.
    private func choose(_ item: SlashItem) {
        guard let anchor, let textView else { return }
        let caret = textView.selectedRange().location
        close()
        MarkdownFormat.replace([(NSRange(location: anchor, length: max(0, caret - anchor)), "")], in: textView,
                               select: NSRange(location: anchor, length: 0))
        if case .image = item.action {
            textView.chooseImage()
            return
        }
        MarkdownFormat.perform(item.action, in: textView)
        if case .noteLink = item.action { textView.complete(nil) }
    }
}

struct SlashMenuView: View {
    let model: SlashMenuModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        row(item, isSelected: index == model.selected)
                            .id(item.id)
                            .onHover { if $0 { model.selected = index } }
                            .onTapGesture { model.choose(item) }
                    }
                }
                .padding(6)
            }
            .scrollIndicators(.never)
            .onChange(of: model.selected) { _, selected in
                guard model.items.indices.contains(selected) else { return }
                proxy.scrollTo(model.items[selected].id)
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: GlassRows.radius, style: .continuous))
    }

    private func row(_ item: SlashItem, isSelected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.symbol)
                .font(Theme.bodyMedium)
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 24, height: 24)
                .background(Theme.fill, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
            Text(item.title)
                .font(Theme.body)
            Spacer(minLength: 8)
            Text(item.detail)
                .font(Theme.small.monospaced())
                .foregroundStyle(Theme.tertiaryText)
        }
        .padding(.horizontal, 6)
        .frame(height: SlashMenu.rowHeight)
        .contentShape(.rect)
        .background(isSelected ? Theme.pressed : .clear, in: Theme.rowShape)
    }
}
