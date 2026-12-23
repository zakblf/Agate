import Foundation
import Observation

/// An open note. There is one per file, shared by every view that shows it
/// (the panel, the full page, its own window), so two editors never write
/// over each other. Edits stay in memory and are written about 600 ms after
/// typing stops, every few seconds while it goes on, or at once with
/// `flush()`. A version that came from elsewhere meanwhile is merged in, or
/// kept as a copy: never lost.
@MainActor
@Observable
public final class NoteDocument {
    public private(set) var url: URL
    /// The note's title. A locked note keeps it inside its sealed file.
    public internal(set) var title: String
    public private(set) var note: Note
    public var text: String {
        get {
            access(keyPath: \.text)
            return storedText
        }
        set { setText(newValue, from: nil) }
    }
    /// The text, kept out of observation: an editor reads it through
    /// `untrackedText` and learns of changes through `watchText`, so
    /// that a key typed does not make SwiftUI lay out the views around
    /// it again.
    @ObservationIgnored private var storedText: String {
        get {
            if let typed = typedText {
                typedText = nil
                savedText = typed.read()
            }
            return savedText
        }
        set {
            typedText = nil
            savedText = newValue
        }
    }
    @ObservationIgnored private var savedText: String
    /// Where the text typed last is read from, once it is needed: copying
    /// a long note into a Swift string at each key took a sixth of the
    /// time a key takes.
    @ObservationIgnored private var typedText: (watcher: ObjectIdentifier, read: @MainActor () -> String)?
    /// What to tell each editor showing the note when its text changes
    /// other than by what was typed in it.
    @ObservationIgnored private var textWatchers: [ObjectIdentifier: @MainActor (String) -> Void] = [:]
    public internal(set) var isDirty = false
    /// The id of the key the note's text, or the whole note in a locked
    /// base, is sealed with; nil for a note in clear.
    public internal(set) var lockID: String?
    /// Whether the note's text is sealed and its key locked: `text` is
    /// then the sealed block, which the editor does not show, and only
    /// the properties can change.
    public internal(set) var isSealed = false

    /// The version on disk this document's edits are made from: what a
    /// version from elsewhere is merged against.
    @ObservationIgnored var saved: Note
    /// Writes started and not finished yet.
    @ObservationIgnored var writing = 0
    @ObservationIgnored var lastWrite = 0
    @ObservationIgnored var lastFinishedWrite = 0
    /// A change on disk arrived during a write; read again after it.
    @ObservationIgnored var needsReload = false
    @ObservationIgnored weak var session: VaultSession?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var isApplying = false
    /// Writes that failed in a row: the next try waits longer each time.
    @ObservationIgnored var failedWrites = 0

    /// When the first edit not written yet was made.
    @ObservationIgnored private var editedSince: ContinuousClock.Instant?

    static let saveDelay = Duration.milliseconds(600)
    /// The longest an edit waits to be written while typing goes on: the
    /// most a crash can lose.
    nonisolated(unsafe) static var longestSaveDelay = Duration.seconds(5)
    /// How long the first try after a failed write waits; each failure in
    /// a row doubles it, up to `longestRetryDelay`.
    nonisolated(unsafe) static var retryDelay = Duration.seconds(2)
    static let longestRetryDelay = Duration.seconds(60)

    init(url: URL, loaded: LoadedNote, session: VaultSession) {
        self.url = url
        self.title = loaded.title
        self.note = loaded.note
        self.savedText = loaded.note.body
        self.saved = loaded.note
        self.lockID = loaded.lockID
        self.isSealed = loaded.isSealed
        self.session = session
    }

    /// Whether the note is sealed whole, in a locked base: its title is
    /// sealed with its text.
    public var isLocked: Bool { url.pathExtension == VaultLayout.lockedNoteExtension }

    /// The note as shown now, properties and text: what is written, shown
    /// against another version, or exported.
    public var current: Note {
        var current = note
        current.body = text
        return current
    }

    public func setProperty(_ key: String, _ value: PropertyValue?) {
        guard note.frontmatter[key] != value else { return }
        note.frontmatter[key] = value
        edited()
    }

    /// Renames a locked note, whose title is sealed with its text.
    public func setLockedTitle(_ newTitle: String) {
        guard isLocked, newTitle != title else { return }
        title = newTitle
        edited()
    }

    /// The text, read without SwiftUI noticing: for an editor, which
    /// learns of changes through `watchText` instead.
    public var untrackedText: String { storedText }

    /// Calls `changed` with the new text each time it changes other than
    /// by `type(_:from:)` from `watcher`: a reload, a merge, or another
    /// editor showing the same note.
    public func watchText(_ watcher: AnyObject, _ changed: @escaping @MainActor (String) -> Void) {
        textWatchers[ObjectIdentifier(watcher)] = changed
    }

    /// Stops telling `watcher` of changes, and reads what it typed last:
    /// it may show another note next.
    public func stopWatchingText(_ watcher: AnyObject) {
        let id = ObjectIdentifier(watcher)
        if typedText?.watcher == id { _ = storedText }
        textWatchers[id] = nil
    }

    /// Text typed in an editor, `watcher`: the other editors are told,
    /// not this one.
    public func type(_ newText: String, from watcher: AnyObject) {
        setText(newText, from: ObjectIdentifier(watcher))
    }

    /// A key typed in an editor, `watcher`, whose text `read` gives: it is
    /// read only when needed, to be written or shown elsewhere, and at
    /// the latest when the editor stops watching (`stopWatchingText`).
    /// The other editors are told at once.
    public func typed(by watcher: AnyObject, read: @escaping @MainActor () -> String) {
        let id = ObjectIdentifier(watcher)
        guard !isSealed else {
            textWatchers[id]?(storedText)
            return
        }
        withMutation(keyPath: \.text) { typedText = (id, read) }
        let others = textWatchers.filter { $0.key != id }
        if !others.isEmpty {
            let text = storedText
            for changed in others.values { changed(text) }
        }
        edited()
    }

    private func setText(_ newText: String, from watcher: ObjectIdentifier?) {
        let oldText = storedText
        guard newText != oldText else { return }
        // A sealed text is never changed, only replaced once unlocked.
        if isSealed, !isApplying {
            if let watcher { textWatchers[watcher]?(oldText) }
            return
        }
        withMutation(keyPath: \.text) { storedText = newText }
        for (id, changed) in textWatchers where id != watcher { changed(newText) }
        if !isApplying { edited() }
    }

    /// Writes pending edits now, in the background.
    public func save() {
        write(waiting: false)
    }

    /// Writes pending edits now, before the note closes, moves or is
    /// renamed. Returns once they are on disk.
    public func flush() {
        write(waiting: true)
    }

    private func write(waiting: Bool) {
        saveTask?.cancel()
        editedSince = nil
        session?.write(self, waiting: waiting)
    }

    private func edited() {
        isDirty = true
        let now = ContinuousClock.now
        let since = editedSince ?? now
        editedSince = since
        scheduleSave(after: min(Self.saveDelay, max(.zero, Self.longestSaveDelay - (now - since))))
    }

    /// A write failed: its edits are tried again on their own, later each
    /// time, rather than wait for the next key typed or for the note to
    /// close, which could fail too.
    func retryAfterFailure() {
        failedWrites += 1
        let factor = 1 << min(failedWrites - 1, 10)
        scheduleSave(after: min(Self.retryDelay * factor, Self.longestRetryDelay))
    }

    private func scheduleSave(after delay: Duration) {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.write(waiting: false)
        }
    }

    /// Shows a version read from disk or merged, without counting it as an
    /// edit.
    func apply(_ fresh: Note) {
        isApplying = true
        note = fresh
        text = fresh.body
        isApplying = false
    }

    func moved(to newURL: URL, title newTitle: String) {
        url = newURL
        title = newTitle
    }
}

/// A note as read from disk, with its title.
struct LoadedNote: Sendable {
    var title: String
    var note: Note
    /// The id of the key it is sealed with, if it is locked.
    var lockID: String? = nil
    /// Whether its text is still sealed, its key being locked.
    var isSealed = false
}

/// An open document, held weakly: it lives as long as a view shows it.
struct WeakDocument {
    weak var value: NoteDocument?
}

extension Note {
    /// Same properties and text, however the YAML was written.
    func hasSameContent(as other: Note) -> Bool {
        frontmatter == other.frontmatter && body == other.body
    }
}
