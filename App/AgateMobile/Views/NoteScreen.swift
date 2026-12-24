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
                return .image(try await runInBackground { decode(CGImageSourceCreateWithData(contents.data as CFData, nil)) })
            default: return .note
            }
        }
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            return .pdf(.file(url))
        }
        if VaultLayout.imageExtensions.contains(ext) {
            return .image(try await runInBackground { decode(CGImageSourceCreateWithURL(url as CFURL, nil)) })
        }
        return .note
    }

    /// The long side of the largest iPhone screen, in pixels: an image is
    /// shown no larger, so a 12-megapixel photo takes a third of its memory.
    private static let imagePixels = 2_800

    private static func decode(_ source: CGImageSource?) -> CGImage? {
        guard let source else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: imagePixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Puts a file that is still in iCloud at the head of the queue and
    /// waits for it, up to 30 seconds.
    static func waitForDownload(_ url: URL) async {
        let files = FileManager.default
        guard !files.fileExists(atPath: url.path) else { return }
        VaultSync.download(url)
        for _ in 0..<120 {
            try? await Task.sleep(for: .milliseconds(250))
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
    @State private var showsHistory = false
    @State private var showsConflict = false
    @State private var showsFieldsOrder = false
    /// Whether copies kept by a conflict sit next to the note.
    @State private var hasConflict = false

    /// The note shown, while it can be read: history, conflicts and export
    /// are for it.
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

    /// How many buttons the bar holds at the right: More, then the lock
    /// and the conflict when they show.
    private var trailingButtons: Int {
        1 + (showsLockButton ? 1 : 0) + (hasConflict && readableDocument != nil ? 1 : 0)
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
                    trailingButtons: trailingButtons,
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
                            .clipShape(.rect(cornerRadius: Theme.smallRadius, style: .continuous))
                            .padding(.horizontal, Theme.margin)
                            .padding(.bottom, Theme.margin)
                    }
                }
            case .pdf(let source):
                // The pages scroll on their own under the header, whose
                // values scroll in a short box, so the pages keep the
                // screen.
                VStack(spacing: 0) {
                    if let item = currentItem {
                        FileHeader(item: item, config: model.config(forItemAt: itemPath), path: itemPath, maxHeight: 160)
                    }
                    PDFPreview(source: source)
                        .ignoresSafeArea(edges: .bottom)
                }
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
                if hasConflict, readableDocument != nil {
                    Button {
                        showsConflict = true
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
                    if let document = readableDocument {
                        Button("Version History", systemImage: "clock.arrow.circlepath") { showsHistory = true }
                        if hasConflict {
                            Button("Resolve Conflict", systemImage: "arrow.triangle.merge") { showsConflict = true }
                        }
                        Menu("Export", systemImage: "square.and.arrow.up") {
                            ForEach(NoteExport.Format.allCases) { format in
                                Button(format.title) { NoteScreens.export(document, as: format, model: model) }
                            }
                        }
                        Divider()
                    }
                    if let item = currentItem {
                        ItemActionButtons(item: item) { dismiss() }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More")
            }
        }
        // Again when its key comes or goes, or a conversion moves it.
        .task(id: "\(itemPath)|\(model.keyring.ids.sorted())") {
            await load()
        }
        // Renamed or moved, here, from its menu or by an Undo.
        .onChange(of: model.moves.count) { currentPath = model.movedPath(itemPath) }
        .onChange(of: model.changeCount) {
            closeIfGone()
            checkConflict()
        }
        .task(id: readableDocument.map { ObjectIdentifier($0) }) { checkConflict() }
        .sheet(isPresented: $showsHistory) {
            if let document = readableDocument {
                VersionHistoryScreen(document: document)
            }
        }
        .sheet(isPresented: $showsFieldsOrder) {
            FieldsOrderSheet(path: itemPath)
        }
        .sheet(isPresented: $showsConflict, onDismiss: checkConflict) {
            if let document = readableDocument {
                ConflictScreen(document: document)
            }
        }
        .onDisappear {
            if case .note(let document) = content { document.save() }
        }
    }

    private func checkConflict() {
        guard let document = readableDocument, let session = model.session else { return hasConflict = false }
        hasConflict = !session.conflictCopies(of: document).isEmpty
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
        guard case .note(let document) = content else { return }
        if !FileManager.default.fileExists(atPath: document.url.path) {
            dismiss()
        }
    }
}

/// Title, properties and the Markdown editor of one note, scrolling as
/// one page. Once the title is under the bar, it shows small in the bar.
private struct NoteEditor: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    @Bindable var document: NoteDocument
    let config: BaseConfig?
    let path: String
    /// How many buttons the bar holds at the right, which the title in the
    /// bar leaves room for: wider, it pushed them into the bar's own
    /// "…" menu, More then a menu inside it.
    var trailingButtons = 1
    let unlock: () async -> Void
    @State private var title = ""
    /// Whether it was just made: its title takes the keyboard.
    @State private var isNew = false
    /// The title being given to the file, which the next change waits for.
    @State private var renaming: Task<Void, Never>?
    /// Whether the large title has scrolled under the bar.
    @State private var isTitleHidden = false
    /// Bumped when the header changes height, so the text moves with it.
    @State private var headerHeight: CGFloat = 0
    @State private var pageWidth: CGFloat = 402
    /// The status bar and the bar, which the banner goes up under.
    @State private var topInset: CGFloat = 116
    @State private var pull = BannerPull()
    /// A banner's picture that could not be read.
    @State private var failedBanner: URL?
    /// The banner comes and goes with web images.
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    private static let bannerHeight: CGFloat = 270

    /// How far the text scrolls before the title is under the bar.
    private var titleBottom: CGFloat {
        44 + (banner == nil ? 0 : max(Self.bannerHeight - topInset, 0) + 8)
    }

    /// The picture across the top, from the base's Image field; none for a
    /// note sealed whole, as on a card.
    private var banner: NoteBannerSource? {
        let folder = document.url.deletingLastPathComponent()
        guard document.url.pathExtension != VaultLayout.lockedNoteExtension else { return nil }
        return NoteBannerSource(document.note.frontmatter, config: config, failed: failedBanner) {
            model.imageURL(for: $0, in: folder)
        }
    }

    /// The title's width in the bar: the page less Back on the left and
    /// the buttons on the right, each about 44 points in their glass.
    private var titleWidth: CGFloat {
        pageWidth - Theme.margin * 2 - 52 - 12 - (52 + CGFloat(trailingButtons - 1) * 44) - 12
    }

    var body: some View {
        // Worked out here, not at each step of the scroll.
        let titleBottom = self.titleBottom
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
                        .environment(router)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { headerHeight = $0 },
                    onScroll: { offset in
                        let pulled = max(-offset, 0)
                        if pulled != pull.distance { pull.distance = pulled }
                        let hidden = offset > titleBottom
                        if hidden != isTitleHidden {
                            withAnimation(Theme.motion) { isTitleHidden = hidden }
                        }
                    },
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
                // The text scrolls under the bar, which blurs it softly, as
                // in a base: the title in the bar has nothing behind it.
                .ignoresSafeArea(.container, edges: .top)
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { pageWidth = $0 }
        .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.top }) { if $0 > 0 { topInset = $0 } }
        .toolbar {
            // On the left, right after Back, as a base's name is.
            ToolbarItem(placement: .topBarLeading) {
                Text(document.title)
                    .font(.headline)
                    .lineLimit(1)
                    .frame(width: max(60, titleWidth), alignment: .leading)
                    .opacity(isTitleHidden ? 1 : 0)
                    .offset(y: isTitleHidden ? 0 : 8)
                    .accessibilityHidden(!isTitleHidden)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .onAppear {
            isNew = model.newNotePath == path
            model.newNotePath = nil
            // Untitled until it is given one: the field is left empty.
            title = isNew && document.title.hasPrefix(L10n.untitled) ? "" : document.title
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
                    document: document, path: path, field: config?.field(banner.field), url: banner.url,
                    height: Self.bannerHeight, topInset: topInset, pull: pull,
                    onFail: { failedBanner = banner.url })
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
/// in a small sheet, as an Image property's, and left among the properties
/// of every note of the base when it is not wanted across the top.
private struct BannerHeader: View {
    @Environment(MobileModel.self) private var model
    let document: NoteDocument
    let path: String
    let field: FieldDefinition?
    let url: URL
    let height: CGFloat
    let topInset: CGFloat
    let pull: BannerPull
    let onFail: () -> Void
    @State private var isChanging = false

    var body: some View {
        NoteBanner(
            url: url, height: height, underBar: topInset,
            // Between Back and More, under the status bar.
            pictureTop: max(topInset - 48, 16), pull: pull, onFail: onFail,
            change: { isChanging = true },
            showAsProperty: { Task { await model.updateNoteProperties(forItemAt: path) { $0.banner = BaseConfig.noBanner } } },
            remove: { if let field { document.setProperty(field.id, nil) } })
        .sheet(isPresented: $isChanging) {
            if let field {
                VStack(alignment: .leading, spacing: 12) {
                    Text(field.name).font(.headline)
                    FieldEditor(field: field, value: document.note.frontmatter[field.id]) { value in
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

/// The top of a note, above its text: its title, the Properties switch,
/// then its base and its properties, or its base alone when it is in none.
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
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isInNoBase: Bool { model.isInNoBase(path) }
    /// A note in no base always shows where to give it one.
    private var showsRows: Bool { showsProperties || isInNoBase }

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
                .padding(.top, banner == nil ? 4 : 12)

            // At the largest text sizes, the Properties switch goes under
            // the base's name.
            let isStacked = typeSize.isAccessibilitySize
            let line = isStacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 6))
            line {
                if document.lockID != nil {
                    Label("Encrypted", systemImage: document.isSealed ? "lock.fill" : "lock.open")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.secondaryText)
                    if !isStacked, !showsRows {
                        Text("·").foregroundStyle(Theme.tertiaryText)
                    }
                }
                // Its own row says it while the properties show.
                if !showsRows {
                    Text(model.baseName(ofItemAt: path))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                BacklinksMenu(path: path, title: document.title)
                if !isStacked {
                    Spacer()
                }
                if !isInNoBase { PropertiesSwitch(isOn: $showsProperties) }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 6)

            if showsRows {
                VStack(alignment: .leading, spacing: 0) {
                    BaseRow(path: path, choose: chooseBase)
                    PropertiesEditor(document: document, config: config, maxHeight: nil, path: path, banner: banner)
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 10)
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Shows or folds the properties. They show or go at once, nothing sliding
/// as they show; as they go, the text slides up into the room. Animated
/// here, the rows and the line under them would slide inside the header.
private struct PropertiesSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 4) {
                Text("Properties")
                Image(systemName: "chevron.down")
                    .rotationEffect(.degrees(isOn ? 0 : -90))
                    .animation(Theme.motion, value: isOn)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .frame(minHeight: Theme.pillHeight)
            // As tall as its text, whatever the line above offers.
            .fixedSize(horizontal: false, vertical: true)
            .background(Theme.fill, in: .capsule)
        }
        .buttonStyle(StillButtonStyle())
    }
}

/// The top of a PDF or an image, as on the Mac: its title with its
/// extension ("PDF", "PNG"), its base and the Properties switch, then its
/// values, which fold as a note's do. A file of a locked base has no
/// `base.json` of its own to keep values in, so it shows none.
private struct FileHeader: View {
    @Environment(MobileModel.self) private var model
    let item: BaseItem
    let config: BaseConfig?
    let path: String
    /// How tall the values grow before they scroll; nil grows with them.
    var maxHeight: CGFloat?
    @AppStorage("showsProperties") private var showsProperties = true
    @Environment(\.dynamicTypeSize) private var typeSize

    private var hasProperties: Bool { !item.isInLockedBase }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.title)
                    .font(.title.weight(.semibold))
                    .lineLimit(3)
                KindMark(item: item)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 4)

            let isStacked = typeSize.isAccessibilitySize
            let line = isStacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 6))
            line {
                if !hasProperties || !showsProperties {
                    Text(model.baseName(ofItemAt: path))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                if !isStacked {
                    Spacer()
                }
                if hasProperties {
                    PropertiesSwitch(isOn: $showsProperties)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 6)

            if hasProperties, showsProperties {
                VStack(alignment: .leading, spacing: 0) {
                    BaseRow(path: path) { base in Task { await model.move(item, to: base) } }
                    FileProperties(item: item, config: config, maxHeight: maxHeight)
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 10)
            }
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.page)
    }
}

/// The notes that link to this one, as on the Mac: a count beside the
/// base's name, whose menu opens them. Nothing shows without any.
private struct BacklinksMenu: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let path: String
    let title: String
    @State private var links: [BaseItem] = []

    var body: some View {
        Group {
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

struct PDFPreview: UIViewRepresentable {
    let source: PDFSource

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = Theme.pageColor
        switch source {
        case .file(let url): view.document = PDFDocument(url: url)
        case .data(let data): view.document = PDFDocument(data: data)
        }
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        view.backgroundColor = Theme.pageColor
    }
}
