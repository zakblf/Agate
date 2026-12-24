import ImageIO
import QuickLook
import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// The picture across the top of a note, the same on the Mac and the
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

/// The banner: a wide picture fills it, a tall one, as a book's cover,
/// shows whole over itself blurred. Its foot blurs a little and melts into
/// the page. A click or a tap opens its menu.
struct NoteBanner: View {
    let url: URL
    let height: CGFloat
    /// How much of it goes up under the bar, on iPhone.
    var underBar: CGFloat = 0
    /// Above a picture shown whole.
    var pictureTop: CGFloat = 16
    var pull: BannerPull?
    /// The picture could not be read.
    let onFail: () -> Void
    let change: () -> Void
    let showAsProperty: () -> Void
    let remove: () -> Void
    @State private var loaded: Loaded?
    /// The picture's file, open in Quick Look.
    @State private var viewed: URL?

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
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: max(height - underBar, 1))
            .overlay(alignment: .bottom) {
                BannerArt(image: image, pictureTop: pictureTop)
                    .frame(height: height)
                    .modifier(BannerStretch(pull: pull, height: height))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .overlay {
                Menu {
                    Button("Change Image…", systemImage: "photo.badge.plus", action: change)
                    Button("View Full Size", systemImage: "arrow.up.left.and.arrow.down.right") {
                        Task { viewed = await Self.file(for: url) }
                    }
                    Button("Show as Property", systemImage: "list.bullet", action: showAsProperty)
                    Divider()
                    Button("Remove Image", systemImage: "trash", role: .destructive, action: remove)
                } label: {
                    Color.clear.contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .accessibilityLabel("Banner")
            }
            .quickLookPreview($viewed)
            .task(id: url) {
                if let image = await CoverCache.shared.load(url, maxPixel: Self.maxPixel) {
                    loaded = Loaded(url: url, image: image)
                } else if !Task.isCancelled {
                    onFail()
                }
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

/// How far the page is pulled down past its top: the banner grows to
/// follow it. Observed by the banner alone, not by the note.
@MainActor @Observable
final class BannerPull {
    var distance: CGFloat = 0
}

private struct BannerStretch: ViewModifier {
    let pull: BannerPull?
    let height: CGFloat

    func body(content: Content) -> some View {
        content.scaleEffect(1 + (pull?.distance ?? 0) / height, anchor: .bottom)
    }
}

/// How a banner's picture is drawn.
private struct BannerArt: View {
    /// Gray until it is here.
    let image: PlatformImage?
    let pictureTop: CGFloat

    /// How much of its height melts into the page. Under the bar on
    /// iPhone, `BlurredFoot` would be cut (see `flattened()`).
    private static let foot: CGFloat = 0.52

    var body: some View {
        if let image {
            #if os(macOS)
            let picture = Image(nsImage: image).resizable()
            #else
            let picture = Image(uiImage: image).resizable()
            #endif
            let isTall = image.size.height >= image.size.width
            GeometryReader { proxy in
                ZStack(alignment: .bottom) {
                    if isTall {
                        // Not `flattened()`: that cuts what goes past the
                        // header's own view, as the banner under the bar.
                        filling(picture, proxy.size)
                            .blur(radius: 36, opaque: true)
                        FootShade(color: Theme.page, melts: true)
                            .frame(height: proxy.size.height * Self.foot)
                        picture
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: Theme.coverRadius, style: .continuous))
                            // Whole within the 16 points under it.
                            .shadow(color: .black.opacity(0.25), radius: 7, y: 3)
                            .padding(.top, pictureTop)
                            .padding(.bottom, 16)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    } else {
                        filling(picture, proxy.size)
                        BlurredFoot(
                            picture: picture.scaledToFill(), size: proxy.size, band: proxy.size.height * Self.foot,
                            shade: Theme.page, melts: true)
                    }
                }
            }
            .clipped()
        } else {
            Theme.fill
        }
    }

    /// The picture across the banner, cut to it.
    private func filling(_ picture: Image, _ size: CGSize) -> some View {
        picture
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .clipped()
    }
}
