import ImageIO
import QuickLook
import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// The picture at the top of a note, the same on the Mac and the
// iPhone: its base's Image field, shown as a banner rather than among the
// properties. Each platform places it and offers its own way to change it.

/// The Image field and the picture a note's banner shows.
struct NoteBannerSource: Hashable {
    let field: String
    let url: URL

    /// Nil when the note shows no banner: its base wants none, the field
    /// is empty, or its picture can't be shown, as a web one while web
    /// images are off. The field then stays among the properties.
    /// `failed` is a picture that could not be read.
    @MainActor
    init?(_ values: Frontmatter, config: BaseConfig?, failed: URL?, resolve: (String) -> URL?) {
        guard let field = config?.bannerField, let raw = values[field]?.textValue, let url = resolve(raw),
              url != failed, url.isFileURL || WebImageStore.isEnabled else { return nil }
        self.field = field
        self.url = url
    }
}

/// How a base's notes show their banner, picked in its options.
enum BannerStyle: CaseIterable {
    /// A picture taller than wide, whole at the left.
    case whole
    /// Every picture as wide as the text.
    case fills
    /// The picture stays among the properties.
    case none

    /// What the style looks like, under its name.
    var example: String {
        switch self {
        case .whole: String(localized: "A tall image is shown whole, at the left")
        case .fills: String(localized: "Any image is cropped to the width of the note")
        case .none: String(localized: "The image stays among the properties")
        }
    }

    var title: String {
        switch self {
        case .whole: String(localized: "Whole Image")
        case .fills: String(localized: "Fill Width")
        case .none: String(localized: "None")
        }
    }
}

extension BaseConfig {
    /// The pictures its notes can show as a banner.
    var shownPictures: [FieldDefinition] { pictureFields.filter { !$0.isHidden } }

    var bannerStyle: BannerStyle {
        get { bannerField == nil ? .none : bannerFills ? .fills : .whole }
        set {
            guard newValue != .none else { return banner = Self.noBanner }
            if banner == Self.noBanner { banner = nil }
            bannerFills = newValue == .fills
        }
    }
}

/// The banner: a wide picture fills its frame; a tall one, as a book's
/// cover, shows whole at its left, or zoomed to fill it too. Sharp to its
/// edges, over nothing. A click or a tap opens its menu.
struct NoteBanner: View {
    let url: URL
    let height: CGFloat
    /// Whether a tall picture fills the frame, in every note of the base
    /// (`BannerStyle`).
    let fills: Bool
    /// The part shown of a picture its frame cuts; nil until it is picked.
    @Binding var position: BannerPosition?
    /// The picture could not be read.
    let onFail: () -> Void
    let change: () -> Void
    let remove: () -> Void
    @State private var loaded: Loaded?
    /// The picture's file, open in Quick Look.
    @State private var viewed: URL?
    @State private var width: CGFloat = 0

    private struct Loaded {
        let url: URL
        let image: PlatformImage
    }

    /// Sharp across a page.
    private static let maxPixel = 1400

    private var image: PlatformImage? {
        if let loaded, loaded.url == url { return loaded.image }
        // At once when it is in memory, if only at a card's size.
        return CoverCache.shared.cached(url, maxPixel: Self.maxPixel) ?? CoverCache.shared.cached(url, maxPixel: 700)
    }

    var body: some View {
        ZStack {
            if let image {
                let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                BannerPicture(image: image, height: height, fills: fills, position: shown(image))
                    .clipShape(shape)
                    // Parts a white cover from a white page.
                    .overlay { shape.strokeBorder(Theme.border, lineWidth: 0.5) }
                    .accessibilityHidden(true)
                    .overlay { menu(image) }
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .quickLookPreview($viewed)
        .task(id: url) {
            if let image = await CoverCache.shared.load(url, maxPixel: Self.maxPixel) {
                loaded = Loaded(url: url, image: image)
            } else if !Task.isCancelled {
                onFail()
            }
        }
    }

    /// The part shown: the one picked, or the top of a tall picture, where
    /// a face or a title is, and the middle of a wide one.
    private func shown(_ image: PlatformImage) -> BannerPosition {
        position ?? (image.isTall ? .top : .middle)
    }

    /// Whether the frame leaves out some of the picture's top or foot.
    private func isCut(_ image: PlatformImage) -> Bool {
        (fills || !image.isTall) && image.size.height * width > (height + 1) * image.size.width
    }

    /// Over the picture. On the Mac, a menu opens at least as wide as its
    /// button: this one opens at the pointer, at its own width.
    private func menu(_ image: PlatformImage) -> some View {
        #if os(macOS)
        Button {
            NSHostingMenu(rootView: items(image)).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        } label: {
            Color.clear.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Banner")
        #else
        Menu {
            items(image)
        } label: {
            Color.clear.contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("Banner")
        #endif
    }

    private func items(_ image: PlatformImage) -> some View {
        Group {
            Button("Change Image…", systemImage: "photo.badge.plus", action: change)
            Button("View Full Size", systemImage: "arrow.up.left.and.arrow.down.right") {
                Task { viewed = await Self.file(for: url) }
            }
            if isCut(image) {
                // Its own menu around the picker: a picker in the menu
                // style has every choice disabled here on iPhone.
                Menu("Position", systemImage: "arrow.up.and.down") {
                    Picker("Position", selection: Binding<BannerPosition>(get: { shown(image) }, set: { position = $0 })) {
                        Text("Top").tag(BannerPosition.top)
                        Text("Middle").tag(BannerPosition.middle)
                        Text("Bottom").tag(BannerPosition.bottom)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            Divider()
            Button("Remove Image", systemImage: "trash", role: .destructive, action: remove)
        }
    }

    /// A file Quick Look can open: the picture's, or for a web one, whose
    /// copy has no extension, another beside the temporary files.
    private static func file(for url: URL) async -> URL? {
        guard !url.isFileURL else { return url }
        guard let kept = await WebImageStore.file(for: url) else { return nil }
        return await Task.detached {
            let type = CGImageSourceCreateWithURL(kept as CFURL, nil).flatMap(CGImageSourceGetType).flatMap { UTType($0 as String) }
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(kept.lastPathComponent)
                .appendingPathExtension(type?.preferredFilenameExtension ?? "jpg")
            if !FileManager.default.fileExists(atPath: copy.path) { try? FileManager.default.copyItem(at: kept, to: copy) }
            return copy
        }.value
    }
}

/// A banner's picture: cut to the frame when it is wide or asked to fill
/// it, whole otherwise.
private struct BannerPicture: View {
    let image: PlatformImage
    let height: CGFloat
    let fills: Bool
    let position: BannerPosition

    /// How much of what is left out is above.
    private var cut: CGFloat {
        switch position {
        case .top: 0
        case .middle: 0.5
        case .bottom: 1
        }
    }

    var body: some View {
        #if os(macOS)
        let picture = Image(nsImage: image).resizable()
        #else
        let picture = Image(uiImage: image).resizable()
        #endif
        if image.isTall, !fills {
            picture.scaledToFit()
        } else {
            Color.clear
                .overlay(alignment: .top) {
                    picture
                        .scaledToFill()
                        .alignmentGuide(.top) { [height, cut] in ($0.height - height) * cut }
                }
                .clipped()
        }
    }
}

private extension PlatformImage {
    /// As tall as it is wide, or more.
    var isTall: Bool { size.height >= size.width }
}
