import SwiftUI
import VaultKit
import UIKit

/// The vaults, each opening its own page, then appearance, encryption and
/// app lock, and import, in Apple's plain style as Home and Bases: each
/// group in a gray container on the page's own color.
struct SettingsScreen: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    @AppStorage(DockItem.foldedKey) private var foldedItem = DockItem.home
    @State private var hasKey = false
    @State private var recoveryWords: [String] = []
    @State private var showsRecoveryWords = false
    @State private var showsRecoveryEntry = false
    @State private var confirmsSetUp = false
    @State private var isWorking = false
    @State private var picking: Picking?
    @State private var parentFolder: URL?
    @State private var showsNamePrompt = false
    @State private var newName = ""
    @State private var importPlan: VaultConverter.Plan?
    @State private var isPlanning = false
    /// The folders of this vault that could become bases, while the sheet
    /// that converts them shows.
    @State private var convertCandidates: [ImportCandidate]?
    @State private var path: NavigationPath
    private let firstPage: SettingsCategory?

    /// On its first page, or on the one of `category`.
    init(opensOn category: SettingsCategory? = nil) {
        firstPage = category
        _path = State(initialValue: category.map { NavigationPath([$0]) } ?? NavigationPath())
    }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                vaultsSection
                // Each kind of setting on its own page, as in iOS Settings.
                Section {
                    ForEach(SettingsCategory.allCases) { category in
                        NavigationLink(value: category) {
                            Label(category.title, systemImage: category.symbol)
                        }
                    }
                }
                .listRowBackground(Theme.card)
                languageSection
            }
            .pageBackground()
            .labelStyle(.row)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    CloseButton { dismiss() }
                }
            }
            .navigationDestination(for: SettingsCategory.self) { category in
                Form {
                    switch category {
                    case .appearance: appearanceSections
                    case .sharing: ShareSettingsSections()
                    case .importing: importSections
                    case .security: securitySections
                    case .ai: AISettingsSections()
                    }
                }
                .pageBackground()
                .labelStyle(.row)
                .navigationTitle(category.title)
                .navigationBarTitleDisplayMode(.inline)
                // Opened straight on this page, from the chat: the cross
                // takes the place of Back, as on any sheet's first page.
                .navigationBarBackButtonHidden(category == firstPage)
                .toolbar {
                    if category == firstPage {
                        ToolbarItem(placement: .topBarLeading) {
                            CloseButton { dismiss() }
                        }
                    }
                }
                .disabled(isWorking)
            }
            .navigationDestination(for: VaultPageRoute.self) { route in
                if let vault = model.vaults.first(where: { $0.id == route.id }) {
                    VaultPage(vault: vault) { dismiss() }
                }
            }
            .navigationDestination(for: VaultIconRoute.self) { _ in VaultIconPage() }
        }
        // A sheet does not get the app's toggle style: its switches would
        // be green.
        .toggleStyle(.accentSwitch)
        .task { hasKey = model.hasKeyOnDevice() }
        .modifier(ErrorAlert())
        .alert("Turn On Encryption?", isPresented: $confirmsSetUp) {
            Button("Turn On Encryption") { setUp() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Agate shows a 24-word recovery key once. Write it down: you need it to open locked notes on a new device.\n\nA locked note keeps its title and properties visible; lock its base to hide them too. Copies made before a note was locked, in iCloud versions or backups, stay as they were.")
        }
        .sheet(isPresented: $showsRecoveryWords, onDismiss: { recoveryWords = [] }) {
            RecoveryWordsSheet(words: recoveryWords)
        }
        .sheet(isPresented: $showsRecoveryEntry, onDismiss: { hasKey = model.hasKeyOnDevice() }) {
            RecoveryKeyEntry()
        }
        .sheet(item: Binding(
            get: { convertCandidates.map(CandidatesBox.init) },
            set: { if $0 == nil { convertCandidates = nil } })
        ) { box in
            ConvertFoldersSheet(candidates: box.candidates)
        }
        .folderPicker(for: $picking, picked: picked)
        .nameCapsule(
            String(localized: "Name Your Vault"), isPresented: $showsNamePrompt, name: $newName, placeholder: String(localized: "Vault Name"),
            action: String(localized: "Create"), message: VaultPlace.message(for: parentFolder)
        ) {
            guard let parentFolder else { return }
            let name = newName
            dismiss()
            Task { await model.switching { await model.createVault(named: name, in: parentFolder) } }
        }
        .sheet(item: Binding(get: { importPlan.map(ImportPlanBox.init) }, set: { if $0 == nil { importPlan = nil } })) { box in
            ImportPreviewSheet(plan: box.plan, makesVault: false) { _, _, _ in }
        }
    }

    // MARK: Pages

    /// The language Agate shows, chosen in iOS Settings, on the app's own
    /// page: iOS lists the languages there since the app has several.
    private var languageSection: some View {
        Section {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                LabeledContent {
                    HStack(spacing: 6) {
                        Text(verbatim: AppLanguage.shown.name)
                        Image(systemName: "arrow.up.forward.app")
                            .font(.footnote)
                    }
                    .foregroundStyle(Theme.secondaryText)
                } label: {
                    Label(String(localized: "Language"), systemImage: "globe")
                }
            }
            .foregroundStyle(Color.primary)
        } footer: {
            Text("Agate follows your iPhone's language. Choose another one for Agate in Settings.")
        }
        .listRowBackground(Theme.card)
    }

    /// The vaults, first on Settings' first page: each after its icon, the
    /// open one's in the accent, and opening its page, then New Vault… and Open Vault….
    @ViewBuilder
    private var vaultsSection: some View {
        Section("Vaults") {
            ForEach(model.vaults) { vault in
                let isOpen = vault.id == model.currentVaultID
                NavigationLink(value: VaultPageRoute(id: vault.id)) {
                    HStack(spacing: 12) {
                        IconGlyph(icon: vault.iconChoice)
                            .foregroundStyle(isOpen ? Theme.accent : Theme.secondaryText)
                            .frame(width: 26)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(vault.name)
                                .fontWeight(isOpen ? .semibold : .regular)
                            if isOpen {
                                Text("\(contents) · \(VaultPage.iCloudStatus(model.syncStatus))")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                }
                .accessibilityAddTraits(isOpen ? .isSelected : [])
            }
            Group {
                Button {
                    picking = .newVaultParent
                } label: {
                    Label("New Vault…", systemImage: "plus")
                }
                Button {
                    picking = .vault
                } label: {
                    Label("Open Vault…", systemImage: "folder")
                }
            }
            .foregroundStyle(Color.primary)
        }
        .listRowBackground(Theme.card)
    }

    /// The look of the app.
    @ViewBuilder
    private var appearanceSections: some View {
        Section {
            @Bindable var model = model
            LabeledContent("Theme") {
                CapsulePicker(
                    AppAppearance.allCases, selection: $model.appearance,
                    symbol: { $0.symbol }
                ) { $0.title }
            }
        }
        .listRowBackground(Theme.card)
        // The colors all shown at once, as the icons under them.
        Section("Accent Color") {
            AccentGallery(chosen: model.accent) { model.accent = $0 }
                .listRowInsets(EdgeInsets())
        }
        .listRowBackground(Theme.card)
        Section {
            @Bindable var model = model
            Toggle(isOn: $model.isBoring) {
                Text("Boring Mode")
            }
        }
        .listRowBackground(Theme.card)
        Section {
            LabeledContent("Bar Button") {
                CapsulePicker(
                    DockItem.shown, selection: Binding(get: { foldedItem.orHome }, set: { foldedItem = $0 }),
                    symbol: { $0.symbol }
                ) { $0.title }
            }
        } footer: {
            Text("Scrolling down folds the bar to this button and +.")
        }
        .listRowBackground(Theme.card)
        Section("App Icon") {
            Toggle("Match Accent Color", isOn: Binding(
                get: { model.appIcon == .matchingAccent },
                set: { model.appIcon = $0 ? .matchingAccent : .pebble(AppIconOption.accent(model.accent).galleryTile(dark: colorScheme == .dark)) }))
            PebbleGallery(chosen: model.appIcon.icon(for: model.accent)) { option in
                model.appIcon = .pebble(option)
            }
            .listRowInsets(EdgeInsets())
        }
        .listRowBackground(Theme.card)
    }

    /// Notes from elsewhere, and this vault's own folders, as bases.
    @ViewBuilder
    private var importSections: some View {
        Section {
            Group {
                Button {
                    picking = .importFolder
                } label: {
                    Label {
                        SettingsLines(String(localized: "Import Notes…"), String(localized: "From Obsidian or a folder of notes. The original stays as it is."))
                    } icon: {
                        Image(systemName: "square.and.arrow.down")
                    }
                }
                Button {
                    Task { convertCandidates = await model.importCandidates() }
                } label: {
                    Label {
                        SettingsLines(String(localized: "Folders of This Vault"), String(localized: "Each one becomes a base."))
                    } icon: {
                        Image(systemName: "folder.badge.gearshape")
                    }
                }
            }
            .foregroundStyle(Color.primary)
            if isPlanning {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Reading the notes…")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .listRowBackground(Theme.card)
    }

    /// Encryption, and the lock on the app.
    @ViewBuilder
    private var securitySections: some View {
        Section("Encryption") {
            encryptionRows
        }
        .listRowBackground(Theme.card)

        Section("App Lock") {
            Toggle(isOn: Binding(
                get: { model.requiresAuthentication },
                set: { model.requiresAuthentication = $0 })) {
                Text("Require \(Biometrics.methodName) to Open Agate")
            }
        }
        .listRowBackground(Theme.card)

        Section("Privacy") {
            Toggle(isOn: $loadsWebImages) {
                Text("Load Web Images")
                Text("A note from someone else can then see when you open it.")
            }
            CrashReportsRow()
        }
        .listRowBackground(Theme.card)
    }

    /// What the Files browser is asked for.
    private enum Picking {
        case importFolder, vault, newVaultParent
    }

    private func picked(_ url: URL, for purpose: Picking) {
        switch purpose {
        case .vault:
            dismiss()
            Task { await model.switching { await model.openPicked(url) } }
        case .newVaultParent:
            parentFolder = url
            newName = ""
            // The name's capsule opens once the Files browser is gone.
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                showsNamePrompt = true
            }
        case .importFolder:
            isPlanning = true
            Task {
                importPlan = await model.planImport(from: url)
                isPlanning = false
            }
        }
    }

    private var contents: String {
        let bases = model.allBases
        let notes = bases.reduce(0) { $0 + model.noteCount(of: $1) }
        return Counts.notes(notes)
    }

    /// Its actions in the text's color, as the other rows of a sheet.
    private var encryptionRows: some View {
        encryptionContent
            .foregroundStyle(Color.primary)
    }

    @ViewBuilder
    private var encryptionContent: some View {
        if !model.vaultConfig.isEncryptionSetUp {
            Button {
                confirmsSetUp = true
            } label: {
                Label("Turn On Encryption", systemImage: "lock.shield")
            }
        } else if !hasKey && !model.isUnlocked {
            LabeledContent("Status", value: String(localized: "Key not on this iPhone"))
            Button {
                showsRecoveryEntry = true
            } label: {
                Label("Enter Recovery Key", systemImage: "key")
            }
        } else {
            // Each locked note and base opens on its own, with Face ID.
            LabeledContent("Status", value: model.isUnlocked ? String(localized: "Some open") : String(localized: "All locked"))
            if model.isUnlocked {
                Button {
                    model.relock()
                } label: {
                    Label("Lock Everything Now", systemImage: "lock.square.stack")
                }
            }
        }
    }

    private func setUp() {
        isWorking = true
        Task {
            let words = await model.setUpEncryption()
            isWorking = false
            if let words {
                hasKey = model.hasKeyOnDevice()
                recoveryWords = words
                showsRecoveryWords = true
            }
        }
    }
}

/// A vault's page in Settings, by its id.
private struct VaultPageRoute: Hashable {
    let id: UUID
}

/// The page of the open vault's icon.
private struct VaultIconRoute: Hashable {}

/// The open vault's icon, saved at each pick; the box is the one it has
/// until then.
private struct VaultIconPage: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        IconPicker(current: (model.currentVault?.iconChoice ?? .vaultDefault).text, color: nil) { icon in
            Task { await model.setVaultIcon(icon) }
        }
        .navigationTitle("Icon")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One vault's page: its name, typed in place, its icon, what it holds and where it
/// stands with iCloud when it is open, then Close and Forget.
private struct VaultPage: View {
    @Environment(MobileModel.self) private var model
    let vault: SavedVault
    /// Closes Settings.
    let close: () -> Void
    @State private var name = ""
    @State private var isForgetting = false

    private var isOpen: Bool { vault.id == model.currentVaultID }

    var body: some View {
        Form {
            Section {
                LabeledContent("Name") {
                    TextField("Name", text: $name, prompt: Text(vault.folderName))
                        .multilineTextAlignment(.trailing)
                        .submitLabel(.done)
                        .onSubmit { model.renameVault(vault.id, to: name) }
                }
                if isOpen {
                    NavigationLink(value: VaultIconRoute()) {
                        LabeledContent("Icon") { IconGlyph(icon: vault.iconChoice) }
                    }
                    LabeledContent("Contents", value: contents)
                    LabeledContent("iCloud") {
                        HStack(spacing: 6) {
                            if model.syncStatus.isDownloading {
                                ProgressView()
                            } else {
                                Image(systemName: model.syncStatus.isInICloud ? "checkmark.icloud.fill" : "iphone")
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            Text(Self.iCloudStatus(model.syncStatus))
                        }
                    }
                } else {
                    Button {
                        close()
                        Task { await model.openVault(vault) }
                    } label: {
                        Label("Open Vault", systemImage: "arrow.right.circle")
                    }
                    .foregroundStyle(Color.primary)
                }
            }
            .listRowBackground(Theme.card)

            Section {
                if isOpen {
                    Button("Close Vault", role: .destructive) {
                        model.closeToWelcome()
                        close()
                    }
                }
                Button("Forget This Vault…", role: .destructive) { isForgetting = true }
                    .alert("Forget “\(vault.name)”?", isPresented: $isForgetting) {
                        Button("Cancel", role: .cancel) {}
                        Button("Forget Vault", role: .destructive) {
                            let wasOpen = isOpen
                            model.forgetVault(vault.id)
                            if wasOpen { close() }
                        }
                    } message: {
                        Text("Its files stay where they are.")
                    }
            } footer: {
                Text("Forgetting a vault leaves its files where they are.")
            }
            .listRowBackground(Theme.card)
        }
        .pageBackground()
        .labelStyle(.row)
        .navigationTitle(vault.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = vault.name }
        .onDisappear { model.renameVault(vault.id, to: name) }
    }

    private var contents: String {
        let bases = model.allBases
        let notes = bases.reduce(0) { $0 + model.noteCount(of: $1) }
        return Counts.notes(notes, inBases: bases.count)
    }

    static func iCloudStatus(_ status: SyncStatus) -> String {
        if !status.isInICloud { return String(localized: "Only on this iPhone") }
        if status.isDownloading { return Counts.downloading(status.pending.count) }
        return String(localized: "Up to date")
    }
}

/// A plan, as a sheet's item.
private struct ImportPlanBox: Identifiable {
    let plan: VaultConverter.Plan
    var id: String { plan.source.path }
}

/// The recovery key, shown once right after encryption is turned on.
private struct RecoveryWordsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let words: [String]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Write down these 24 words in order and keep them somewhere safe. They are the only way to open your locked notes on a new device, and Agate will not show them again.")
                        .font(Theme.body)
                        .foregroundStyle(Theme.secondaryText)
                    RecoveryWordsGrid(words: words)
                        .padding(12)
                        .cardBackground(Theme.blockRadius)
                    Button {
                        dismiss()
                    } label: {
                        Text("I Wrote Them Down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .accentTint()
                    // iOS keeps a prominent button's label white whatever its tint:
                    // black on Ink in dark mode, white everywhere else.
                    .foregroundStyle(Theme.onAccent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .padding(.top, 6)
                }
                .padding(20)
            }
            .navigationTitle("Recovery Key")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
    }
}

/// Typing the 24 words on a device that does not have the vault key yet.
struct RecoveryKeyEntry: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isChecking = false

    private var wordCount: Int {
        text.split(whereSeparator: { $0.isWhitespace || $0 == "," }).count
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Type the 24 words of the recovery key, in order, separated by spaces.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                TextEditor(text: $text)
                    .font(.system(.body, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(height: 200)
                    .background(Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
                Text("\(wordCount) of 24 words")
                    .font(Theme.small)
                    .foregroundStyle(wordCount == 24 ? Color.primary : Theme.tertiaryText)
                Spacer()
                Button {
                    check()
                } label: {
                    Group {
                        if isChecking {
                            ProgressView()
                        } else {
                            Text("Unlock This Vault")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accentTint()
                // iOS keeps a prominent button's label white whatever its tint:
                // black on Ink in dark mode, the system's gray when disabled.
                .foregroundStyle(wordCount == 24 && !isChecking ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.tertiary))
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(wordCount != 24 || isChecking)
            }
            .padding(20)
            .navigationTitle("Recovery Key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
        .modifier(ErrorAlert())
    }

    private func check() {
        isChecking = true
        let typed = text
        Task {
            let ok = await model.useRecoveryKey(typed)
            isChecking = false
            if ok {
                text = ""
                dismiss()
            }
        }
    }
}

private struct CandidatesBox: Identifiable {
    let candidates: [ImportCandidate]
    var id: [String] { candidates.map(\.id) }
}

/// The folders of notes in this vault that can become bases, where they
/// are, as on the Mac: each picked or not, then converted.
private struct ConvertFoldersSheet: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let candidates: [ImportCandidate]
    @State private var chosen: Set<String> = []

    var body: some View {
        NavigationStack {
            Form {
                if candidates.isEmpty {
                    Text("Every folder of notes in this vault is already a base.")
                        .foregroundStyle(Theme.secondaryText)
                        .listRowBackground(Theme.card)
                } else {
                    Section {
                        ForEach(candidates) { candidate in
                            Toggle(isOn: Binding(
                                get: { chosen.contains(candidate.id) },
                                set: { if $0 { chosen.insert(candidate.id) } else { chosen.remove(candidate.id) } })) {
                                Text(candidate.name)
                                Text(Counts.items(candidate.itemCount))
                            }
                        }
                    } footer: {
                        Text("Each folder of notes becomes a base, where it is.")
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.page)
            .navigationTitle("Turn Folders into Bases")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Convert") {
                        let picked = candidates.filter { chosen.contains($0.id) }
                        Task {
                            await model.applyImport(picked)
                            dismiss()
                        }
                    }
                    .disabled(chosen.isEmpty)
                }
            }
            .onAppear { chosen = Set(candidates.map(\.id)) }
        }
    }
}

/// The pages of Settings under the vaults, each a row of its first page,
/// in the Mac's order.
enum SettingsCategory: String, CaseIterable, Identifiable, Hashable {
    case appearance, sharing, security, ai, importing

    var id: Self { self }

    var title: String {
        switch self {
        case .appearance: String(localized: "Appearance")
        case .sharing: String(localized: "Save to Agate")
        case .importing: String(localized: "Import")
        case .security: String(localized: "Security")
        case .ai: String(localized: "AI")
        }
    }

    var symbol: String {
        switch self {
        case .appearance: "paintpalette"
        case .sharing: "square.and.arrow.up"
        case .importing: "square.and.arrow.down"
        case .security: "lock.shield"
        case .ai: "sparkles"
        }
    }
}

/// A setting's name, and what it does in gray under it, in its own row.
private struct SettingsLines: View {
    let title: String
    let detail: String

    init(_ title: String, _ detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// The nine accent choices (eight colors plus Ink) in one quiet row: a small
/// round swatch each, the chosen one ringed, and its name under the row.
struct AccentGallery: View {
    let chosen: AccentChoice
    let pick: (AccentChoice) -> Void

    /// A swatch's size; its target stays `Theme.buttonSize` tall.
    private static let swatchSize: CGFloat = 26

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(AccentChoice.allCases) { accent in
                    Button {
                        pick(accent)
                    } label: {
                        ZStack {
                            Circle()
                                .strokeBorder(accent.isMonochrome ? Color.primary : accent.tint, lineWidth: 2)
                                .opacity(accent == chosen ? 1 : 0)
                            Circle()
                                .fill(accent.tint)
                                .overlay { Circle().strokeBorder(Color.primary.opacity(accent.isMonochrome ? 0.18 : 0.12), lineWidth: 0.5) }
                                .padding(3.5)
                        }
                        .frame(width: Self.swatchSize, height: Self.swatchSize)
                        .frame(maxWidth: .infinity, minHeight: Theme.buttonSize)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(accent.title)
                    .accessibilityAddTraits(accent == chosen ? .isSelected : [])
                }
            }
            Text(chosen.title)
                .font(Theme.small)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 10)
        .animation(Theme.motion, value: chosen)
    }
}

/// The app's ten icons (eight accents plus White and Black), shown at once
/// in two rows of five, the one on the Home Screen outlined. Picking one
/// keeps it whatever the color.
struct PebbleGallery: View {
    @Environment(\.colorScheme) private var colorScheme
    let chosen: AppIconOption
    let pick: (AppIconOption) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    var body: some View {
        let highlighted = chosen.galleryTile(dark: colorScheme == .dark)
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(AppIconOption.galleryCases) { option in
                Button {
                    pick(option)
                } label: {
                    VStack(spacing: 6) {
                        Image(option.pebbleImageName)
                            .resizable()
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                            }
                            .padding(4)
                            .choiceOutline(option == highlighted, cornerRadius: Theme.blockRadius)
                        Text(option.title)
                            .font(Theme.small)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(option == highlighted ? Color.primary : Theme.secondaryText)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(option.title) icon")
                .accessibilityAddTraits(option == highlighted ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

/// The crash and hang reports kept on this iPhone, to share or delete.
private struct CrashReportsRow: View {
    @State private var reports = CrashReports.shared

    var body: some View {
        Group {
            if reports.files.isEmpty {
                LabeledContent {
                    Text("None so far")
                } label: {
                    Text("Crash Reports")
                    Text("Kept on this iPhone only: nothing is sent.")
                }
            } else {
                ShareLink(items: reports.files) {
                    LabeledContent {
                        Text(reports.files.count == 1 ? "1 report" : "\(reports.files.count) reports")
                    } label: {
                        Text("Share Crash Reports")
                        Text("Kept on this iPhone only: nothing is sent unless you share them.")
                    }
                }
                Button("Delete Crash Reports", role: .destructive) { reports.removeAll() }
            }
        }
        .onAppear { reports.reload() }
    }
}
