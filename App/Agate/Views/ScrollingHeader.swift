import AppKit
import PDFKit
import SwiftUI

/// A SwiftUI view laid over the top of an AppKit view's scrolling content,
/// so it scrolls away with it: the properties above a note's text or a
/// PDF. It tells its height, so the content can make room for it.
@MainActor
final class ScrollingHeader {
    private let controller = NSHostingController(rootView: AnyView(EmptyView()))
    var view: NSView { controller.view }
    private(set) var height: CGFloat = 0
    /// Called when the header gets taller or shorter.
    var onHeight: () -> Void = {}

    init() {
        controller.sizingOptions = []
    }

    /// The width the header was last measured at.
    private var measuredWidth: CGFloat = 0

    func show(_ content: AnyView) {
        // Pinned to the top: while the view is still at its old height,
        // the header does not spill over the text or leave a gap above it.
        controller.rootView = AnyView(
            TopPinned(
                content: content
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .onGeometryChange(for: CGFloat.self, of: { ceil($0.size.height) }) { [weak self] height in
                        self?.setHeight(height)
                    })
                .keyboardFocusRings())
    }

    /// Measures the header at a new `width`, telling its new height if it
    /// changed. At the same width, the header tells its height itself:
    /// measuring it again then can give the height it had before a change.
    func measure(width: CGFloat) {
        guard width > 0, width != measuredWidth else { return }
        measuredWidth = width
        let fitted = controller.sizeThatFits(in: NSSize(width: width, height: .greatestFiniteMagnitude)).height
        guard fitted.isFinite, fitted < 100_000 else { return }
        setHeight(ceil(fitted))
    }

    private func setHeight(_ newHeight: CGFloat) {
        guard newHeight != height else { return }
        height = newHeight
        onHeight()
    }
}

/// A PDF with a header above its first page, in the PDF's own scroll view.
struct PDFPreview: NSViewRepresentable {
    let url: URL
    var header: AnyView?

    func makeCoordinator() -> ScrollingHeader { ScrollingHeader() }

    /// On the page's color, observed in its own SwiftUI body so accent and
    /// Boring Mode changes repaint the header immediately. In the note
    /// panel, the card's glass shows instead.
    private static func onPage(_ header: AnyView, inPanel: Bool) -> AnyView {
        inPanel ? header : AnyView(PageHeaderBackdrop(content: header))
    }

    func makeNSView(context: Context) -> HeaderedPDFView {
        let view = HeaderedPDFView()
        view.autoScales = true
        // What a note is on (`notePage`) around the pages, not gray
        // bands above and below a short PDF.
        view.backgroundColor = context.environment.notePage
        view.document = PDFDocument(url: url)
        view.header = header == nil ? nil : context.coordinator
        if let header { context.coordinator.show(Self.onPage(header, inPanel: context.environment.isNotePanel)) }
        context.coordinator.onHeight = { [weak view] in view?.placeHeader(scrollToTop: false) }
        return view
    }

    func updateNSView(_ view: HeaderedPDFView, context: Context) {
        view.backgroundColor = context.environment.notePage
        if let header { context.coordinator.show(Self.onPage(header, inPanel: context.environment.isNotePanel)) }
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
            view.placeHeader(scrollToTop: true)
        }
    }
}

private struct PageHeaderBackdrop: View {
    let content: AnyView

    var body: some View {
        content.background(Theme.page)
    }
}

final class HeaderedPDFView: PDFView {
    var header: ScrollingHeader?
    private var isPlaced = false

    private var scrollView: NSScrollView? {
        func find(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap(find).first
        }
        return find(self)
    }

    override func layout() {
        super.layout()
        placeHeader(scrollToTop: !isPlaced)
    }

    /// Makes room above the first page and puts the header there. The
    /// pages are zoomed to fit the width, and the clip view with them: the
    /// header sits over the clip view instead, at its own size, and follows
    /// the place above the first page as the pages scroll or zoom.
    func placeHeader(scrollToTop: Bool) {
        guard let header, let scrollView, let document = scrollView.documentView else { return }
        let clip = scrollView.contentView
        // PDFKit's own scroll view stays opaque on a clear view.
        let isOpaque = backgroundColor != .clear
        if scrollView.drawsBackground != isOpaque { scrollView.drawsBackground = isOpaque }
        header.measure(width: clip.frame.width)
        let height = header.height
        if header.view.superview !== scrollView {
            header.view.removeFromSuperview()
            scrollView.addSubview(header.view, positioned: .below, relativeTo: scrollView.verticalScroller)
            scrollView.clipsToBounds = true
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(clipMoved), name: NSView.boundsDidChangeNotification, object: clip)
        }
        scrollView.automaticallyAdjustsContentInsets = false
        // A PDF shorter than the panel is centered in it: room below its
        // last page fills the rest, so the header and the pages stay on top.
        let zoom = clip.frame.width / max(1, clip.bounds.width)
        let bottom = max(0, floor(clip.frame.height - height - document.frame.height * zoom))
        if scrollView.contentInsets.top != height || scrollView.contentInsets.bottom != bottom {
            scrollView.contentInsets = NSEdgeInsets(top: height, left: 0, bottom: bottom, right: 0)
        }
        followPages()
        guard height > 0 else { return }
        if scrollToTop {
            let room = height * clip.bounds.width / max(1, clip.frame.width)
            let y = clip.isFlipped ? -room : document.frame.maxY + room - clip.bounds.height
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
            scrollView.reflectScrolledClipView(clip)
        }
        isPlaced = true
    }

    @objc private func clipMoved() {
        followPages()
    }

    /// Puts the header just above the first page, as it shows now.
    private func followPages() {
        guard let header, let scrollView, let document = scrollView.documentView else { return }
        let clip = scrollView.contentView
        let height = header.height
        // The room above the first page, in the pages' zoomed units.
        let room = height * clip.bounds.width / max(1, clip.frame.width)
        let top = clip.isFlipped ? -room : document.frame.maxY
        let place = clip.convert(NSRect(x: clip.bounds.minX, y: top, width: clip.bounds.width, height: room), to: scrollView)
        header.view.frame = NSRect(x: clip.frame.minX, y: place.minY, width: clip.frame.width, height: max(1, height))
    }
}
