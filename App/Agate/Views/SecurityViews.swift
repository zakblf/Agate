import AppKit
import SwiftUI
import VaultKit

/// Explains encryption before turning it on for the first time: three
/// lines, then Turn On.
struct EncryptionSetUpSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        FloatingWindow(title: String(localized: "Turn On Encryption")) {
            VStack(alignment: .leading, spacing: 10) {
                Line(symbol: "lock", text: String(localized: "Locked notes and bases are encrypted on disk and in iCloud."))
                Line(symbol: "eye", text: String(localized: "A locked note keeps its title and properties visible, so views can sort it. Lock its base to hide them too."))
                Line(symbol: "clock.arrow.circlepath", text: String(localized: "Copies made before a note was locked, in iCloud versions or Time Machine, stay as they were."))
                Line(symbol: "touchid", text: String(localized: "Touch ID unlocks them. They lock again after 5 minutes."))
                Line(symbol: "key", text: String(localized: "A recovery key of 24 words shows once. Write it down: it opens your locked notes on another device."))
                HStack {
                    Spacer()
                    // The recovery words replace this window.
                    Button("Turn On") { model.setUpEncryption() }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .accentTint()
                }
                .padding(.top, 4)
            }
            .frame(width: 400)
            .floatingPanel(padding: 18)
        }
    }
}

/// The 24 recovery words, shown once. No esc: only their own button
/// closes them.
struct RecoveryWordsSheet: View {
    @Environment(WindowModel.self) private var window
    let words: [String]
    @State private var copied = false

    var body: some View {
        FloatingWindow(title: String(localized: "Your Recovery Key"), closing: nil) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Write these 24 words down, in order. Agate will not show them again.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                        HStack(spacing: 8) {
                            Text("\(index + 1)")
                                .font(Theme.smallMedium.monospacedDigit())
                                .foregroundStyle(Theme.tertiaryText)
                                .frame(width: 16, alignment: .trailing)
                            Text(word)
                                .font(.body.weight(.medium).monospaced())
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 30)
                        .background(Theme.fill, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
                    }
                }
                .textSelection(.enabled)
                HStack(spacing: 8) {
                    Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        RecoveryPasteboard.copy(words.joined(separator: " "))
                        copied = true
                    }
                    .buttonBorderShape(.capsule)
                    Spacer()
                    Button("I Wrote Them Down") { window.sheet = nil }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .accentTint()
                }
            }
            .frame(width: 540)
            .floatingPanel(padding: 18)
        }
    }
}

/// Typing the recovery key on a Mac that does not have the vault key yet:
/// the words, how many are typed, and the arrow once there are 24.
struct RecoveryEntrySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        FloatingWindow(title: String(localized: "Enter Your Recovery Key")) {
            VStack(alignment: .leading, spacing: 12) {
                Text("This Mac does not have this vault’s key yet. Type the 24 words you wrote down.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    // Neither corrected nor learned by the spelling checker.
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .focused($isFocused)
                    .padding(8)
                    .frame(height: 96)
                    .background(Theme.fill, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
                HStack(spacing: 8) {
                    Text("\(wordCount) of 24 words")
                        .font(Theme.small.monospacedDigit())
                        .foregroundStyle(Theme.tertiaryText)
                    Spacer()
                    ArrowButton(title: String(localized: "Unlock"), isEnabled: wordCount == 24, action: unlock)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .frame(width: 440)
            .floatingPanel(padding: 18)
        }
        .onAppear { isFocused = true }
    }

    private var wordCount: Int {
        text.split(whereSeparator: { $0.isWhitespace || $0 == "," }).count
    }

    private func unlock() {
        if model.enterRecoveryKey(text) { window.sheet = nil }
    }
}

/// Covers the window while the app is locked.
struct AppLockView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        EmptyState(systemImage: "lock", message: String(localized: "Agate is locked."), actionTitle: String(localized: "Unlock"), isDefaultAction: true) {
            model.unlockApp()
        }
        .background(Theme.page)
        .onAppear { model.unlockApp() }
    }
}

/// What a locked base, note or file shows until it is unlocked: a small
/// padlock, one line and Unlock.
struct LockedPlaceholder: View {
    @Environment(AppModel.self) private var model
    /// The line, naming what is locked: "This note is locked.", or the
    /// base's name.
    var message = String(localized: "This note is locked.")
    let unlock: () -> Void

    var body: some View {
        EmptyState(
            systemImage: "lock",
            message: model.isEncryptionSetUp ? message : String(localized: "Encryption is not set up on this vault."),
            actionTitle: model.isEncryptionSetUp ? String(localized: "Unlock") : nil,
            action: unlock
        )
    }
}

/// A decrypted PDF or image from a locked base or note, shown from memory.
struct LockedFilePreview: View {
    @Environment(AppModel.self) private var model
    let item: BaseItem
    private enum Content { case pdf(Data), image(NSImage), unreadable }
    /// Nil while it is read.
    @State private var content: Content?

    var body: some View {
        Group {
            switch content {
            case .pdf(let data):
                PDFDataPreview(data: data)
            case .image(let image):
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding()
            case .unreadable:
                EmptyState(systemImage: "lock", message: String(localized: "This file can’t be read."))
            case nil:
                ProgressView()
            }
        }
        .task(id: item.id) {
            content = nil
            let read = await self.read()
            if !Task.isCancelled { content = read }
        }
    }

    /// Read and decrypted off the main thread.
    private func read() async -> Content {
        guard let store = model.store, let key = model.keyring.key(for: item.lockID) else { return .unreadable }
        let url = item.url
        let file = Task.detached(priority: .userInitiated) { try Locker(store: store, key: key).contents(of: url).data }
        guard let data = try? await file.value else { return .unreadable }
        return item.kind == .pdf ? .pdf(data) : NSImage(data: data).map(Content.image) ?? .unreadable
    }
}

/// A line of a floating window: a gray symbol, then a sentence.
private struct Line: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 18)
            Text(text)
                .font(Theme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The recovery key on the pasteboard: kept out of clipboard managers and
/// other devices, and cleared after a minute unless something else was
/// copied since.
enum RecoveryPasteboard {
    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        // This Mac only: not sent to nearby devices by Universal Clipboard.
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Clipboard managers leave items marked so out of their history.
        for type in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
            item.setString("", forType: NSPasteboard.PasteboardType(type))
        }
        pasteboard.writeObjects([item])
        let count = pasteboard.changeCount
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(60))
            if pasteboard.changeCount == count { pasteboard.clearContents() }
        }
    }
}
