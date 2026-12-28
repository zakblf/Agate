import ImageIO
import PDFKit
import SwiftUI
import UIKit
import VaultKit

/// What an item holds once read from disk or decrypted in memory. A note
/// is opened as a document instead, so it is not read here.
enum LoadedItem: Sendable {
    case note
    /// Decoded no larger than the screen shows it; nil when unreadable.
    case image(CGImage?)
    case pdf(PDFSource)
}

/// A PDF read from its file as pages are shown, or, when it is locked,
/// decrypted in memory.
enum PDFSource: Sendable {
    case file(URL)
    case data(Data)

    var file: URL? {
        if case .file(let url) = self { url } else { nil }
    }
}

enum ItemLoader {
    /// Reads an item, waiting for iCloud to bring it down first if needed.
    static func load(_ url: URL, store: VaultStore, key: VaultKey?) async throws -> LoadedItem {
        await waitForDownload(url)
        if url.pathExtension == VaultLayout.lockedNoteExtension {
            guard let key else { throw LockError.locked }
            let locker = Locker(store: store, key: key)
            // Only a locked file's sealed name says what it holds.
            let contents = try await runInBackground { try locker.contents(of: url) }
            switch ItemKind(fileExtension: (contents.name as NSString).pathExtension) {
            case .pdf: return .pdf(.data(contents.data))
            case .image:
                return .image(try await runInBackground { CoverPicture.decode(CGImageSourceCreateWithData(contents.data as CFData, nil), maxPixel: imagePixels) })
            default: return .note
            }
        }
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            return .pdf(.file(url))
        }
        if VaultLayout.imageExtensions.contains(ext) {
            return .image(try await runInBackground { CoverPicture.decode(url, maxPixel: imagePixels) })
        }
        return .note
    }

    /// The long side of the largest iPhone screen, in pixels: an image is
    /// shown no larger, so a 12-megapixel photo takes a third of its memory.
    private static let imagePixels = 2_800

    /// Puts a file that is still in iCloud at the head of the queue and
    /// waits for it, up to 30 seconds.
    static func waitForDownload(_ url: URL) async {
        let files = FileManager.default
        guard !files.fileExists(atPath: url.path) else { return }
        VaultSync.download(url)
        for _ in 0..<120 {
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            if files.fileExists(atPath: url.path) { return }
        }
    }
}

/// An item full screen: a note with its title, properties and Markdown
/// text, or a PDF or image preview.
struct NoteScreen: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let path: String

    private enum Content {
        case loading
        case locked
        case note(NoteDocument)
        case image(UIImage)
        case pdf(PDFSource)
        case failed(String)
    }

    @State private var currentPath: String?
    @State private var content: Content = .loading
    @State private var showsFieldsOrder = false
    /// Whether copies kept by a conflict sit next to the note.
    @State private var hasConflict = false

    /// The note shown, while it can be read: its conflicts are looked for.
    private var readableDocument: NoteDocument? {
        guard case .note(let document) = content, !document.isSealed, !document.isLocked else { return nil }
        return document
    }

    private var itemPath: String { currentPath ?? path }

    /// Whether the lock button shows at the top right: a note or file
    /// locked on its own.
    private var showsLockButton: Bool {
        guard let item = currentItem else { return false }
        return item.isLocked && !item.isInLockedBase && !item.isLegacyLocked
    }

    private var isEncrypted: Bool { itemPath.hasSuffix("." + VaultLayout.lockedNoteExtension) }

    var body: some View {
        Group {
            switch content {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .locked:
                LockedPlaceholder(message: lockedMessage) { await unlock() }
            case .note(let document):
                NoteEditor(
                    document: document, config: model.config(forItemAt: itemPath), path: itemPath,
                    unlock: { await unlock() })
            case .image(let image):
                // Its title, extension and values on top, then the
                // picture, scrolling as one page, as a note does.
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let item = currentItem {
                            FileHeader(item: item, config: model.config(forItemAt: itemPath), path: itemPath)
                        }
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
                            .padding(.horizontal, Theme.margin)
                            .padding(.bottom, Theme.margin)
                    }
                }
            case .pdf(let source):
                // Its title, its base and its values scroll with the pages,
                // as an image's do.
                PDFPreview(
                    source: source,
                    header: currentItem.map { item in
                        FileHeader(item: item, config: model.config(forItemAt: itemPath), path: itemPath)
                            .environment(model)
                            .environment(\.fieldSupport, FieldSupport(model))
                    })
                    // Read again from where the file went.
                    .id(source.file)
                    .ignoresSafeArea(edges: .bottom)
            case .failed(let message):
                EmptyState(systemImage: "doc", message: message)
            }
        }
        .background(Theme.page)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                // A note or file locked on its own opens and closes here;
                // one of a locked base does with its base.
                if let item = currentItem, showsLockButton {
                    Button {
                        Task {
                            if item.isUnlocked { model.relock(item) } else { await unlock() }
                        }
                    } label: {
                        Image(systemName: item.isUnlocked ? "lock.open" : "lock")
                    }
                    .accessibilityLabel(item.isUnlocked ? String(localized: "Lock") : String(localized: "Unlock"))
                }
                if hasConflict, let document = readableDocument {
                    Button {
                        Task { await model.present(.conflict, at: document.url) }
                    } label: {
                        Image(systemName: "arrow.triangle.merge")
                    }
                    .accessibilityLabel("Resolve Conflict")
                }
                Menu {
                    // First, as its properties are the top of the page.
                    if currentItem != nil, model.config(forItemAt: itemPath) != nil {
                        Button("Edit Properties", systemImage: "pencil") { showsFieldsOrder = true }
                        Divider()
                    }
                    if let item = currentItem {
                        ItemActionButtons(item: item, hasConflict: hasConflict) { dismiss() }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More")
            }
        }
        // One already read shows from the page's first frame, which slides in
        // whole rather than with a spinner.
        .onAppear {
            guard case .loading = content, !isEncrypted, let store = model.store,
                  let document = model.session?.readyDocument(at: store.url(forRelativePath: itemPath)) else { return }
            content = .note(document)
        }
        // Again when its key comes or goes, or a conversion moves it.
        .task(id: "\(itemPath)|\(model.keyring.ids.sorted())") {
            await load()
        }
        // Renamed or moved, here, from its menu or by an Undo.
        .onChange(of: model.moves.count) { currentPath = model.movedPath(itemPath) }
        .onChange(of: model.changeCount) {
            closeIfGone()
            Task { await checkConflict() }
        }
        .task(id: readableDocument.map { ObjectIdentifier($0) }) { await checkConflict() }
        .sheet(isPresented: $showsFieldsOrder) {
            FieldsOrderSheet(path: itemPath)
        }
        // Resolved, perhaps.
        .onChange(of: model.noteSheet == nil) { Task { await checkConflict() } }
        .onDisappear {
            if case .note(let document) = content { document.save() }
        }
    }

    /// Lists the note's folder, away from the screen's work.
    private func checkConflict() async {
        guard let document = readableDocument, let store = model.store else { return hasConflict = false }
        let url = document.url
        let copies = try? await runInBackground { NoteConflict.copies(of: url, store: store) }
        hasConflict = copies?.isEmpty == false
    }

    /// The item as the base lists it, for the actions menu. Trashing or
    /// locking it closes the screen, since the file moves.
    private var currentItem: BaseItem? {
        if let listed = model.item(atPath: itemPath) { return listed }
        guard let store = model.store else { return nil }
        let url = store.url(forRelativePath: itemPath)
        return BaseItem(
            id: itemPath, url: url, title: store.title(of: url),
            kind: isEncrypted ? .locked : .note, modified: Date(), created: Date(),
            tags: [], excerpt: "", properties: Frontmatter())
    }

    /// What a sealed item is called behind its padlock: its name, unless
    /// the first builds sealed that too.
    private var lockedMessage: String {
        guard let item = currentItem, !item.isLegacyLocked else { return String(localized: "This note is locked.") }
        return String(localized: "“\(item.title)” is locked.")
    }

    /// Unlocks the item shown, which a conversion from the first builds
    /// may move.
    private func unlock() async {
        guard let item = currentItem, let url = await model.unlock(item), let store = model.store else { return }
        currentPath = store.relativePath(of: url)
    }

    private func load() async {
        guard let store = model.store else { return }
        if isEncrypted {
            guard let key = model.unlockedKey(forItemAt: store.url(forRelativePath: itemPath)) else {
                content = .locked
                return
            }
            await show(store: store, key: key)
            return
        }
        // A note does not depend on the lock state: the session shows its
        // text, or its padlock, as its key comes and goes.
        if case .note = content { return }
        await show(store: store, key: nil)
    }

    private func show(store: VaultStore, key: VaultKey?) async {
        guard let session = model.session else { return }
        let url = store.url(forRelativePath: itemPath)
        // A note open elsewhere or read ahead shows at once.
        if let document = session.readyDocument(at: url) {
            content = .note(document)
            return
        }
        do {
            let loaded = try await ItemLoader.load(url, store: store, key: key)
            // Its key locked meanwhile: nothing decrypted is shown.
            guard !Task.isCancelled, key == nil || model.unlockedKey(forItemAt: url) == key else { return }
            switch loaded {
            case .note:
                let document = try await session.openDocument(at: url)
                guard !Task.isCancelled, key == nil || model.unlockedKey(forItemAt: url) == key else { return }
                content = .note(document)
            case .image(let image):
                if let image {
                    content = .image(UIImage(cgImage: image))
                } else {
                    content = .failed(String(localized: "This image could not be read."))
                }
            case .pdf(let source):
                content = .pdf(source)
            }
        } catch {
            content = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    /// After a sync pass or a change elsewhere: closes the screen when the
    /// item is gone. A newer text is taken by the document itself.
    private func closeIfGone() {
        let url: URL? = switch content {
        case .note(let document): document.url
        case .image, .pdf: model.store?.url(forRelativePath: model.movedPath(itemPath))
        case .loading, .locked, .failed: nil
        }
        if let url, !FileManager.default.fileExists(atPath: url.path) { dismiss() }
    }
}

/// Title, properties and the Markdown editor of one note, scrolling as
/// one page.
private struct NoteEditor: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    @Bindable var document: NoteDocument
    let config: BaseConfig?
    let path: String
    let unlock: () async -> Void
    @State private var title = ""
    /// Whether it was just made: its title takes the keyboard.
    @State private var isNew = false
    /// The title being given to the file, which the next change waits for.
    @State private var renaming: Task<Void, Never>?
    /// A banner's picture that could not be read.
    @State private var failedBanner: URL?
    /// The banner comes and goes with web images.
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    /// 16:9 on most iPhones.
    private static let bannerHeight: CGFloat = 208

    /// The picture across the top, from the base's Image field; none for a
    /// note sealed whole, as on a card.
    private var banner: NoteBannerSource? {
        let folder = document.url.deletingLastPathComponent()
        guard document.url.pathExtension != VaultLayout.lockedNoteExtension else { return nil }
        return NoteBannerSource(document.note.frontmatter, config: config, failed: failedBanner) {
            model.imageURL(for: $0, in: folder)
        }
    }

    var body: some View {
        Group {
            if document.isSealed {
                // Locked: its title and properties show and change as
                // usual, its text stays sealed until it is unlocked.
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        SealedText(unlock: unlock)
                    }
                }
            } else {
                MarkdownTextView(
                    document: document,
                    header: header
                        .environment(model)
                        .environment(\.fieldSupport, FieldSupport(model))
                        .environment(router),
                    pasteImage: { data, ext in await pasteImage(data, extension: ext) },
                    imageBase: document.lockID != nil ? nil : document.url.deletingLastPathComponent(),
                    // A locked note shows no image: a web one would be kept
                    // on disk in clear, as on the Mac.
                    resolveImage: document.lockID != nil ? nil : { model.imageURL(for: $0, in: document.url.deletingLastPathComponent()) },
                    openLink: { inner in
                        Task { if let id = await model.linkedNote(inner, from: path) { router.open(.note(id)) } }
                    },
                    completeLink: { model.linkCompletions(for: $0) }
                )
                // The text scrolls under the bar, as in a base.
                .ignoresSafeArea(.container, edges: .top)
            }
        }
        .onAppear {
            isNew = model.madeNote?.path == path
            model.madeNote = nil
            // Untitled until it is given one: the field is left empty.
            title = isNew && document.title.hasPrefix(L10n.untitled) ? "" : document.title
        }
        // Renamed from its menu, or by an Undo.
        .onChange(of: document.title) { _, name in
            if model.typedTitle == nil { title = name }
        }
        // Back while the title is still being typed: the field keeps its
        // focus as the page goes, so the note is named here.
        .onDisappear { commitTitle() }
    }

    private var header: some View {
        VStack(spacing: 0) {
            let banner = banner
            if let banner {
                BannerHeader(
                    document: document, field: config?.noteField(banner.field), url: banner.url,
                    height: Self.bannerHeight, fills: config?.bannerFills ?? false, onFail: { failedBanner = banner.url })
                    .padding(.horizontal, Theme.margin)
                    .padding(.top, 4)
            }
            noteHeader(banner: banner?.field)
        }
    }

    private func noteHeader(banner: String?) -> some View {
        NoteHeader(
            document: document, config: config, path: path, title: $title, isNew: isNew, banner: banner,
            commit: { commitTitle() },
            chooseBase: { base in
                Task {
                    // Under the name just typed.
                    await commitTitle().value
                    guard let store = model.store,
                          let item = model.item(atPath: store.relativePath(of: document.url)) else { return }
                    await model.move(item, to: base)
                }
            })
    }

    @discardableResult
    private func commitTitle() -> Task<Void, Never> {
        let previous = renaming
        let task = Task {
            await previous?.value
            await rename()
        }
        renaming = task
        return task
    }

    private func rename() async {
        // In the Trash since, it keeps the name it had.
        guard FileManager.default.fileExists(atPath: document.url.path) else { return }
        model.typedTitle = nil
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            // A new note may still be given one.
            if !isNew { title = document.title }
            return
        }
        guard clean != document.title else {
            title = clean
            return
        }
        if document.isLocked {
            document.setLockedTitle(clean)
            return
        }
        // The model writes pending edits first and moves the document.
        _ = await model.rename(at: document.url, to: clean)
        title = document.title
    }

    private func pasteImage(_ data: Data, extension ext: String) async -> String? {
        guard document.lockID == nil, !path.contains("." + VaultLayout.lockedBaseExtension + "/") else {
            model.errorMessage = String(localized: "Images can’t be pasted into an encrypted note: they would be saved in clear.")
            return nil
        }
        guard let store = model.store else { return nil }
        let base = document.url.deletingLastPathComponent()
        do {
            return try await runInBackground { try store.saveAsset(data, extension: ext, inBase: base) }
        } catch {
            model.show(error)
            return nil
        }
    }
}

/// The banner of a note, with what its menu does: the picture is changed
/// in a small sheet, as an Image property's.
private struct BannerHeader: View {
    let document: NoteDocument
    let field: FieldDefinition?
    let url: URL
    let height: CGFloat
    let fills: Bool
    let onFail: () -> Void
    @State private var isChanging = false

    var body: some View {
        NoteBanner(
            url: url, height: height, fills: fills,
            position: Binding(
                get: { document.note.frontmatter.bannerPosition },
                set: { document.setProperty(BannerPosition.key, $0.map { .text($0.rawValue) }) }),
            onFail: onFail,
            change: { isChanging = true },
            remove: { if let field { document.setProperty(field.id, nil) } })
        .sheet(isPresented: $isChanging) {
            if let field {
                VStack(alignment: .leading, spacing: 12) {
                    Text(field.name).font(.headline)
                    FieldEditor(field: field, value: document.note.frontmatter[field.id], startsEditing: true) { value in
                        document.setProperty(field.id, value)
                        isChanging = false
                    }
                    .padding(12)
                    .background(Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
                    .environment(\.imageFieldBase, document.lockID == nil ? document.url.deletingLastPathComponent() : nil)
                }
                .padding(20)
                .fittedSheet()
            }
        }
    }
}

/// The top of a note, above its text: its title, then its base and its
/// properties, which fold under it.
private struct NoteHeader: View {
    @Environment(MobileModel.self) private var model
    @Bindable var document: NoteDocument
    let config: BaseConfig?
    let path: String
    @Binding var title: String
    let isNew: Bool
    /// The Image field shown as a banner above it.
    var banner: String?
    let commit: () -> Void
    let chooseBase: (SidebarNode) -> Void
    @AppStorage("showsProperties") private var showsProperties = true
    @FocusState private var titleFocused: Bool
    @State private var made = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Title", text: $title, axis: .vertical)
                .font(.title.weight(.semibold))
                .focused($titleFocused)
                .submitLabel(.done)
                .onSubmit(commit)
                .onChange(of: isNew, initial: true) { _, isNew in
                    if isNew { titleFocused = true }
                }
                .onChange(of: titleFocused) { _, focused in
                    if !focused { commit() }
                }
                .onChange(of: title) { _, newValue in
                    if titleFocused, !document.isLocked { model.typedTitle = (document.url, newValue) }
                    // A Return in the vertical field ends the title.
                    if newValue.contains("\n") {
                        title = newValue.replacingOccurrences(of: "\n", with: "")
                        titleFocused = false
                    }
                }
                .padding(.horizontal, Theme.margin)
            .padding(.top, banner == nil ? 4 : 16)

            BacklinksMenu(path: path, title: document.title)
                .padding(.horizontal, Theme.margin)

            VStack(alignment: .leading, spacing: 0) {
                // A note in no base has nothing to fold.
                BaseRow(path: path, showsProperties: model.isInNoBase(path) ? nil : $showsProperties, choose: chooseBase)
                if showsProperties {
                    PropertiesEditor(document: document, config: config, path: path, banner: banner, made: isNew ? made : nil)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 6)
        }
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The top of a PDF or an image, as on the Mac: its title with its
/// extension ("PDF", "PNG"), its base, then its values, which fold as a
/// note's do. A file of a locked base has no `base.json` of its own to
/// keep values in, so it shows none.
private struct FileHeader: View {
    @Environment(MobileModel.self) private var model
    let item: BaseItem
    let config: BaseConfig?
    let path: String
    @AppStorage("showsProperties") private var showsProperties = true
    @State private var title = ""
    @FocusState private var isTitleFocused: Bool

    private var hasProperties: Bool { !item.isInLockedBase }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField("Title", text: $title, axis: .vertical)
                    .font(.title.weight(.semibold))
                    .lineLimit(3)
                    .submitLabel(.done)
                    .focused($isTitleFocused)
                    // A Return in the vertical field ends the title.
                    .onChange(of: title) { _, typed in
                        guard typed.contains("\n") else { return }
                        title = typed.replacingOccurrences(of: "\n", with: "")
                        isTitleFocused = false
                    }
                    .onChange(of: isTitleFocused) { _, isFocused in
                        if !isFocused { rename() }
                    }
                    .onChange(of: item.title, initial: true) { _, name in title = name }
                    // Its bytes name it while it is sealed.
                    .disabled(item.isClosed)
                KindMark(item: item)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 0) {
                BaseRow(path: path, showsProperties: hasProperties ? $showsProperties : nil) { base in
                    Task { await model.move(item, to: base) }
                }
                if hasProperties, showsProperties {
                    FileProperties(item: item, config: config)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 12)
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.page)
    }

    private func rename() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != item.title else { return title = item.title }
        Task { await model.rename(item, to: name) }
    }
}

/// The notes that link to this one, as on the Mac: a count under the title,
/// whose menu opens them. Nothing shows without any.
private struct BacklinksMenu: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let path: String
    let title: String
    @State private var links: [BaseItem] = []

    var body: some View {
        // Always there, for its task to run.
        VStack(spacing: 0) {
            if !links.isEmpty {
                Menu {
                    Section(Counts.notesLinkingHere(links.count)) {
                        ForEach(links) { link in
                            Button {
                                router.open(.note(link.id))
                            } label: {
                                Text(link.title)
                                Text(model.baseName(ofItemAt: link.id))
                            }
                        }
                    }
                } label: {
                    Label("\(links.count)", systemImage: "arrow.uturn.backward")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(.top, 6)
                .accessibilityLabel(Counts.notesLinkingHere(links.count))
            }
        }
        .task(id: "\(path)\n\(title)") { links = await model.backlinks(toNoteAt: path, titled: title) }
    }
}

/// Where a locked note's text shows while it is sealed: the same
/// padlock, line and accent button as a locked base.
private struct SealedText: View {
    let unlock: () async -> Void

    var body: some View {
        LockedPlaceholder(message: String(localized: "This note is locked."), unlock: unlock)
            // The whole width of the note, so it sits in its middle rather
            // than at the left of the column it is in.
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
    }
}

/// A PDF's pages, under a header that scrolls with them.
struct PDFPreview<Header: View>: UIViewRepresentable {
    let source: PDFSource
    let header: Header?

    func makeUIView(context: Context) -> HeaderPDFView<Header> {
        let view = HeaderPDFView<Header>()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        switch source {
        case .file(let url): view.document = PDFDocument(url: url)
        case .data(let data): view.document = PDFDocument(data: data)
        }
        return view
    }

    func updateUIView(_ view: HeaderPDFView<Header>, context: Context) {
        view.backgroundColor = Theme.pageColor
        view.show(header)
    }
}

/// The header sits over the pages in the room their scroll view leaves
/// above them: it moves up with them, and neither grows nor slides sideways
/// as they are zoomed.
final class HeaderPDFView<Header: View>: PDFView {
    private var host: UIHostingController<Header>?
    private var height: CGFloat = 0
    private var sideways: NSKeyValueObservation?

    private var scroller: UIScrollView? { subviews.lazy.compactMap { $0 as? UIScrollView }.first }

    func show(_ header: Header?) {
        guard let header else { return }
        if let host {
            host.rootView = header
        } else {
            let host = UIHostingController(rootView: header)
            host.view.backgroundColor = .clear
            // The bar over the page is not over the header.
            host.safeAreaRegions = []
            host.sizingOptions = .intrinsicContentSize
            self.host = host
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let host, let scroller, bounds.width > 0 else { return }
        if host.view.superview !== scroller {
            scroller.addSubview(host.view)
            sideways = scroller.observe(\.contentOffset) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.placeHeader() }
            }
        }
        let fitted = host.sizeThatFits(in: CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height
        if abs(fitted - height) > 0.5 {
            // At the top, it stays there as the header grows or folds.
            let isAtTop = scroller.contentOffset.y <= -scroller.adjustedContentInset.top + 1
            height = fitted
            scroller.contentInset.top = fitted
            if isAtTop { scroller.contentOffset.y = -scroller.adjustedContentInset.top }
        }
        placeHeader()
    }

    private func placeHeader() {
        guard let host, let scroller else { return }
        let frame = CGRect(x: scroller.contentOffset.x, y: -height, width: bounds.width, height: height)
        if host.view.frame != frame { host.view.frame = frame }
    }
}
