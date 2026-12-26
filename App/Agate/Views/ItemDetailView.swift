import Combine
import PDFKit
import SwiftUI
import VaultKit

/// The right-hand panel: a note in the editor, or a PDF or image preview.
/// The next note opens in the same editor, which only changes what it
/// shows; a file gets a preview of its own.
struct ItemDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isNotePanel) private var isNotePanel
    let item: BaseItem

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        Group {
            switch item.kind {
            case .note:
                NoteDetailView(item: item)
            case .pdf, .image:
                FileDetailView(item: item)
                    .id(item.id)
            case .locked:
                LockedPlaceholder { model.unlock(item) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // In the note panel, the card's glass shows instead.
        .background { if !isNotePanel { Theme.page } }
    }
}

enum NoteLayout {
    /// The width of the reading column, as in the mockup.
    static let columnWidth: CGFloat = 740
    /// Around the title's line, 32 points tall.
    static let titleTop: CGFloat = 16
    static let titleBottom: CGFloat = 8
    static let titleHeight: CGFloat = titleTop + 32 + titleBottom

    /// Above a banner.
    static let bannerTop: CGFloat = 16

    /// A banner's height, a share of its width.
    static func bannerHeight(width: CGFloat) -> CGFloat {
        min(max(width * 0.36, 160), 270).rounded()
    }
}

/// How far a note has scrolled. Read by its title alone, which goes up with
/// the banner over it, then stays at the top.
@MainActor @Observable
final class NoteScroll {
    private(set) var offset: CGFloat = 0
    /// Where the text's top is, lower under the find bar.
    private(set) var top: CGFloat = 0

    func move(to offset: CGFloat, top: CGFloat) {
        // Past any banner, the title no longer moves.
        let offset = min(offset, 400)
        if offset != self.offset { self.offset = offset }
        if top != self.top { self.top = top }
    }
}

/// Places a note's title under its banner, or at the top once the banner
/// has scrolled away.
private struct TitleUnderBanner: ViewModifier {
    let scroll: NoteScroll
    let bannerHeight: CGFloat

    func body(content: Content) -> some View {
        content.offset(y: bannerHeight == 0 ? 0 : scroll.top + max(NoteLayout.bannerTop + bannerHeight - scroll.offset, 0))
    }
}

/// Hides what has scrolled under a note's title, once its banner has
/// scrolled away and the title stays at the top. The title has no fill of
/// its own, which would show as a band on the note panel's glass.
private struct ClippedUnderTitle: ViewModifier {
    let scroll: NoteScroll
    let bannerHeight: CGFloat

    func body(content: Content) -> some View {
        let isUnder = bannerHeight > 0 && scroll.offset >= NoteLayout.bannerTop + bannerHeight
        content.clipShape(BelowTop(inset: isUnder ? scroll.top + NoteLayout.titleHeight : 0))
    }

    private struct BelowTop: Shape {
        let inset: CGFloat

        func path(in rect: CGRect) -> Path {
            Path(CGRect(x: rect.minX, y: rect.minY + inset, width: rect.width, height: max(rect.height - inset, 0)))
        }
    }
}

/// The banner of a note, with what its menu does: the picture is changed in
/// the popover of an Image property.
private struct BannerHeader: View {
    @Environment(AppModel.self) private var model
    let document: NoteDocument
    let item: BaseItem
    let base: SidebarNode?
    let source: NoteBannerSource
    let height: CGFloat
    let onFail: () -> Void
    @State private var isChanging = false

    var body: some View {
        NoteBanner(
            url: source.url, height: height,
            fills: Binding(
                get: { base?.config?.bannerFills ?? false },
                set: { fills in if let base { model.updateConfig(of: base) { $0.bannerFills = fills } } }),
            position: Binding(
                get: { document.note.frontmatter.bannerPosition },
                set: { document.setProperty(BannerPosition.key, $0.map { .text($0.rawValue) }) }),
            onFail: onFail,
            change: { isChanging = true },
            showAsProperty: {
                if let base { model.updateConfig(of: base) { $0.banner = BaseConfig.noBanner } }
            },
            remove: { document.setProperty(source.field, nil) })
        .popover(isPresented: $isChanging, arrowEdge: .bottom) {
            ImageValueEditor(
                value: document.note.frontmatter[source.field]?.textValue, base: item.url.deletingLastPathComponent(),
                isLocked: item.isSealedWhole, close: { isChanging = false }
            ) { text in
                document.setProperty(source.field, text.map { .text($0) })
            }
        }
    }
}

struct NoteDetailView: View {
    @Environment(AppModel.self) private var model
    /// The main window showing the note; nil in a note's own window.
    @Environment(WindowModel.self) private var window: WindowModel?
    let item: BaseItem
    /// The note shown and its document. The view stays when the next note
    /// opens, editor included, and shows it once its document is ready:
    /// at once when it is open or was read ahead, otherwise a few
    /// milliseconds later, the note before staying until then.
    @State private var shown: BaseItem?
    @State private var document: NoteDocument?
    /// The title of the note shown, as typed.
    @State private var title = ""
    @FocusState private var isTitleFocused: Bool
    /// How far a note with a banner has scrolled, for its title.
    @State private var scroll = NoteScroll()
    /// A banner's picture that could not be read.
    @State private var failedBanner: URL?
    /// The banner comes and goes with web images.
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        Group {
            if let document, let shown {
                content(document, shown.id == item.id ? item : shown)
            } else {
                // A note opens in a few milliseconds; a spinner would only
                // flash.
                Color.clear
            }
        }
        .onAppear(perform: prepare)
        .onChange(of: item.id) { prepare() }
        .task(id: item.url) { await load() }
        .onDisappear { close(document) }
    }

    /// Shows the note in the same frame when it is already open or was
    /// read ahead.
    private func prepare() {
        if let ready = model.session?.readyDocument(at: item.url) {
            show(item, ready)
        }
        // A note just created opens with its title ready to be typed.
        if let window, window.titleFocusID == item.id {
            window.titleFocusID = nil
            Task {
                try? await Task.sleep(for: .milliseconds(120))
                isTitleFocused = true
            }
        }
    }

    private func load() async {
        guard let session = model.session else { return }
        if document?.url != item.url {
            do {
                let loaded = try await session.openDocument(at: item.url)
                // Another note was opened meanwhile.
                guard !Task.isCancelled else { return }
                show(item, loaded)
            } catch {
                guard !Task.isCancelled else { return }
                rename()
                close(document)
                (shown, document) = (nil, nil)
                model.show(error)
            }
        }
        window?.preloadNeighbors(of: item)
    }

    /// Shows `note` in place of the note shown, whose title, if still
    /// being typed, is given to it first.
    private func show(_ note: BaseItem, _ next: NoteDocument) {
        rename()
        if next !== document {
            close(document)
            scroll.move(to: 0, top: scroll.top)
        }
        document = next
        shown = note
        title = note.title
    }

    @ViewBuilder
    private func content(_ document: NoteDocument, _ note: BaseItem) -> some View {
        GeometryReader { proxy in
            let inset = max(28, (proxy.size.width - NoteLayout.columnWidth) / 2)
            let banner = banner(document, note)
            let bannerHeight = banner == nil ? 0 : NoteLayout.bannerHeight(width: proxy.size.width - inset * 2)
            VStack(alignment: .leading, spacing: 0) {
                NoteHeader(item: note) {
                    TextField("Untitled", text: $title)
                        .textFieldStyle(.plain)
                        .font(Theme.title)
                        .focused($isTitleFocused)
                        .onSubmit { isTitleFocused = false }
                        .onExitCommand {
                            title = note.title
                            isTitleFocused = false
                        }
                        .onChange(of: isTitleFocused) { _, isFocused in
                            if !isFocused { rename() }
                        }
                }
                .padding(.horizontal, inset)
                .padding(.top, NoteLayout.titleTop)
                .padding(.bottom, NoteLayout.titleBottom)
                .modifier(TitleUnderBanner(scroll: scroll, bannerHeight: bannerHeight))
                .zIndex(1)

                if document.isSealed {
                    // Locked: its properties show and change as usual, its
                    // text stays sealed until it is unlocked.
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            top(document, note, inset: inset, banner: banner, height: bannerHeight)
                            SealedText { model.unlock(note) }
                                .padding(.horizontal, inset)
                        }
                    }
                    .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
                        scroll.move(to: offset, top: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .modifier(ClippedUnderTitle(scroll: scroll, bannerHeight: bannerHeight))
                    .padding(.top, banner == nil ? 0 : -NoteLayout.titleHeight)
                } else {
                    // The properties scroll away with the text; the title stays.
                    MarkdownEditor(
                        document: document, horizontalInset: inset - 5,
                        header: AnyView(
                            top(document, note, inset: inset, banner: banner, height: bannerHeight).environment(model)),
                        // The properties observe the document themselves.
                        headerKey: HeaderKey(document: ObjectIdentifier(document), note: note,
                                             base: model.base(of: note), inset: inset,
                                             banner: banner, bannerHeight: bannerHeight),
                        onScroll: { [scroll] offset, top in scroll.move(to: offset, top: top) },
                        openLink: { model.openLink($0, from: note.url) },
                        completions: { model.linkCompletions(for: $0) },
                        saveImage: note.isLocked ? nil : { data, ext in model.saveImage(data, extension: ext, for: note) },
                        imageBase: note.isLocked ? nil : note.url.deletingLastPathComponent(),
                        resolveImage: { model.imageURL(for: $0, in: note.url.deletingLastPathComponent()) })
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .modifier(ClippedUnderTitle(scroll: scroll, bannerHeight: bannerHeight))
                        // Behind the title, which follows the banner.
                        .padding(.top, banner == nil ? 0 : -NoteLayout.titleHeight)
                }

                BacklinksBar(item: note)
                    .id(note.id)
                    .padding(.horizontal, inset)
            }
        }
    }

    /// What the properties above the text are made from (`MarkdownEditor.headerKey`).
    private struct HeaderKey: Hashable {
        var document: ObjectIdentifier
        var note: BaseItem
        var base: SidebarNode?
        var inset: CGFloat
        var banner: NoteBannerSource?
        var bannerHeight: CGFloat
    }

    /// The picture across the top, from the base's Image field; none for
    /// a note sealed whole, as on a card.
    private func banner(_ document: NoteDocument, _ note: BaseItem) -> NoteBannerSource? {
        guard !note.isSealedWhole else { return nil }
        return NoteBannerSource(document.note.frontmatter, config: model.base(of: note)?.config, failed: failedBanner) {
            model.imageURL(for: $0, in: note.url.deletingLastPathComponent())
        }
    }

    /// What scrolls away above the text: the banner, the room its title
    /// takes under it, and the properties.
    private func top(
        _ document: NoteDocument, _ note: BaseItem, inset: CGFloat, banner: NoteBannerSource?, height: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let banner {
                BannerHeader(document: document, item: note, base: model.base(of: note), source: banner, height: height) {
                    failedBanner = banner.url
                }
                .padding(.horizontal, inset)
                .padding(.top, NoteLayout.bannerTop)
                Color.clear.frame(height: NoteLayout.titleHeight)
            }
            properties(document, note, inset: inset, banner: banner?.field)
        }
    }

    private func properties(_ document: NoteDocument, _ note: BaseItem, inset: CGFloat, banner: String?) -> some View {
        PropertiesView(document: document, item: note, base: model.base(of: note), banner: banner)
            .padding(.leading, -6)
            .padding(.horizontal, inset)
            .padding(.top, 8)
            .padding(.bottom, 20)
    }

    /// Writes what was typed in a note this view lets go of, and keeps it
    /// ready to show again at once.
    private func close(_ document: NoteDocument?) {
        guard let document else { return }
        document.save()
        model.session?.keepReady(document)
    }

    /// Renames the note shown to the title typed.
    private func rename() {
        guard let shown else { return }
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != shown.title else {
            title = shown.title
            return
        }
        // Renamed once: the title stays as typed until the note is.
        self.shown?.title = trimmed
        model.renameItem(shown, to: trimmed)
    }
}

/// A PDF or image: its title on top, renamed in place as a note's, then
/// its properties, which scroll away with it, at a note's margins.
struct FileDetailView: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem
    /// The title, as typed.
    @State private var title = ""
    /// Renamed once: the file has moved, and this view goes with it.
    @State private var isRenamed = false
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            let inset = max(28, (proxy.size.width - NoteLayout.columnWidth) / 2)
            VStack(alignment: .leading, spacing: 0) {
                NoteHeader(item: item) {
                    TextField("Untitled", text: $title)
                        .textFieldStyle(.plain)
                        .font(Theme.title)
                        .focused($isTitleFocused)
                        .onSubmit { isTitleFocused = false }
                        .onExitCommand {
                            title = item.title
                            isTitleFocused = false
                        }
                        .onChange(of: isTitleFocused) { _, isFocused in
                            if !isFocused { rename() }
                        }
                }
                .padding(.horizontal, inset)
                .padding(.top, 16)
                .padding(.bottom, 8)
                preview(inset: inset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { title = item.title }
        .onDisappear(perform: rename)
    }

    @ViewBuilder
    private func preview(inset: CGFloat) -> some View {
        if item.isInLockedBase {
            // A file of a locked base has no `base.json` of its own to keep
            // values in.
            LockedFilePreview(item: item)
        } else if item.isLocked {
            // Locked on its own: its values show, its bytes once unlocked.
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    properties(inset: inset)
                    if item.isUnlocked {
                        LockedFilePreview(item: item)
                            .frame(minHeight: 480)
                    } else {
                        SealedText(isFile: true) { model.unlock(item) }
                            .padding(.horizontal, inset)
                    }
                }
            }
        } else if item.kind == .pdf {
            PDFPreview(url: item.url, header: AnyView(properties(inset: inset).environment(model)))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    properties(inset: inset)
                    AsyncImage(url: item.url) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, inset)
                }
            }
        }
    }

    /// As a note's properties: the same margins above, below and beside.
    private func properties(inset: CGFloat) -> some View {
        FilePropertiesView(item: item, base: model.base(of: item))
            .padding(.leading, -6)
            .padding(.horizontal, inset)
            .padding(.top, 8)
            .padding(.bottom, 20)
    }

    /// Renames the file to the title typed.
    private func rename() {
        guard !isRenamed else { return }
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != item.title else {
            title = item.title
            return
        }
        isRenamed = true
        model.renameItem(item, to: trimmed)
    }
}

/// A PDF decrypted in memory.
struct PDFDataPreview: NSViewRepresentable {
    let data: Data

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.backgroundColor = context.environment.notePage
        view.document = PDFDocument(data: data)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        view.backgroundColor = context.environment.notePage
    }
}

/// The top line of an open note or file: its title, marked if it is a
/// PDF or locked, its menu, and the buttons to widen or close the panel.
struct NoteHeader<Title: View>: View {
    @Environment(AppModel.self) private var model
    /// The main window showing the note; nil in a note's own window.
    @Environment(WindowModel.self) private var window: WindowModel?
    @Environment(\.isNotePanel) private var isNotePanel
    let item: BaseItem
    @ViewBuilder let title: () -> Title

    private var isExpanded: Bool { window?.isNoteExpanded ?? false }
    /// A note or file locked on its own opens and closes from its header;
    /// one of a locked base does with its base.
    private var hasLockButton: Bool { item.isLocked && !item.isInLockedBase && !item.isLegacyLocked }

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        HStack(spacing: 8) {
            title()
            if !hasLockButton { KindMark(item: item) }
            Spacer(minLength: 12)
            HStack(spacing: 10) {
                if hasLockButton {
                    Button {
                        if item.isUnlocked { model.relock(item) } else { model.unlock(item) }
                    } label: {
                        Label(item.isUnlocked ? "Lock" : "Unlock", systemImage: item.isUnlocked ? "lock.open" : "lock")
                    }
                    .buttonStyle(HeaderIconStyle())
                    .modifier(HeaderIconHover())
                    .help(item.isUnlocked ? String(localized: "Lock again") : String(localized: "Unlock with Touch ID"))
                }
                Menu {
                    NoteMenu(item: item)
                } label: {
                    Label("Note", systemImage: "ellipsis")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .buttonStyle(HeaderIconStyle())
                .modifier(HeaderIconHover())
                .help("Note actions")
                if let window {
                    Button {
                        window.isNoteExpanded.toggle()
                    } label: {
                        Label(
                            isExpanded ? String(localized: "Show Beside the View") : String(localized: "Full Page"),
                            systemImage: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(HeaderIconStyle())
                    .modifier(HeaderIconHover())
                    .help(isExpanded ? String(localized: "Show beside the view") : String(localized: "Full page"))
                    // In the note panel, the panel's own view takes Esc.
                    Button("Close", systemImage: "xmark", action: close)
                        .buttonStyle(HeaderIconStyle())
                        .modifier(HeaderIconHover())
                        .keyboardShortcut(isNotePanel ? nil : .cancelAction)
                        .help("Close")
                }
            }
            .labelStyle(.iconOnly)
            .padding(.trailing, 4)
        }
        .frame(height: 32)
    }

    /// Back to the view, the note closed.
    private func close() {
        window?.closeNote()
    }
}

/// A note header's button: its symbol alone, no container, lighter until
/// the pointer is over it.
private struct HeaderIconStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: 22, height: 22)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.35 : 1)
    }
}

/// How opaque a header button draws: half until the pointer is over it.
private struct HeaderIconHover: ViewModifier {
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .opacity(isEnabled ? (isHovered ? 1 : 0.5) : 0.25)
            .onHover { isHovered = $0 }
            .animation(Theme.quick, value: isHovered)
    }
}

/// Where a locked note's text, or a locked file, shows while it is
/// sealed: the same padlock, line and blue button as a locked base.
private struct SealedText: View {
    var isFile = false
    let unlock: () -> Void

    var body: some View {
        LockedPlaceholder(message: isFile ? String(localized: "This file is locked.") : String(localized: "This note is locked."), unlock: unlock)
            // The whole width of the note, so it sits in its middle rather
            // than at the left of the column it is in.
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
    }
}

/// The notes that link here, folded into one line under the editor.
struct BacklinksBar: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem
    @State private var links: [BaseItem] = []
    @State private var isOpen = false

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        VStack(alignment: .leading, spacing: 8) {
            if !links.isEmpty {
                Button {
                    withAnimation(Theme.motion) { isOpen.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(Theme.glyph)
                        Text(links.count == 1 ? "1 note links here" : "\(links.count) notes link here")
                            .font(Theme.smallMedium)
                        Image(systemName: "chevron.down")
                            .font(Theme.glyph)
                            .rotationEffect(.degrees(isOpen ? 0 : -90))
                    }
                    .foregroundStyle(Theme.secondaryText)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if isOpen {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(links) { link in
                            Button {
                                model.open(link)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(link.title)
                                        .font(Theme.bodyMedium)
                                    KindMark(item: link)
                                    Text(model.baseName(of: link))
                                        .font(Theme.small)
                                        .foregroundStyle(Theme.tertiaryText)
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .frame(height: 28)
                                .contentShape(.rect)
                                .hoverHighlight()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
        .padding(.vertical, links.isEmpty ? 0 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            if !links.isEmpty { Divider() }
        }
        .task(id: item.id) { links = await model.backlinks(for: item) }
        .onReceive(NotificationCenter.default.publisher(for: .vaultFilesChanged)) { _ in
            Task { links = await model.backlinks(for: item) }
        }
    }
}

/// A note opened in its own window by a double-click.
struct NoteWindow: View {
    @Environment(AppModel.self) private var model
    let path: String

    var body: some View {
        Group {
            if let item = model.item(atPath: path) {
                ItemDetailView(item: item)
                    .id(item.id)
            } else {
                EmptyState(
                    systemImage: "doc.text.magnifyingglass",
                    message: String(localized: "This note was moved or deleted."))
            }
        }
        .padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
        .environment(\.isNoteWindow, true)
        // Locked with the main windows: a note open on its own stayed
        // readable behind "Require Touch ID to Open Agate".
        .overlay {
            if model.isAppLocked {
                AppLockView()
            }
        }
    }
}
