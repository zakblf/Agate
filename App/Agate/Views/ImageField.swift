import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VaultKit

extension AppModel {
    /// The file or web address an Image value of `item` shows.
    /// Remembered until the vault's images change, so drawing a cell does
    /// not ask the disk whether its file exists.
    func imageURL(for raw: String?, in base: URL) -> URL? {
        guard let raw else { return nil }
        let key = base.path + "\n" + raw
        if let known = imageURLs[key] { return known }
        let url = ImageSource.resolve(raw, base: base, vault: store?.root, byName: imageFiles)
        imageURLs[key] = .some(url)
        return url
    }

    /// Copies an image chosen or dropped from anywhere on the Mac into the
    /// base's `.assets/` folder, so the vault keeps it (and the iPhone sees
    /// it). Returns the value to store in the field. An encrypted note
    /// gets none, so no image is saved in clear.
    func importImage(from file: URL, into base: URL, locked: Bool = false) -> String? {
        guard let store else { return nil }
        guard !locked else { show(LockError.imageInLockedItem); return nil }
        let accessing = file.startAccessingSecurityScopedResource()
        defer { if accessing { file.stopAccessingSecurityScopedResource() } }
        let path = file.standardizedFileURL.path
        let vault = store.root.standardizedFileURL.path + "/"
        if path.hasPrefix(vault) {
            // Already in the vault: point to it rather than copying.
            let basePath = base.standardizedFileURL.path + "/"
            return path.hasPrefix(basePath) ? String(path.dropFirst(basePath.count)) : String(path.dropFirst(vault.count))
        }
        do {
            let data = try Data(contentsOf: file)
            let stored = try store.addAsset(data, named: file.lastPathComponent, inBase: base)
            refreshImageFiles()
            return stored
        } catch {
            show(error)
            return nil
        }
    }

    func importImage(data: Data, extension ext: String, into base: URL, locked: Bool = false) -> String? {
        guard let store else { return nil }
        guard !locked else { show(LockError.imageInLockedItem); return nil }
        do {
            let path = try store.addAsset(data, named: "Image.\(ext)", inBase: base)
            refreshImageFiles()
            return path
        } catch {
            show(error)
            return nil
        }
    }
}

/// A small rounded picture of an image value, gray until it is decoded;
/// nothing when it cannot be shown.
struct ImageThumb: View {
    let url: URL?
    var size: CGFloat = 22
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if !failed {
                Theme.fill
                    .overlay {
                        if let image {
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFill()
                        }
                    }
                    .frame(width: size, height: size)
                    .clipShape(.rect(cornerRadius: Theme.cellRadius))
            }
        }
        .task(id: url) {
            image = nil
            failed = false
            guard let url else { failed = true; return }
            image = CoverCache.shared.cached(url)
            if image == nil { image = await CoverCache.shared.load(url, maxPixel: 200) }
            failed = image == nil
        }
    }
}

/// The value of an Image field in a note or a table cell: its thumbnail
/// and name. A click opens the editor; an image or a link can be dropped
/// on it.
struct ImageFieldControl: View {
    @Environment(AppModel.self) private var model
    let value: String?
    let base: URL
    /// An encrypted note's field, which takes links but no image file.
    var isLocked = false
    var isCompact = false
    /// Whether the field shows as its notes' banner, to turn it on or off;
    /// nil for no such choice.
    var isBanner: Binding<Bool>?
    /// Changes when the table asks the cell to start editing.
    var editToken: Int?
    let onChange: (String?) -> Void
    @State private var isEditing = false
    @State private var isTargeted = false
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    var body: some View {
        Button { isEditing = true } label: {
            HStack(spacing: 8) {
                if let value {
                    // A picture on the web shows its site alone while web
                    // images are off.
                    if let url = model.imageURL(for: value, in: base), url.isFileURL || loadsWebImages {
                        ImageThumb(url: url, size: isCompact ? 20 : 24)
                    }
                    Text(ImageSource.label(for: value))
                        .foregroundStyle(isCompact ? Color.primary : Theme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Text("Empty").foregroundStyle(Theme.tertiaryText)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
            .background(isTargeted ? Theme.accentFill : .clear, in: Theme.rowShape)
            .contentShape(.rect)
            .hoverHighlight()
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isEditing, arrowEdge: .bottom) {
            ImageValueEditor(
                value: value, base: base, isLocked: isLocked, isBanner: isBanner, close: { isEditing = false }, onChange: onChange)
        }
        .onChange(of: editToken) { _, token in if token != nil { isEditing = true } }
        .onDrop(of: [.fileURL, .url, .image], isTargeted: $isTargeted) { providers in
            ImageDrop.read(providers, model: model, base: base, locked: isLocked) { newValue in
                if let newValue { onChange(newValue) }
            }
            return true
        }
    }
}

/// The editor of an Image value: a large preview, a field for a link or a
/// path, and buttons to choose a file or remove the image.
struct ImageValueEditor: View {
    @Environment(AppModel.self) private var model
    let value: String?
    let base: URL
    var isLocked = false
    /// See `ImageFieldControl.isBanner`.
    var isBanner: Binding<Bool>?
    let close: () -> Void
    let onChange: (String?) -> Void
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let value {
                PreviewImage(url: model.imageURL(for: value, in: base))
            }
            TextField("Link or path", text: $draft, prompt: Text("https://… or /Users/…/image.jpg"))
                .textFieldStyle(.gray)
                .onSubmit(commit)
            Text("A web link stays a link. A file from this Mac is copied into the base, so your iPhone sees it too.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let isBanner {
                Toggle("Show as Banner", isOn: isBanner)
                    .toggleStyle(.box)
            }
            HStack(spacing: 8) {
                Button("Choose File…") { choose() }
                if value != nil {
                    Button("Remove", role: .destructive) {
                        onChange(nil)
                        close()
                    }
                }
                Spacer()
                Button("Done", action: commit)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .accentTint()
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear { draft = value ?? "" }
    }

    private func commit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if text != (value ?? "") {
            if text.isEmpty {
                onChange(nil)
            } else if let url = model.imageURL(for: text, in: base), url.isFileURL,
                      !FileManager.default.isReadableFile(atPath: url.path) {
                // A file the sandbox cannot read yet: ask for it once.
                choose(startingAt: url)
                return
            } else {
                onChange(text)
            }
        }
        close()
    }

    private func choose(startingAt start: URL? = nil) {
        // The open panel is modal; close this editor first.
        close()
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose an Image")
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if let start {
            panel.directoryURL = start.deletingLastPathComponent()
            panel.nameFieldStringValue = start.lastPathComponent
            panel.message = String(localized: "Agate needs your permission to read this file. Select it to copy it into the base.")
        }
        guard panel.runModal() == .OK, let file = panel.url,
              let stored = model.importImage(from: file, into: base, locked: isLocked) else { return }
        onChange(stored)
    }
}

/// A larger preview inside the editor.
private struct PreviewImage: View {
    let url: URL?
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 180)
                    .clipShape(.rect(cornerRadius: Theme.controlRadius))
            } else if failed {
                Label("This image cannot be shown", systemImage: "exclamationmark.triangle")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(Theme.fill, in: .rect(cornerRadius: Theme.controlRadius))
            } else {
                Theme.fill
                    .frame(height: 120)
                    .clipShape(.rect(cornerRadius: Theme.controlRadius))
            }
        }
        .task(id: url) {
            guard let url else { failed = true; return }
            image = CoverCache.shared.cached(url)
            if image == nil { image = await CoverCache.shared.load(url) }
            failed = image == nil
        }
    }
}

/// Reads what was dropped on an Image field: a file (copied into the base),
/// a web link (kept as a link) or raw image data (saved in the base).
@MainActor
enum ImageDrop {
    static func read(
        _ providers: [NSItemProvider], model: AppModel, base: URL, locked: Bool = false,
        completion: @escaping @MainActor (String?) -> Void
    ) {
        guard let provider = providers.first else { return completion(nil) }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                Task { @MainActor in
                    completion(url.flatMap { model.importImage(from: $0, into: base, locked: locked) })
                }
            }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                Task { @MainActor in completion(url?.absoluteString) }
            }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.png.identifier) { data, _ in
                Task { @MainActor in
                    completion(data.flatMap { model.importImage(data: $0, extension: "png", into: base, locked: locked) })
                }
            }
        } else {
            completion(nil)
        }
    }
}
