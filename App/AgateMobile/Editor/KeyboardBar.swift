import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor @Observable
final class KeyboardBarModel {
    /// The blocks shown over the bar, after "+" or a "/" typed.
    var blocks: [SlashItem] = []
    var isShowingBlocks = false
    /// Note titles a `[[link]]` being typed completes to.
    var linkTitles: [String] = []
    /// The line's kind, shown by the Aa button.
    var block: MarkdownFormat.Block = .text
    @ObservationIgnored var perform: (KeyboardBarAction) -> Void = { _ in }
}

enum KeyboardBarAction {
    case toggleBlocks
    case choose(SlashItem)
    case setBlock(MarkdownFormat.Block)
    case toggle(MarkdownFormat.Inline)
    case linkToNote, webLink, image
    case completeLink(String)
    case indent(outdent: Bool)
    case find
    case outline
    case dismiss
}

/// The glass bar over the keyboard, as in Obsidian or Bear: "+" for the
/// blocks of the Mac's "/" menu, Aa for the line's kind, then the most used
/// formats. Everything it does is typed Markdown.
struct KeyboardBar: View {
    let model: KeyboardBarModel

    var body: some View {
        VStack(spacing: 8) {
            if model.isShowingBlocks, !model.blocks.isEmpty {
                blockList
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if !model.linkTitles.isEmpty {
                linkList
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(spacing: 8) {
                ScrollView(.horizontal) {
                    HStack(spacing: 2) {
                        key("plus", String(localized: "Insert Block"), isOn: model.isShowingBlocks) { model.perform(.toggleBlocks) }
                        headingMenu
                        divider
                        key("checklist", MarkdownFormat.Block.task.title) { model.perform(.setBlock(.task)) }
                        key("list.bullet", MarkdownFormat.Block.bullet.title) { model.perform(.setBlock(.bullet)) }
                        key("list.number", MarkdownFormat.Block.numbered.title) { model.perform(.setBlock(.numbered)) }
                        key("bold", MarkdownFormat.Inline.bold.title) { model.perform(.toggle(.bold)) }
                        key("italic", MarkdownFormat.Inline.italic.title) { model.perform(.toggle(.italic)) }
                        key("strikethrough", MarkdownFormat.Inline.strikethrough.title) { model.perform(.toggle(.strikethrough)) }
                        key("chevron.left.forwardslash.chevron.right", MarkdownFormat.Inline.code.title) { model.perform(.toggle(.code)) }
                        key("highlighter", MarkdownFormat.Inline.highlight.title) { model.perform(.toggle(.highlight)) }
                        key("link", String(localized: "Link to Note")) { model.perform(.linkToNote) }
                        key("globe", String(localized: "Web Link")) { model.perform(.webLink) }
                        key("photo", String(localized: "Image")) { model.perform(.image) }
                        key("increase.indent", String(localized: "Indent")) { model.perform(.indent(outdent: false)) }
                        key("decrease.indent", String(localized: "Outdent")) { model.perform(.indent(outdent: true)) }
                        key("magnifyingglass", String(localized: "Find in Note")) { model.perform(.find) }
                        key("list.bullet.indent", String(localized: "Go to Heading")) { model.perform(.outline) }
                    }
                    .padding(.horizontal, 6)
                }
                .scrollIndicators(.never)
                .frame(height: 44)
                .glassEffect(.regular.interactive(), in: .capsule)

                Button {
                    model.perform(.dismiss)
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 16, weight: .medium))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Hide Keyboard")
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(Theme.motion, value: model.isShowingBlocks)
        .animation(Theme.motion, value: model.linkTitles.isEmpty)
    }

    private var divider: some View {
        Rectangle().fill(Theme.border).frame(width: 1, height: 20).padding(.horizontal, 4)
    }

    private var headingMenu: some View {
        Menu {
            ForEach([MarkdownFormat.Block.text, .heading1, .heading2, .heading3, .quote], id: \.self) { block in
                Button {
                    model.perform(.setBlock(block))
                } label: {
                    Label(block.title, systemImage: block.symbol)
                }
            }
        } label: {
            let isBlockActive = [.heading1, .heading2, .heading3, .quote].contains(model.block)
            Text("Aa")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isBlockActive ? Theme.accent : Color.primary)
                .frame(width: 40, height: 36)
                .background(isBlockActive ? Theme.accentFill : .clear, in: .capsule)
                .contentShape(.rect)
        }
        .accessibilityLabel("Text Style")
    }

    private func key(_ symbol: String, _ label: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        BarKey(symbol: symbol, isOn: isOn, action: action)
            .accessibilityLabel(label)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// The notes a `[[link]]` being typed can name, in a row of glass.
    private var linkList: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(model.linkTitles, id: \.self) { title in
                    Button {
                        model.perform(.completeLink(title))
                    } label: {
                        Label(title, systemImage: "doc.text")
                            .font(.subheadline)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
            }
        }
        .scrollIndicators(.never)
    }

    private var blockList: some View {
        BarPanel(rows: model.blocks.count) {
            ForEach(model.blocks) { item in
                Button {
                    model.perform(.choose(item))
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 15, weight: .medium))
                            .frame(width: 32, height: 32)
                            .background(Theme.fill, in: .rect(cornerRadius: Theme.smallRadius, style: .continuous))
                        Text(item.title)
                            .font(.body)
                        Spacer(minLength: 8)
                        Text(item.detail)
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.tertiaryText)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A key of a glass bar over the keyboard: a symbol, in the accent while on.
struct BarKey: View {
    let symbol: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isOn ? Theme.accent : Color.primary)
                .frame(width: 40, height: 36)
                .background(isOn ? Theme.accentFill : .clear, in: .capsule)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The glass panel over the keyboard bar, listing rows of 44 points: the
/// blocks of the "+". Four and a half
/// rows show, so the next one says there are more.
struct BarPanel<Content: View>: View {
    let rows: Int
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                content
            }
            .padding(6)
        }
        .scrollIndicators(.never)
        .frame(height: min(CGFloat(rows), 4.5) * 44 + 12)
        .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
    }
}

/// Holds the bar as the text view's input accessory, at the height the
/// bar needs, which grows when the blocks show.
final class KeyboardAccessoryView: UIView {
    let model = KeyboardBarModel()
    private let host: UIHostingController<KeyboardBar>

    override init(frame: CGRect) {
        host = UIHostingController(rootView: KeyboardBar(model: model))
        super.init(frame: frame)
        autoresizingMask = .flexibleHeight
        backgroundColor = .clear
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.view.topAnchor.constraint(equalTo: topAnchor),
            host.view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        let blocks = model.isShowingBlocks && !model.blocks.isEmpty
            ? min(CGFloat(model.blocks.count), 4.5) * 44 + 12 + 8 : 0
        let links: CGFloat = blocks == 0 && !model.linkTitles.isEmpty ? 36 + 8 : 0
        return CGSize(width: UIView.noIntrinsicMetric, height: 44 + 6 + blocks + links)
    }

    /// Shows or hides the blocks, and makes room for them.
    func showBlocks(_ items: [SlashItem]?) {
        model.blocks = items ?? []
        model.isShowingBlocks = items != nil
        invalidateIntrinsicContentSize()
    }

    /// The notes a link being typed can name, and room for them.
    func showLinkTitles(_ titles: [String]) {
        guard model.linkTitles != titles else { return }
        model.linkTitles = titles
        invalidateIntrinsicContentSize()
    }
}

/// Picks a photo for the note, as the bar's photo button.
@MainActor
final class PhotoPicker: NSObject, PHPickerViewControllerDelegate {
    private var completion: ((Data, String) -> Void)?

    func present(from view: UIView, completion: @escaping (Data, String) -> Void) {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        self.completion = completion
        view.window?.front?.present(picker, animated: true)
    }

    nonisolated func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        Task { @MainActor in picker.dismiss(animated: true) }
        guard let provider = results.first?.itemProvider else { return }
        // The photo's own bytes (HEIC or JPEG), not a UIImage: a 48-megapixel
        // photo decoded whole takes 190 MB. Saving scales it down
        // (ImageShrink) off the main thread.
        guard let type = provider.registeredTypeIdentifiers.compactMap(UTType.init)
                .first(where: { $0.conforms(to: .image) && $0.preferredFilenameExtension != nil }),
              let ext = type.preferredFilenameExtension?.lowercased()
        else { return }
        provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { [weak self] data, _ in
            guard let data else { return }
            Task { @MainActor in self?.completion?(data, ext) }
        }
    }
}
