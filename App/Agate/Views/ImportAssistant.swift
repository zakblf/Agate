import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// Importing notes, in as few steps as it takes. With no vault open, the
// welcome screen makes a vault on the page itself: its name and place sit
// beside the button, and a folder of notes or an Obsidian vault, picked or
// dropped, turns the page into a preview of its bases. Creating it opens
// the vault, and a toast says what was imported. Over a vault, a sheet
// does the same, or turns the vault's own folders into bases.

// MARK: With no vault open

/// The welcome screen: makes a vault, empty or from notes elsewhere, or
/// opens one, without leaving the page.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    /// What the notes picked would become, while it is previewed.
    @State private var plan: VaultConverter.Plan?
    @State private var reader = PlanReader()
    /// Whether the name and place of an empty vault are shown.
    @State private var isNaming = false
    @State private var name = ""
    @State private var location = VaultLocation.initial
    @State private var isWorking = false
    @State private var isDropTargeted = false
    @State private var errorText: String?
    @FocusState private var isNameFocused: Bool
    /// Whether the look was picked on the first welcome screen, once.
    @AppStorage("didPersonalize") private var didPersonalize = false
    /// The step left with Back, which Forward comes back to.
    @State private var ahead: WelcomeStep?
    /// The preview left with Back, shown again by Forward.
    @State private var leftPlan: VaultConverter.Plan?

    var body: some View {
        Group {
            if let plan {
                review(plan)
                    .transition(.opacity)
            } else if !didPersonalize {
                PersonalizeScreen {
                    ahead = nil
                    didPersonalize = true
                }
                    .transition(.opacity)
            } else {
                startScreen
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .showsImportProgress()
        // The whole window takes a dropped folder; the Import door lights
        // while one is held over it.
        .dropDestination(for: URL.self) { urls, _ in
            guard plan == nil, didPersonalize, !isWorking, let url = urls.first, url.isFolder else { return false }
            read(url)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .animation(Theme.quick, value: isDropTargeted)
        .animation(Theme.motion, value: plan == nil)
        .animation(Theme.motion, value: isNaming)
        .animation(Theme.motion, value: didPersonalize)
        .onChange(of: step, initial: true) { publishSteps() }
        .onChange(of: ahead) { publishSteps() }
    }

    // MARK: Steps

    /// Where the welcome stands.
    private var step: WelcomeStep {
        if plan != nil { return .review }
        if !didPersonalize { return .personalize }
        return isNaming ? .naming : .doors
    }

    /// Tells the toolbar's arrows where they lead.
    private func publishSteps() {
        let steps = model.welcomeSteps
        steps.canGoBack = step != .personalize
        steps.canGoForward = ahead != nil
        steps.back = { goBack() }
        steps.forward = { goForward() }
    }

    /// One step back: the preview or the name to the doors, the doors to
    /// Make Agate Yours.
    private func goBack() {
        guard !isWorking else { return }
        let current = step
        switch current {
        case .personalize:
            return
        case .doors:
            didPersonalize = false
        case .naming:
            errorText = nil
            isNaming = false
        case .review:
            reader.stop()
            leftPlan = plan
            plan = nil
        }
        ahead = current
    }

    /// Back to the step just left.
    private func goForward() {
        guard !isWorking, let next = ahead else { return }
        ahead = nil
        switch next {
        case .personalize:
            return
        case .doors:
            didPersonalize = true
        case .naming:
            isNaming = true
            isNameFocused = true
        case .review:
            reader.structure = leftPlan?.structure ?? .everyFolder
            plan = leftPlan
        }
    }

    // MARK: Start

    /// The first screen, on the page itself: the app's pebble, then three
    /// doors side by side: a vault to make, one to open, notes to import.
    private var startScreen: some View {
        ScrollView {
            VStack(spacing: 0) {
                Image(nsImage: model.appIcon.icon(for: model.accent).dockIcon)
                    .resizable()
                    .frame(width: 72, height: 72)
                    .padding(.bottom, 14)
                Text("Welcome to Agate")
                    .font(Theme.title)
                Text("Your notes as plain Markdown files, in a folder you own.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.top, 6)
                doors
                    .padding(.top, 32)
                if isNaming {
                    nameForm
                        .padding(.top, 20)
                        .transition(.opacity.combined(with: .offset(y: 8)))
                }
                if let errorText {
                    Text(errorText)
                        .font(Theme.small)
                        .foregroundStyle(.red)
                        .padding(.top, 14)
                }
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        // No line under the toolbar: the screen is one surface.
        .scrollEdgeEffectHidden(true, for: .top)
    }

    /// Create, open, import: one door each, Return taking the first.
    /// While a vault is named, Create a Vault is outlined and the others
    /// fade; a click on one of them leaves the name behind.
    private var doors: some View {
        HStack(spacing: 14) {
            WelcomeDoor(symbol: "plus", title: String(localized: "Create a Vault"), subtitle: String(localized: "Empty, ready to write."), isChosen: isNaming) {
                errorText = nil
                if !isNaming { name = "" }
                ahead = nil
                isNaming = true
                isNameFocused = true
            }
            .keyboardShortcut(isNaming ? nil : .defaultAction)
            Group {
                WelcomeDoor(symbol: "folder", title: String(localized: "Open a Vault…"), subtitle: String(localized: "A vault made before.")) {
                    isNaming = false
                    VaultPanels.open(model)
                }
                WelcomeDoor(
                    symbol: "square.and.arrow.down", title: String(localized: "Import Notes…"),
                    subtitle: isDropTargeted ? String(localized: "Release to import this folder.") : String(localized: "From Obsidian or a folder."),
                    isDropZone: true, isTargeted: isDropTargeted, isWorking: isWorking && plan == nil) {
                    isNaming = false
                    pickSource()
                }
                .disabled(isWorking)
            }
            .opacity(isNaming ? 0.45 : 1)
        }
    }

    /// The name and place of an empty vault, in one capsule under the
    /// doors: the name, typed in place; the place, a quiet button; and a
    /// round button in the accent that creates the vault. Return creates,
    /// Escape goes back to the doors.
    private var nameForm: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                TextField("Vault Name", text: $name)
                    .textFieldStyle(.plain)
                    .font(Theme.bodyMedium)
                    .focused($isNameFocused)
                    .onSubmit(createEmpty)
                Spacer(minLength: 8)
                VaultLocationLine(location: $location)
                ArrowButton(title: String(localized: "Create Vault"), isEnabled: cleanName != nil, action: createEmpty)
            }
            .padding(.leading, 20)
            .padding(.trailing, 6)
            .frame(width: Self.nameFormWidth, height: Self.nameFormHeight)
            .background(Theme.card, in: .capsule)
            .onExitCommand {
                errorText = nil
                isNaming = false
            }
            EscKey(label: String(localized: "to go back"), takesKey: false) {
                errorText = nil
                isNaming = false
            }
        }
    }

    /// The name capsule's size, under the doors.
    private static let nameFormWidth: CGFloat = 540
    private static let nameFormHeight: CGFloat = 46

    // MARK: Preview

    /// The notes picked, as the bases they become, with the new vault's
    /// name and place under them.
    @ViewBuilder
    private func review(_ plan: VaultConverter.Plan) -> some View {
        if plan.bases.isEmpty {
            EmptyState(
                systemImage: "doc.text.magnifyingglass",
                message: String(localized: "“\(plan.source.lastPathComponent)” holds no Markdown notes."),
                actionTitle: String(localized: "Choose Another Folder…")) {
                    self.plan = nil
                    pickSource()
                }
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        PlanPreview(plan: plan, reader: reader, name: $name, submit: { create(from: plan) }) { self.plan = $0 }
                    }
                    .frame(maxWidth: PlanColumns.maxWidth)
                    .padding(.horizontal, 40)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
                }
                .scrollEdgeEffectHidden(true, for: .top)
                Divider()
                HStack(spacing: 8) {
                    VaultLocationLine(location: $location)
                    Spacer(minLength: 8)
                    if let errorText {
                        Text(errorText)
                            .font(Theme.small)
                            .foregroundStyle(.red)
                            .lineLimit(2)
                    } else {
                        Text("“\(plan.source.lastPathComponent)” itself is not changed.")
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                    Button("Create Vault") { create(from: plan) }
                        .buttonStyle(.borderedProminent)
                        .accentTint()
                        .keyboardShortcut(.defaultAction)
                        .disabled(reader.chosen.isEmpty || cleanName == nil || isWorking || reader.isReading)
                }
                // In the columns above, not at the window's edges.
                .frame(maxWidth: PlanColumns.maxWidth)
                .padding(.horizontal, 40)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Actions

    private var cleanName: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try? VaultStore.sanitize(trimmed)
    }

    private func pickSource() {
        errorText = nil
        guard let url = VaultPanels.importSource() else { return }
        read(url)
    }

    /// Reads the notes of a folder picked or dropped, then shows what they
    /// become. The page says meanwhile how many are read, with Cancel.
    private func read(_ url: URL) {
        errorText = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                let plan = try await reader.read(url)
                name = url.lastPathComponent
                isNaming = false
                ahead = nil
                self.plan = plan
            } catch is CancellationError {
                // Back at the doors, as before.
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    /// Where the new vault goes, asking only what macOS requires, or nil
    /// when that was cancelled or the name is taken there.
    private func newVaultURL() -> URL? {
        errorText = nil
        guard let clean = cleanName else { return nil }
        let place = location ?? VaultPanels.chooseVaultsFolder().map(VaultLocation.folder)
        guard let place, let folder = VaultPanels.folder(for: place) else { return nil }
        location = place
        let url = folder.appendingPathComponent(clean, isDirectory: true)
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        if contents.contains(where: { !$0.hasPrefix(".") }) {
            errorText = String(localized: "There is already a folder named “\(clean)” there. Choose another name.")
            return nil
        }
        return url
    }

    private func createEmpty() {
        guard let url = newVaultURL() else { return }
        model.create(at: url)
    }

    /// Makes the vault, copies the chosen bases into it and opens it, with
    /// a toast that says what was imported.
    private func create(from plan: VaultConverter.Plan) {
        let chosen = reader.chosen
        guard !chosen.isEmpty, !isWorking, let url = newVaultURL() else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                let report = try await ImportProgress.shared.run(.copying) { progress in
                    try VaultConverter.createVault(
                        at: url, from: plan.source, bases: chosen, structure: plan.structure, progress: progress)
                }
                model.open(url)
                model.announceImport(report, from: plan.source)
            } catch is CancellationError {
                // Back at the preview, and nothing made.
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

// MARK: Over a vault

/// The import as a sheet over a vault: notes from elsewhere, picked or
/// dropped, or this vault's own folders, then their bases. Creating them
/// closes the sheet, and a toast says what was imported.
struct ImportAssistantSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    /// This vault's folders to convert, when it opens at their preview.
    let candidates: [ImportCandidate]?
    #if DEBUG
    /// A CSV file already read, for snapshots.
    var initialCSV: CSVImportDraft? = nil
    #endif

    @State private var stage = Stage.source
    @State private var reader = PlanReader()
    @State private var isWorking = false
    @State private var isReadingCSV = false
    @State private var isDropTargeted = false
    @State private var errorText: String?

    /// What the sheet shows.
    enum Stage {
        case source
        /// Notes from elsewhere, copied in.
        case notes(VaultConverter.Plan)
        /// This vault's folders, made bases where they are.
        case folders([ImportCandidate])
        /// A CSV file, each line becoming a note.
        case csv(CSVImportDraft)
    }

    var body: some View {
        FloatingWindow(title: String(localized: "Import Notes"), closing: String(localized: "to close")) {
            VStack(spacing: 14) {
                Group {
                    switch stage {
                    case .source: sourceStage
                    case .notes(let plan): notesStage(plan)
                    case .folders(let candidates): foldersStage(candidates)
                    case .csv(let draft): csvStage(draft)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: isSource || isCSV ? nil : .infinity)
                if !isSource, !isCSV {
                    footer
                }
            }
            // The doors at their size; the preview wide enough for the
            // folders beside the bases, as tall as the window allows.
            .frame(width: sheetSize.width)
            .modifier(SheetHeight(most: sheetSize.height, isFitted: isCSV))
            .showsImportProgress()
            .floatingPanel(padding: isSource ? 10 : 16)
        }
        .onAppear {
            #if DEBUG
            if let initialCSV {
                stage = .csv(initialCSV)
                return
            }
            #endif
            if let candidates {
                reader.chosen = Set(candidates.map(\.id))
                stage = .folders(candidates)
            }
        }
    }

    // MARK: Stages

    /// The panel's size for its stage, inside its glass: the doors take
    /// what they need.
    private var sheetSize: (width: CGFloat, height: CGFloat?) {
        switch stage {
        case .source: (WelcomeDoor.width * 3 + 20, nil)
        case .notes(let plan): (plan.depth >= 2 ? 828 : 608, 568)
        case .folders: (608, 528)
        case .csv: (800, 540)
        }
    }

    /// Three doors: notes from elsewhere (picked or dropped), a CSV file,
    /// and this vault's own folders.
    private var sourceStage: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                WelcomeDoor(
                    symbol: "square.and.arrow.down", title: String(localized: "Import Notes…"),
                    subtitle: isDropTargeted ? String(localized: "Release to import.") : String(localized: "From Obsidian or a folder."),
                    isDropZone: true, isTargeted: isDropTargeted,
                    isWorking: isWorking && !isReadingCSV, action: pickSource)
                WelcomeDoor(
                    symbol: "tablecells", title: String(localized: "CSV File…"),
                    subtitle: String(localized: "Each line becomes a note."),
                    isWorking: isWorking && isReadingCSV, action: pickCSV)
                WelcomeDoor(
                    symbol: "folder", title: String(localized: "Folders of This Vault"),
                    subtitle: String(localized: "Each folder of notes becomes a base."),
                    action: readFolders)
            }
            .disabled(isWorking)
            if let errorText {
                Text(errorText)
                    .font(Theme.small)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 6)
            }
        }
        .focusEffectDisabled()
        .dropDestination(for: URL.self) { urls, _ in
            guard !isWorking, let url = urls.first else { return false }
            if url.isCSV {
                readCSV(url)
                return true
            }
            guard url.isFolder else { return false }
            read(url)
            return true
        } isTargeted: { isDropTargeted = $0 }
    }

    @ViewBuilder
    private func notesStage(_ plan: VaultConverter.Plan) -> some View {
        if plan.bases.isEmpty {
            EmptyState(
                systemImage: "doc.text.magnifyingglass",
                message: String(localized: "“\(plan.source.lastPathComponent)” holds no Markdown notes."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PlanPreview(plan: plan, reader: reader) { stage = .notes($0) }
                }
                .padding(4)
            }
        }
    }

    @ViewBuilder
    private func foldersStage(_ candidates: [ImportCandidate]) -> some View {
        if candidates.isEmpty {
            EmptyState(
                systemImage: "checkmark.circle",
                message: String(localized: "Every folder of notes in this vault is already a base."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Folders of This Vault")
                            .font(Theme.title)
                        Text("Fields come from the properties already in the notes. The notes themselves are not changed.")
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        SectionTitle(Counts.basesTitle(candidates.count))
                            .padding(.horizontal, 12)
                        PlanList(bases: candidates.map(ProposedBase.init), skipped: 0, chosen: $reader.chosen)
                    }
                }
                .padding(4)
            }
        }
    }

    // MARK: Buttons

    private var footer: some View {
        HStack(spacing: 8) {
            if !isSource, candidates == nil {
                Button("Back") {
                    errorText = nil
                    // Read on, it would bring its preview back.
                    reader.stop()
                    stage = .source
                }
                .buttonBorderShape(.capsule)
            }
            if let errorText, !isSource {
                Text(errorText)
                    .font(Theme.small)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
            Spacer()
            if hasBases {
                Button(reader.chosen.count == 1 ? "Create 1 Base" : "Create \(reader.chosen.count) Bases", action: create)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .accentTint()
                    .disabled(reader.chosen.isEmpty || isWorking || reader.isReading)
            }
        }
    }

    private var isSource: Bool {
        if case .source = stage { true } else { false }
    }

    private var isCSV: Bool {
        if case .csv = stage { true } else { false }
    }

    private var hasBases: Bool {
        switch stage {
        case .source: false
        case .notes(let plan): !plan.bases.isEmpty
        case .folders(let candidates): !candidates.isEmpty
        case .csv: false
        }
    }

    private func csvStage(_ draft: CSVImportDraft) -> some View {
        CSVImportPage(
            draft: draft,
            isWorking: isWorking,
            errorText: errorText,
            onBack: {
                errorText = nil
                draft.stop()
                stage = .source
            },
            onImport: { importCSV(draft) }
        )
    }

    // MARK: Actions

    private func pickSource() {
        errorText = nil
        guard let url = VaultPanels.importSource() else { return }
        read(url)
    }

    private func read(_ url: URL) {
        errorText = nil
        if let root = model.store?.root.standardizedFileURL.path, (url.standardizedFileURL.path + "/").hasPrefix(root + "/") {
            errorText = String(localized: "This folder is in the open vault. Pick Folders of This Vault instead.")
            return
        }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                let plan = try await reader.read(url)
                stage = .notes(plan)
            } catch is CancellationError {
                // Back at the doors, as before.
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    private func readFolders() {
        errorText = nil
        isWorking = true
        Task {
            let candidates = await model.importCandidates()
            reader.chosen = Set(candidates.map(\.id))
            stage = .folders(candidates)
            isWorking = false
        }
    }

    private func pickCSV() {
        errorText = nil
        guard let url = VaultPanels.csvFile() else { return }
        readCSV(url)
    }

    private func readCSV(_ url: URL) {
        errorText = nil
        isWorking = true
        isReadingCSV = true
        Task {
            defer {
                isWorking = false
                isReadingCSV = false
            }
            do {
                let draft = try await CSVImportDraft.load(from: url)
                stage = .csv(draft)
            } catch is CancellationError {
                // Back at the doors, as before.
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    private func importCSV(_ draft: CSVImportDraft) {
        guard draft.canImport, !isWorking else { return }
        errorText = nil
        isWorking = true
        Task {
            do {
                let report = try await model.importCSV(draft)
                window.sheet = nil
                model.announceCSVImport(report, isNewBase: draft.isNewBase)
            } catch is CancellationError {
                // Back at the columns, and nothing made.
                isWorking = false
            } catch {
                errorText = error.localizedDescription
                isWorking = false
            }
        }
    }

    private func create() {
        switch stage {
        case .source, .csv:
            break
        case .folders(let candidates):
            let picked = candidates.filter { reader.chosen.contains($0.id) }
            model.applyImport(picked)
            window.sheet = nil
            model.showToast(picked.count == 1 ? String(localized: "1 base created.") : String(localized: "\(picked.count) bases created."))
        case .notes(let plan):
            isWorking = true
            Task {
                do {
                    let report = try await model.importNotes(from: plan.source, bases: reader.chosen, structure: plan.structure)
                    window.sheet = nil
                    model.announceImport(report, from: plan.source)
                } catch is CancellationError {
                    // Back at the preview, and nothing made.
                    isWorking = false
                } catch {
                    errorText = error.localizedDescription
                    isWorking = false
                }
            }
        }
    }
}

/// The height of an import page: all it may have, or for a CSV file no more
/// than its columns need.
private struct SheetHeight: ViewModifier {
    let most: CGFloat?
    let isFitted: Bool

    func body(content: Content) -> some View {
        if isFitted {
            FittedHeight(most: most ?? .infinity) { content }
        } else {
            content.frame(maxHeight: most)
        }
    }
}

private struct FittedHeight: Layout {
    let most: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: min(proposal.height ?? most, most))) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

extension AppModel {
    /// Says in a toast what an import made, with Details when files stayed
    /// behind or something is worth a look.
    func announceImport(_ report: VaultConverter.Report, from source: URL) {
        let bases = Counts.bases(report.bases.count)
        let notes = Counts.notes(report.notes)
        let hasMore = !report.skipped.isEmpty || !report.duplicateTitles.isEmpty || !report.unusedTemplates.isEmpty
        let details = Toast.Action(title: String(localized: "Details")) { [weak self] in
            self?.sheet = .importReport(report)
        }
        showToast(String(localized: "\(source.lastPathComponent) imported: \(bases), \(notes)."), action: hasMore ? details : nil)
    }
}

// MARK: Parts

/// The notes read to be imported: which of the bases they become are
/// chosen, and which folders become one.
@MainActor @Observable
private final class PlanReader {
    var chosen: Set<String> = []
    /// As last chosen in the menus.
    var structure = VaultConverter.Structure.everyFolder
    private var reading: Task<Void, Never>?

    /// The notes are being read again for the structure chosen.
    var isReading: Bool { reading != nil }

    func read(_ url: URL) async throws -> VaultConverter.Plan {
        stop()
        structure = .everyFolder
        let plan = try await ImportProgress.shared.run(.reading) { progress in
            try VaultConverter.plan(for: url, progress: progress)
        }
        chosen = Set(plan.bases.map(\.id))
        return plan
    }

    /// Reads the same notes for other bases, keeping every one. The menus
    /// show the choice at once; a newer choice cancels an older one.
    func readAgain(_ url: URL, as structure: VaultConverter.Structure, then show: @escaping @MainActor (VaultConverter.Plan) -> Void) {
        self.structure = structure
        reading?.cancel()
        reading = Task {
            let plan = try? await Task.detached(priority: .userInitiated) {
                try VaultConverter.plan(for: url, structure: structure)
            }.value
            guard !Task.isCancelled else { return }
            reading = nil
            guard let plan else { return }
            chosen = Set(plan.bases.map(\.id))
            show(plan)
        }
    }

    /// Read on after its preview is left, it would bring it back.
    func stop() {
        reading?.cancel()
        reading = nil
    }
}

/// What the notes read become: their name, which folders make a base, and
/// the bases to choose from.
private struct PlanPreview: View {
    let plan: VaultConverter.Plan
    @Bindable var reader: PlanReader
    /// The new vault's name, typed there; nil in a vault.
    var name: Binding<String>?
    var submit: () -> Void = {}
    /// Shows the plan read again.
    let show: @MainActor (VaultConverter.Plan) -> Void

    var body: some View {
        PlanHeader(plan: plan, chosen: reader.chosen, name: name, submit: submit)
        if plan.depth >= 2 {
            StructureSentence(depth: plan.depth, isReading: reader.isReading, structure: Binding(
                get: { reader.structure }, set: { reader.readAgain(plan.source, as: $0, then: show) }))
        }
        PlanColumns(plan: plan, chosen: $reader.chosen)
    }
}

/// A step of the welcome screen, in order.
enum WelcomeStep: Equatable {
    case personalize, doors, naming, review
}

/// Where the welcome screen stands, for the toolbar's Back and Forward
/// while no vault is open: the welcome sets it as its steps change.
@MainActor @Observable
final class WelcomeSteps {
    var canGoBack = false
    var canGoForward = false
    @ObservationIgnored var back: () -> Void = {}
    @ObservationIgnored var forward: () -> Void = {}
}

/// The first welcome screen, once: the look of the app, picked before
/// anything else so the rest of the welcome already shows in it. The
/// theme, the accent color and the app's icon, as in Settings ›
/// Appearance and saved the same way, each seen at once: the pebble at the
/// top is the icon chosen.
private struct PersonalizeScreen: View {
    @Environment(AppModel.self) private var model
    let done: () -> Void

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(spacing: 0) {
                Image(nsImage: model.appIcon.icon(for: model.accent).dockIcon)
                    .resizable()
                    .frame(width: 72, height: 72)
                    .padding(.bottom, 14)
                    .animation(Theme.motion, value: model.accent)
                Text("Make Agate Yours")
                    .font(Theme.title)
                Text("Pick a look. You can change it later in Settings.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.top, 6)
                VStack(spacing: 0) {
                    row(String(localized: "Theme")) {
                        CapsulePicker(
                            AppAppearance.allCases, selection: $model.appearance, optionWidth: 64,
                            help: { $0.title }
                        ) { $0.title }
                    }
                    Divider()
                    row(String(localized: "Accent Color")) {
                        AccentSwatches()
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("App Icon")
                                .font(Theme.body)
                            Spacer()
                            MatchAccentToggle()
                                .controlSize(.small)
                        }
                        PebbleGallery()
                    }
                    .padding(.vertical, 14)
                }
                .padding(.horizontal, 20)
                .frame(width: 560)
                .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
                .padding(.top, 28)
                Button(action: done) {
                    Text("Continue")
                        .frame(minWidth: 120)
                }
                .buttonStyle(.borderedProminent)
                .accentTint()
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 24)
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .scrollEdgeEffectHidden(true, for: .top)
    }

    private func row(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack {
            Text(title)
                .font(Theme.body)
            Spacer()
            content()
        }
        .padding(.vertical, 14)
    }
}

/// A door of the welcome screen: a gray tile with a gray symbol at the
/// top, its title and a line under it, darker under the pointer. The
/// Import door has a dashed edge, the place to drop a folder: it takes the
/// accent's light fill and outline while one is held over the window.
private struct WelcomeDoor: View {
    let symbol: String
    let title: String
    let subtitle: String
    var width = Self.width
    /// Whether the door is the one being followed, outlined in the accent.
    var isChosen = false
    var isDropZone = false
    var isTargeted = false
    var isWorking = false
    let action: () -> Void

    /// The doors' size, and the height the name form takes in their place.
    static let width: CGFloat = 196
    static let height: CGFloat = 128

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: symbol)
                        .font(Theme.title)
                        .foregroundStyle(Theme.secondaryText)
                    Spacer()
                    if isWorking {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                Spacer(minLength: 0)
                Text(title)
                    .font(Theme.bodySemibold)
                    .foregroundStyle(Color.primary)
                Text(subtitle)
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(width: width, height: Self.height, alignment: .leading)
        }
        .buttonStyle(TileStyle(isChosen: isTargeted || isChosen, fill: isDropZone ? (isTargeted ? Theme.accentFill : .clear) : Theme.card))
        .overlay {
            if isDropZone, !isTargeted {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .allowsHitTesting(false)
            }
        }
        .focusEffectDisabled()
        .animation(Theme.quick, value: isTargeted)
    }
}

/// Where a new vault's folder is made, as a quiet button: its symbol,
/// "iCloud Drive › Agate" and a chevron in gray; a click opens the choice
/// in a popover the app draws, with the place chosen checked in the accent.
struct VaultLocationLine: View {
    @Binding var location: VaultLocation?
    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: location?.symbol ?? "folder")
                Text(location?.title ?? String(localized: "Choose a Location…"))
                Image(systemName: "chevron.down")
                    .font(Theme.glyph)
            }
            .font(Theme.small)
            .foregroundStyle(Theme.secondaryText)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help("Where the vault’s folder is made")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                if VaultPanels.iCloudDrive != nil {
                    row(VaultLocation.agateFolder.title, symbol: VaultLocation.agateFolder.symbol,
                        isChosen: location == .agateFolder) {
                        location = .agateFolder
                        isOpen = false
                    }
                }
                if case .folder(let url) = location {
                    row(url.lastPathComponent, symbol: "folder", isChosen: true) { isOpen = false }
                }
                row(String(localized: "Other Location…"), symbol: "ellipsis.circle", isChosen: false) {
                    isOpen = false
                    if let url = VaultPanels.chooseVaultsFolder() { location = .folder(url) }
                }
            }
            .padding(6)
            .frame(width: 240)
            .focusEffectDisabled()
        }
    }

    private func row(_ title: String, symbol: String, isChosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 18)
                Text(title)
                    .font(Theme.body)
                Spacer(minLength: 8)
                if isChosen {
                    Image(systemName: "checkmark")
                        .font(Theme.glyph)
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverHighlight()
    }
}

/// What the notes picked are, and what they hold. When they make a new
/// vault, the title is the vault's name, edited in place.
private struct PlanHeader: View {
    let plan: VaultConverter.Plan
    let chosen: Set<String>
    /// The new vault's name; nil shows the folder's name, not editable.
    let name: Binding<String>?
    let submit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let name {
                    TextField("Vault Name", text: name)
                        .textFieldStyle(.plain)
                        .font(Theme.title)
                        .onSubmit(submit)
                        .help("The new vault’s name")
                } else {
                    Text(plan.source.lastPathComponent)
                        .font(Theme.title)
                        .lineLimit(1)
                }
                Text(PlanSummary.text(plan, chosen: chosen))
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

/// What kind of folder a plan reads, and how many notes, attachments and
/// templates it holds.
enum PlanSummary {
    static func text(_ plan: VaultConverter.Plan, chosen: Set<String>) -> String {
        let notes = plan.bases.filter { chosen.contains($0.id) }.reduce(0) { $0 + $1.noteCount }
        var parts = [Counts.notes(notes)]
        if plan.attachmentCount > 0 { parts.append(Counts.attachments(plan.attachmentCount)) }
        if !plan.templates.isEmpty { parts.append(Counts.templates(plan.templates.count)) }
        return (plan.isObsidian ? String(localized: "Obsidian vault") : String(localized: "Folder of notes")) + " · " + parts.joined(separator: ", ")
    }
}

/// A base an import would make, as its tile shows it.
struct ProposedBase: Identifiable {
    let id: String
    let name: String
    /// The collection it goes in, which groups the tiles.
    let category: String?
    let count: String
    /// What it is made with: its fields, or how its notes change.
    let detail: String?

    init(_ base: VaultConverter.PlannedBase) {
        id = base.id
        name = base.name
        category = base.category
        var count = Counts.notes(base.noteCount)
        if base.fileCount > 0 { count += ", " + Counts.files(base.fileCount) }
        self.count = count
        detail = base.isJournal ? String(localized: "Date from the file names") : Self.fields(base.fields)
    }

    init(_ candidate: ImportCandidate) {
        id = candidate.id
        name = candidate.name
        let parts = candidate.id.split(separator: "/")
        category = parts.count > 1 ? parts.first.map(String.init) : nil
        count = Counts.items(candidate.itemCount)
        detail = candidate.movesItems ? String(localized: "Its notes move into a “\(candidate.name)” folder.") : Self.fields(candidate.fields)
    }

    private static func fields(_ fields: [FieldDefinition]) -> String? {
        fields.isEmpty ? nil : fields.prefix(5).map(\.name).joined(separator: ", ")
    }
}

/// The bases an import would make, a quiet row each in a gray card, to
/// keep or leave out; those of a collection under its name.
private struct PlanList: View {
    let bases: [ProposedBase]
    /// Files that stay in the original folder.
    let skipped: Int
    @Binding var chosen: Set<String>
    /// The base under the pointer, here or in the folders' tree.
    var hovered: Binding<String?> = .constant(nil)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            card(bases.filter { $0.category == nil })
            ForEach(categories, id: \.self) { category in
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(category)
                        .padding(.horizontal, 12)
                    card(bases.filter { $0.category == category })
                }
            }
            if skipped > 0 {
                Text(Counts.filesStayingBehind(skipped))
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 12)
            }
        }
    }

    /// The collections, in the order of their first base.
    private var categories: [String] {
        bases.compactMap(\.category).reduce(into: []) { list, name in
            if !list.contains(name) { list.append(name) }
        }
    }

    @ViewBuilder
    private func card(_ bases: [ProposedBase]) -> some View {
        if !bases.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(bases.enumerated()), id: \.element.id) { index, base in
                    if index > 0 {
                        Divider()
                            .padding(.leading, 64)
                    }
                    BaseRow(base: base, isOn: chosen.contains(base.id)) {
                        if chosen.contains(base.id) { chosen.remove(base.id) } else { chosen.insert(base.id) }
                    }
                    .onHover { hovered.wrappedValue = $0 ? base.id : (hovered.wrappedValue == base.id ? nil : hovered.wrappedValue) }
                }
            }
            .padding(.vertical, 4)
            .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
        }
    }
}

/// A base to make, on one line: the checkbox that keeps it, its icon in
/// its color, its name, its fields in gray, and how many notes it holds.
private struct BaseRow: View {
    let base: ProposedBase
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                CheckBox(isOn: isOn)
                IconImage(icon: .baseDefault, style: AnyShapeStyle(Theme.secondaryText), size: 16)
                    .opacity(isOn ? 1 : 0.4)
                Text(base.name)
                    .font(Theme.body)
                    .foregroundStyle(isOn ? Color.primary : Theme.tertiaryText)
                    .lineLimit(1)
                    .layoutPriority(1)
                if let detail = base.detail {
                    Text(detail)
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(base.count)
                    .font(Theme.small.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 34)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverHighlight()
        .padding(.horizontal, 4)
        .animation(Theme.quick, value: isOn)
        .help(base.detail ?? base.name)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? String(localized: "On") : String(localized: "Off"))
    }
}

/// Which folders become bases, said as one sentence: "Make a base of
/// each second-level folder, with the folders above as an Area property."
/// The words that can change are tokens in the accent, each opening a
/// small popover with the choice as a `CapsulePicker` and a line on what
/// it does: the app draws them itself, in the accent's exact color.
private struct StructureSentence: View {
    /// How deep the folders of notes go.
    let depth: Int
    /// Whether the notes are being read again for the last choice.
    let isReading: Bool
    @Binding var structure: VaultConverter.Structure

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(structure.baseLevel == nil ? "Make a base of" : "Make a base of each")
            SentenceToken(title: Self.levelTitle(structure.baseLevel)) {
                ChoicePopover(
                    options: [Int?.none] + (1...min(max(depth, 1), 3)).map { $0 },
                    selection: $structure.baseLevel, title: Self.optionTitle, explanation: Self.explanation)
            }
            if (structure.baseLevel ?? 0) >= 2 {
                Text("with the folders above as")
                    .transition(.opacity)
                SentenceToken(title: structure.mergesAbove ? String(localized: "an Area property") : String(localized: "collections")) {
                    ChoicePopover(
                        options: [false, true], selection: $structure.mergesAbove,
                        title: { $0 ? String(localized: "A Property") : String(localized: "Collections") },
                        explanation: {
                            $0 ? String(localized: "Bases of the same name are one base. Their notes keep the folder above in Area.")
                               : String(localized: "The folders above group the bases in the sidebar, as collections.")
                        })
                }
                .transition(.opacity)
            }
            if isReading {
                ProgressView()
                    .controlSize(.mini)
                    .transition(.opacity)
            }
        }
        .font(Theme.body)
        .foregroundStyle(Theme.secondaryText)
        .animation(Theme.quick, value: structure)
        .animation(Theme.quick, value: isReading)
    }

    /// The level as the sentence says it.
    static func levelTitle(_ level: Int?) -> String {
        switch level {
        case nil: String(localized: "every folder")
        case 1: String(localized: "top folder")
        case 2: String(localized: "second-level folder")
        default: String(localized: "third-level folder")
        }
    }

    /// The level as its option in the popover.
    static func optionTitle(_ level: Int?) -> String {
        switch level {
        case nil: String(localized: "Every Folder")
        case 1: String(localized: "Top")
        case 2: String(localized: "Second")
        default: String(localized: "Third")
        }
    }

    static func explanation(_ level: Int?) -> String {
        switch level {
        case nil: String(localized: "Every folder of notes becomes a base.")
        case 1: String(localized: "Only the top folders become bases. Notes in deeper folders join them, their folder in a Folder property.")
        default: String(localized: "Only the folders at this level become bases. Notes in deeper folders join them, their folder in a Folder property.")
        }
    }
}

/// A word of the structure's sentence that can change: in the accent,
/// with a small chevron, on a quiet gray capsule that darkens under the
/// pointer as the chevron dips; a click opens its choice in a popover.
private struct SentenceToken<Popover: View>: View {
    let title: String
    @ViewBuilder let popover: () -> Popover
    @State private var isOpen = false
    @State private var isHovered = false

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            HStack(spacing: 3) {
                Text(title)
                    .font(Theme.bodyMedium)
                Image(systemName: "chevron.down")
                    .font(Theme.glyph)
                    .offset(y: isHovered || isOpen ? 1.5 : 0)
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            // Always a quiet fill, so the word reads as one to change;
            // darker under the pointer or while its choice is open.
            .background {
                ZStack {
                    Capsule().fill(Theme.fill)
                    Capsule().fill(isHovered || isOpen ? Theme.hover : .clear)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .animation(Theme.quick, value: isHovered)
        .animation(Theme.quick, value: isOpen)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            popover()
        }
    }
}

/// A token's choice: a `CapsulePicker`, and under it what the chosen
/// option does.
private struct ChoicePopover<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    let explanation: (Value) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CapsulePicker(options, selection: $selection, title: title)
            Text(explanation(selection))
                .font(Theme.small)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 280, alignment: .leading)
        }
        .padding(14)
        .focusEffectDisabled()
    }
}

/// What the notes picked become: their folders on the left, when they go
/// deeper than one level, and the bases on the right, a base under the
/// pointer lighting its folders.
private struct PlanColumns: View {
    let plan: VaultConverter.Plan
    @Binding var chosen: Set<String>
    @State private var hovered: String?

    /// The width of the preview's content on the welcome screen.
    static let maxWidth: CGFloat = 960

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            if plan.depth >= 2 {
                column(String(localized: "Folders")) {
                    FolderTree(folders: plan.folders, chosen: chosen, hovered: $hovered)
                }
            }
            column(Counts.basesTitle(plan.bases.count)) {
                PlanList(bases: plan.bases.map(ProposedBase.init), skipped: plan.skipped.count,
                         chosen: $chosen, hovered: $hovered)
            }
        }
    }

    private func column(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title)
                .padding(.horizontal, 12)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// The folders of the notes picked, as a tree, each with what it becomes:
/// a folder that becomes a base takes the base's icon, as in
/// the list of bases beside it; the others say in gray whether they are a
/// Folder or an Area property, or a collection. A base under the pointer,
/// here or in the list, lights its folders.
private struct FolderTree: View {
    let folders: [VaultConverter.PlannedFolder]
    let chosen: Set<String>
    @Binding var hovered: String?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(folders) { folder in
                row(folder)
            }
        }
        .padding(.vertical, 4)
        .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    private func row(_ folder: VaultConverter.PlannedFolder) -> some View {
        let base = Self.base(of: folder)
        let isKept = base.map(chosen.contains) ?? true
        let isLit = base != nil && base == hovered
        return HStack(spacing: 8) {
            if case .base = folder.role {
                IconImage(icon: .baseDefault, style: AnyShapeStyle(Theme.secondaryText), size: 14)
            } else {
                Image(systemName: "folder")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
            }
            Text(folder.name)
                .font(Theme.body)
                .foregroundStyle(folder.role == .none ? Theme.secondaryText : Color.primary)
                .lineLimit(1)
            if folder.noteCount > 0 {
                Text("\(folder.noteCount)")
                    .font(Theme.smallNumber)
                    .foregroundStyle(Theme.tertiaryText)
            }
            Spacer(minLength: 8)
            if let label = Self.label(of: folder.role) {
                Text(label)
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.leading, 12 + CGFloat(folder.level) * 18)
        .padding(.trailing, 12)
        .frame(minHeight: 28)
        .background(isLit ? Theme.accentFill : .clear, in: .capsule)
        .padding(.horizontal, 4)
        .opacity(isKept ? 1 : 0.4)
        .contentShape(.rect)
        .onHover { hovered = $0 ? base : (hovered == base ? nil : hovered) }
        .animation(Theme.quick, value: isLit)
        .animation(Theme.quick, value: isKept)
    }

    /// The base whose notes the folder holds, if any.
    static func base(of folder: VaultConverter.PlannedFolder) -> String? {
        switch folder.role {
        case .base(let id), .folder(let id): id
        default: nil
        }
    }

    /// What a folder that is not a base becomes, in a word.
    static func label(of role: VaultConverter.PlannedFolder.Role) -> String? {
        switch role {
        case .base: nil
        case .folder: String(localized: "Folder")
        case .area: String(localized: "Area")
        case .collection: String(localized: "Collection")
        case .none: nil
        }
    }
}

/// What an import did and what it left behind, from its toast's Details:
/// the counts in a gray card, a row each, then each list in a card of its
/// own.
struct ImportReportSheet: View {
    let report: VaultConverter.Report

    var body: some View {
        FloatingWindow(title: String(localized: "Import Details"), closing: String(localized: "to close")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // The lines start under the titles, past the icons.
                    ReportCard(dividerInset: 42, rows: counts.map { row in
                        AnyView(HStack(spacing: 10) {
                            Image(systemName: row.symbol)
                                .foregroundStyle(Theme.secondaryText)
                                .frame(width: 20)
                            Text(row.title)
                            Spacer(minLength: 8)
                            Text("\(row.value)")
                                .monospacedDigit()
                                .foregroundStyle(Theme.secondaryText)
                        })
                    })
                    list(String(localized: "Stayed in the Original Folder"), report.skipped)
                    list(String(localized: "Same Title in Several Bases"), report.duplicateTitles, note: String(localized: "Their links may open either one."))
                    list(String(localized: "Templates No Base Was Found For"), report.unusedTemplates)
                }
            }
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 412)
            .floatingPanel()
        }
    }

    /// The counts worth showing: those above zero.
    private var counts: [(symbol: String, title: String, value: Int)] {
        [
            ("square.stack", String(localized: "Bases created"), report.bases.count),
            ("doc.text", String(localized: "Notes copied"), report.notes),
            ("paperclip", String(localized: "Attachments in .assets"), report.attachments),
            ("photo.on.rectangle", String(localized: "Images and PDFs kept as items"), report.files),
            ("link", String(localized: "Links rewritten"), report.linksRewritten),
            ("tag", String(localized: "Notes given their #tags"), report.notesTagged),
            ("doc.badge.gearshape", String(localized: "Templates"), report.templates),
            ("rectangle.split.3x1", String(localized: "Views from Obsidian"), report.views),
        ].filter { $0.value > 0 }
    }

    @ViewBuilder
    private func list(_ title: String, _ items: [String], note: String? = nil) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(title)
                    .padding(.horizontal, 4)
                ReportCard(rows: items.map { item in
                    AnyView(Text(item)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled))
                })
                if let note {
                    Text(note)
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.horizontal, 4)
                }
            }
        }
    }
}

/// Rows in a gray card, parted by thin lines, as the settings' groups.
private struct ReportCard: View {
    var dividerInset: CGFloat = 12
    let rows: [AnyView]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                if index > 0 {
                    Divider()
                        .padding(.leading, dividerInset)
                }
                rows[index]
                    .font(Theme.body)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 2)
            }
        }
        .padding(.vertical, 4)
        .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

extension VaultPanels {
    /// Asks for a CSV or TSV file to import.
    static func csvFile() -> URL? {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import CSV")
        panel.message = String(localized: "Choose a CSV or TSV file. Each line becomes a note; the file itself is not changed.")
        panel.prompt = String(localized: "Import")
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText]
        panel.directoryURL = homeFolder?.appendingPathComponent("Documents", isDirectory: true)
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }
}

private extension URL {
    /// Whether this is a folder, as a dropped one should be.
    var isFolder: Bool {
        (try? resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
    }

    /// Whether this is a CSV or TSV file, as a dropped one should be.
    var isCSV: Bool {
        let ext = pathExtension.lowercased()
        return ext == "csv" || ext == "tsv"
    }
}
