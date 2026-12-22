import SwiftUI
import VaultKit

/// Agate › Settings (⌘,), laid out as System Settings: a sidebar of five
/// panes, each a list of groups in Apple's plain style, as Home: gray
/// containers on the page's own color. General (the vaults, what opens at
/// launch, Markdown files, the language), Appearance (the theme, the accent
/// color, the text's size, the app's icon), Security (encryption, the app
/// lock, privacy), AI (the chat and its models) and Connections (the
/// browser extension, Claude and Codex), each connection on its own page.
/// Only what is set is here: importing notes is in the File menu, the
/// keyboard shortcuts in the Help menu. As the main window, the
/// sidebar and the pane are one surface of the page's color, under a bar
/// that is only that color too: no split view panel, no bar of its own.
struct SettingsView: View {
    /// Not remembered: Settings always opens on General.
    @State private var pane: SettingsPane?
    /// The connection whose page shows, over their list.
    @State private var connection: Connection?

    init(pane: SettingsPane = .general, connection: Connection? = nil) {
        _pane = State(initialValue: pane)
        _connection = State(initialValue: connection)
    }

    var body: some View {
        let shown = pane ?? .general
        let isExtension = shown == .connections && connection == .webExtension
        HStack(spacing: 0) {
            // The selected pane on a pill of glass, as in the main sidebar.
            List(SettingsPane.allCases, selection: $pane) { option in
                Label(option.title, systemImage: option.symbol)
                    .tag(option)
                    .listRowBackground(SelectionPill(isOn: option == shown))
                    .background { if option == .general { ListTuner() } }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .frame(width: 190)
            Group {
                switch shown {
                case .general: GeneralPane()
                case .appearance: AppearancePane()
                case .security: SecurityPane()
                case .ai: AIPane()
                case .connections: ConnectionsPane(shown: $connection)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(shown.title)
        .background(Theme.page.ignoresSafeArea())
        .containerBackground(Theme.page, for: .window)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        // The extension's page holds its bases and the configuration side
        // by side.
        .frame(width: isExtension ? 920 : 700, height: isExtension ? 600 : 560)
        .onChange(of: pane) { connection = nil }
        // The window is kept when closed, so its state too: back to
        // General each time it closes, to open on it again.
        .onDisappear {
            pane = .general
            connection = nil
        }
        .onChange(of: SettingsRoute.shared.pane, initial: true) { _, asked in
            guard let asked else { return }
            pane = asked
            SettingsRoute.shared.pane = nil
        }
    }
}

/// The pane Settings opens on when something else opens it, as the chat
/// does on AI.
@MainActor
@Observable
final class SettingsRoute {
    static let shared = SettingsRoute()
    var pane: SettingsPane?
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, appearance, security, ai, connections

    var id: Self { self }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .appearance: String(localized: "Appearance")
        case .security: String(localized: "Security")
        case .ai: String(localized: "AI")
        case .connections: String(localized: "Connections")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .security: "lock.shield"
        case .ai: "sparkles"
        case .connections: "puzzlepiece.extension"
        }
    }
}

/// A pane's groups, one under the other, on the page's own color.
private struct SettingsPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                content
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
        .labeledContentStyle(SettingsRowStyle())
    }
}

/// A group of settings as Home's panels: its title above, its rows in one
/// gray container with a line between each. No border, no shadow. What
/// explains a setting is a second line of its row, not a note below.
private struct SettingsGroup<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(Theme.bodySemibold)
                    .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows.indices, id: \.self) { index in
                        rows[index]
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        if index < rows.count - 1 {
                            Rectangle()
                                .fill(Theme.border)
                                .frame(height: 0.5)
                                .padding(.horizontal, 12)
                        }
                    }
                }
            }
            .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
        }
    }
}

/// A row: its label on the left, a second line of it in gray, what it
/// shows or does on the right.
private struct SettingsRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Group(subviews: configuration.label) { lines in
                    ForEach(lines.indices, id: \.self) { index in
                        if index == 0 {
                            lines[index]
                        } else {
                            lines[index]
                                .font(Theme.small)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            configuration.content
        }
    }
}

// MARK: General

/// The vaults in the list, each opening its own page; then what opens at
/// launch, Markdown files and the language.
private struct GeneralPane: View {
    @Environment(AppModel.self) private var model
    /// The vault whose page shows, over the list.
    @State private var shown: UUID?

    var body: some View {
        if let space = model.spaces.first(where: { $0.id == shown }) {
            VaultPage(space: space) { shown = nil }
                .id(space.id)
        } else {
            SettingsPage {
                VaultList { shown = $0 }
                SettingsGroup {
                    if model.store != nil {
                        LabeledContent("Reopen Last Session's Tabs") {
                            Toggle("Reopen Last Session's Tabs", isOn: Binding(
                                get: { model.restoresTabs }, set: { model.setRestoresTabs($0) }))
                                .toggleStyle(.switch)
                                .switchTint()
                                .labelsHidden()
                        }
                    }
                    MarkdownDefaultRow()
                    LanguageRow()
                }
            }
        }
    }
}

/// The language Agate shows. A new one takes effect at the next launch:
/// Restart Now quits, saving everything, and opens Agate again.
private struct LanguageRow: View {
    @State private var language = AppLanguage.saved
    @State private var asksRestart = false

    var body: some View {
        LabeledContent("Language") {
            Picker(String(localized: "Language"), selection: $language) {
                ForEach(AppLanguage.allCases) { option in
                    Text(verbatim: option.name).tag(option)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
        .onChange(of: language) { _, new in
            new.save()
            asksRestart = true
        }
        .alert(String(localized: "Agate needs to restart to use this language."), isPresented: $asksRestart) {
            Button(String(localized: "Restart Now")) { Relaunch.now() }
            Button(String(localized: "Later"), role: .cancel) {}
        }
    }
}

/// Every vault in one group, the open one checked, each a row that opens
/// its page; then a menu to add one: new, opened, or made from notes.
private struct VaultList: View {
    @Environment(AppModel.self) private var model
    let show: (UUID) -> Void

    var body: some View {
        SettingsGroup(title: String(localized: "Vaults")) {
            ForEach(model.spaces) { space in
                let isOpen = space.id == model.currentSpaceID && model.store != nil
                Button {
                    show(space.id)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .opacity(isOpen ? 1 : 0)
                            .accessibilityHidden(!isOpen)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(space.name)
                                .font(isOpen ? Theme.bodySemibold : Theme.body)
                            Text(isOpen ? contents : VaultPage.shortPath(URL(fileURLWithPath: space.path)))
                                .font(Theme.small)
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 8)
                        if isOpen { SyncLabel(status: model.syncStatus) }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.tertiaryText)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOpen ? .isSelected : [])
            }
            Menu {
                Button("New Vault…") { VaultPanels.create(model) }
                Button("Open Vault…") { VaultPanels.open(model) }
                Button("Import Notes…") { model.leaveSettings { $0.showImportAssistant() } }
                    .disabled(!model.isVaultOpen)
            } label: {
                Label("Add Vault…", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
        }
        .labelStyle(SettingsActionLabelStyle())
    }

    private var contents: String {
        let bases = model.openBases
        let notes = bases.reduce(0) { $0 + model.noteCount(of: $1) }
        return Counts.notes(notes) + " · " + Counts.bases(bases.count)
    }
}

/// An action row of Settings: its symbol in gray, its title in the text's
/// color, as the checkmark column of the vaults above.
private struct SettingsActionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 16)
            configuration.title
        }
    }
}

/// One vault's page: its name, typed in place, its folder, what it holds
/// and where it stands with iCloud when it is open, and Forget.
private struct VaultPage: View {
    @Environment(AppModel.self) private var model
    let space: Space
    let back: () -> Void
    @State private var name = ""
    @FocusState private var isNameFocused: Bool
    @State private var isForgetting = false

    private var isOpen: Bool { space.id == model.currentSpaceID && model.store != nil }
    /// The open vault's folder as it is now, the others' as last opened.
    private var folder: URL {
        if isOpen, let store = model.store { return store.root }
        return URL(fileURLWithPath: space.path)
    }

    var body: some View {
        SettingsPage {
            Button(action: back) {
                Label("Vaults", systemImage: "chevron.left")
            }
            .buttonBorderShape(.capsule)

            SettingsGroup(title: space.name) {
                LabeledContent("Name") {
                    TextField("Name", text: $name, prompt: Text(space.folderName))
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(Theme.secondaryText)
                        .focused($isNameFocused)
                        .onSubmit(rename)
                        .onChange(of: isNameFocused) { _, isFocused in if !isFocused { rename() } }
                }
                LabeledContent("Location") {
                    HStack(spacing: 8) {
                        Text(Self.shortPath(folder))
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Show in Finder") { model.revealInFinder(folder) }
                    }
                }
                if isOpen {
                    LabeledContent("Contents") {
                        Text(contents)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    LabeledContent("iCloud") {
                        SyncLabel(status: model.syncStatus)
                    }
                } else {
                    LabeledContent("Open in Agate") {
                        Button("Open Vault") { model.openSpace(space) }
                    }
                }
            }

            SettingsGroup {
                LabeledContent {
                    Button("Forget This Vault…", role: .destructive) { isForgetting = true }
                } label: {
                    Text("Forget")
                    Text("Its files stay where they are.")
                }
                .confirmationDialog("Forget “\(space.name)”?", isPresented: $isForgetting) {
                    Button("Forget Vault", role: .destructive) { forget() }
                } message: {
                    Text("Its files stay where they are.")
                }
            }
        }
        .onAppear { name = space.name }
    }

    /// The name typed, or the folder's when it is left empty.
    private func rename() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        model.renameSpace(space.id, to: trimmed.isEmpty ? space.folderName : trimmed)
        name = trimmed.isEmpty ? space.folderName : trimmed
    }

    private func forget() {
        guard isOpen else {
            model.forgetSpace(space.id)
            back()
            return
        }
        // Settings closes with the open vault: without one there is
        // nothing left to set here, and the welcome screen is behind it.
        // The dialog may still be the key window, as a sheet on Settings.
        let settings = NSApp.keyWindow.map { $0.sheetParent ?? $0 }
        model.forgetSpace(space.id)
        settings?.close()
    }

    private var contents: String {
        let bases = model.openBases
        let notes = bases.reduce(0) { $0 + model.noteCount(of: $1) }
        return Counts.notes(notes, inBases: bases.count)
    }

    /// The folder's path, from `~` when it is in the home folder.
    static func shortPath(_ url: URL) -> String {
        let path = url.path
        guard let home = VaultPanels.homeFolder?.path, path.hasPrefix(home) else { return path }
        let rest = path.dropFirst(home.count)
            .replacingOccurrences(of: "/Library/Mobile Documents/com~apple~CloudDocs", with: "/iCloud Drive")
        return "~" + rest
    }
}

// MARK: Appearance

/// The colors and the text's size, then the app's icon.
private struct AppearancePane: View {
    var body: some View {
        SettingsPage {
            LookGroup()
            AppIconGroup()
        }
    }
}

/// The theme, the accent color, Boring Mode and the size of the text.
private struct LookGroup: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsGroup {
            @Bindable var model = model
            LabeledContent("Theme") {
                CapsulePicker(
                    AppAppearance.allCases, selection: $model.appearance, optionWidth: 40,
                    help: { $0.title }, symbol: { $0.symbol }
                ) { $0.title }
            }
            LabeledContent {
                HStack(spacing: 8) {
                    ForEach(AccentChoice.allCases) { accent in
                        AccentSwatch(accent: accent, isOn: model.accent == accent) {
                            model.accent = accent
                        }
                    }
                }
            } label: {
                Text("Accent Color")
            }
            LabeledContent {
                Toggle("Boring Mode", isOn: $model.isBoring)
                    .toggleStyle(.switch)
                    .switchTint()
                    .labelsHidden()
            } label: {
                Text("Boring Mode")
            }
            TextSizeRow()
        }
    }
}

/// The size of the notes' text, also set with ⌘+, ⌘− and ⌘0: a slider
/// between a small and a large A, as in the system's own text size
/// setting, its size in points, and a button back to 15 points.
private struct TextSizeRow: View {
    var body: some View {
        let textSize = EditorTextSize.shared
        LabeledContent {
            HStack(spacing: 10) {
                // Without a step, macOS draws no tick under the track;
                // the size rounds itself to whole points.
                Slider(
                    value: Binding(
                        get: { Double(textSize.size) },
                        set: { textSize.size = CGFloat($0) }),
                    in: Double(EditorTextSize.range.lowerBound)...Double(EditorTextSize.range.upperBound)
                ) {
                    Text("Text Size")
                } minimumValueLabel: {
                    Text(verbatim: "A").font(.system(size: 11))
                } maximumValueLabel: {
                    Text(verbatim: "A").font(.system(size: 17))
                }
                .labelsHidden()
                .controlSize(.small)
                .accentTint()
                .frame(width: 200)
                Text("\(Int(textSize.size)) pt")
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
                    .frame(minWidth: 40, alignment: .trailing)
                Button {
                    textSize.reset()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Theme.secondaryText)
                .help(String(localized: "Actual Size"))
                .accessibilityLabel(String(localized: "Actual Size"))
                .disabled(textSize.size == EditorTextSize.standard)
            }
        } label: {
            Text("Text Size")
        }
    }
}

/// The Dock's icon: the accent's pebble, or one picked in the gallery,
/// which shows only then.
private struct AppIconGroup: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        SettingsGroup(title: String(localized: "App Icon")) {
            Toggle("Match Accent Color", isOn: Binding(
                get: { model.appIcon == .matchingAccent },
                set: { model.appIcon = $0 ? .matchingAccent : .pebble(AppIconOption.accent(model.accent).galleryTile(dark: colorScheme == .dark)) }))
                .toggleStyle(.switch)
                .switchTint()
            if model.appIcon != .matchingAccent {
                PebbleGallery(chosen: model.appIcon.icon(for: model.accent)) { option in
                    model.appIcon = .pebble(option)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

/// The app's ten icons (eight accents plus White and Black), shown in two
/// rows of five across the group, the one in the Dock outlined. Picking one
/// keeps it whatever the color.
struct PebbleGallery: View {
    @Environment(\.colorScheme) private var colorScheme
    let chosen: AppIconOption
    let pick: (AppIconOption) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    var body: some View {
        let highlighted = chosen.galleryTile(dark: colorScheme == .dark)
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(AppIconOption.galleryCases) { option in
                Button {
                    pick(option)
                } label: {
                    VStack(spacing: 4) {
                        // The icon itself, as the Dock shows it: compiled macOS
                        // icons carry ~10% built-in transparent padding around
                        // the squircle, so the outline sits tight around the
                        // visible icon rather than outside that margin.
                        Image(nsImage: option.dockIcon)
                            .resizable()
                            .frame(width: 66, height: 66)
                            .frame(width: 60, height: 60)
                            .choiceOutline(option == highlighted, cornerRadius: Theme.blockRadius)
                        Text(option.title)
                            .font(.caption)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(option == highlighted ? Color.primary : Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .help("\(option.title) icon")
                .accessibilityLabel("\(option.title) icon")
                .accessibilityAddTraits(option == highlighted ? .isSelected : [])
            }
        }
    }
}

/// A round swatch of an accent color, as in System Settings: ringed when
/// chosen, its name in the tooltip. Ink shows as it draws: black in light
/// mode, white in dark mode.
struct AccentSwatch: View {
    let accent: AccentChoice
    let isOn: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            ZStack {
                Circle()
                    .strokeBorder(ring, lineWidth: 2)
                    .opacity(isOn ? 1 : 0)
                Circle()
                    .fill(fill)
                    .overlay { Circle().strokeBorder(Color.primary.opacity(accent.isMonochrome ? 0.18 : 0.12), lineWidth: 0.5) }
                    .padding(4)
            }
            .frame(width: 24, height: 24)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(accent.title)
        .accessibilityLabel(accent.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var fill: Color {
        Color(nsColor: accent.color)
    }

    private var ring: Color {
        accent.isMonochrome ? Color.primary : fill
    }
}

// MARK: Security

private struct SecurityPane: View {
    @Environment(AppModel.self) private var model
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    var body: some View {
        @Bindable var model = model
        SettingsPage {
            SettingsGroup {
                LabeledContent {
                    if !model.isVaultOpen {
                        EmptyView()
                    } else if !model.isEncryptionSetUp {
                        Button("Turn On…") { model.leaveSettings { $0.sheet = .encryptionSetUp } }
                    } else if !model.keyring.isEmpty {
                        Button("Lock Everything Now") { model.lockNow() }
                    } else {
                        Text("On")
                            .foregroundStyle(Theme.secondaryText)
                    }
                } label: {
                    Text("Encryption")
                    Text(detail)
                }
                if model.isVaultOpen, model.isEncryptionSetUp {
                    LabeledContent("Unlock on Another Device") {
                        Button("Recovery Key…") { model.leaveSettings { $0.sheet = .recoveryEntry } }
                    }
                }
                LabeledContent("Require Touch ID to Open Agate") {
                    Toggle("Require Touch ID to Open Agate", isOn: $model.requiresAppUnlock)
                        .toggleStyle(.switch)
                        .switchTint()
                        .labelsHidden()
                }
            }

            SettingsGroup(title: String(localized: "Privacy")) {
                LabeledContent {
                    Toggle("Load Web Images", isOn: $loadsWebImages)
                        .toggleStyle(.switch)
                        .switchTint()
                        .labelsHidden()
                } label: {
                    Text("Load Web Images")
                    Text(Self.webImagesNote)
                }
                CrashReportsRow()
            }
        }
    }

    private static let webImagesNote = String(localized: "A note from someone else can then see when you open it.")

    private var detail: String {
        guard model.isVaultOpen else { return String(localized: "Open a vault to lock its notes.") }
        guard model.isEncryptionSetUp else { return String(localized: "Locks the notes and bases you choose.") }
        return model.keyring.isEmpty ? String(localized: "Locked notes open with Touch ID.") : String(localized: "Some locked notes are open.")
    }
}

/// Where the vault stands with iCloud: up to date, downloading, or only
/// on this Mac.
struct SyncLabel: View {
    let status: SyncStatus

    var body: some View {
        HStack(spacing: 6) {
            if !status.isInICloud {
                Image(systemName: "laptopcomputer")
                    .foregroundStyle(.secondary)
                Text("Only on this Mac")
                    .foregroundStyle(.secondary)
            } else if status.isDownloading {
                ProgressView()
                    .controlSize(.small)
                Text(status.pending.count == 1 ? "Downloading 1 file" : "Downloading \(status.pending.count) files")
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "checkmark.icloud.fill")
                    .foregroundStyle(.secondary)
                Text("Up to date")
            }
        }
    }
}

// MARK: AI

/// The chat: whether there is one, the models it answers with, and whether
/// its changes wait for the person. Off, the switch is alone.
private struct AIPane: View {
    var body: some View {
        @Bindable var settings = AISettings.shared
        SettingsPage {
            SettingsGroup {
                LabeledContent {
                    Toggle("Use AI", isOn: $settings.isOn)
                        .toggleStyle(.switch)
                        .switchTint()
                        .labelsHidden()
                } label: {
                    Text("Use AI")
                    Text("A chat beside your notes (⌘J). Off, nothing is sent.")
                }
                if settings.isOn {
                    LabeledContent {
                        Toggle("Ask Before Changing Notes", isOn: $settings.asksBeforeChanging)
                            .toggleStyle(.switch)
                            .switchTint()
                            .labelsHidden()
                    } label: {
                        Text("Ask Before Changing Notes")
                        if !settings.asksBeforeChanging {
                            Text("Only moving a note to the Trash is still asked.")
                        }
                    }
                }
            }
            if settings.isOn { ModelsGroup() }
        }
        .animation(Theme.quick, value: settings.isOn)
    }
}

/// What the chat can answer with, in one list: the agents of this Mac and
/// the providers added, then a menu to add another.
private struct ModelsGroup: View {
    /// The provider being added: a preset's id, or `AddProviderForm.custom`.
    @State private var adding: String?
    /// The agent being looked for on this Mac.
    @State private var lookingFor: CLITool?
    @State private var error: String?

    var body: some View {
        let settings = AISettings.shared
        SettingsGroup(title: String(localized: "Models")) {
            ForEach(settings.agents) { agent in
                LabeledContent {
                    Button("Remove") { settings.remove(agent) }
                } label: {
                    Text(verbatim: agent.name)
                    Text(agent == .claudeCode ? "With your Claude account" : "With your ChatGPT account")
                }
            }
            ForEach(settings.providers) { provider in
                LabeledContent {
                    Button("Remove") { settings.remove(provider) }
                } label: {
                    Text(verbatim: provider.name)
                    Text(detail(of: provider))
                }
            }
            if let adding {
                AddProviderForm(choice: adding) { self.adding = nil }
                    .id(adding)
            } else {
                LabeledContent {
                    if lookingFor != nil {
                        ProgressView().controlSize(.small)
                    } else {
                        addMenu
                    }
                } label: {
                    Text(isEmpty ? String(localized: "Connect a Model") : String(localized: "Another Model"))
                    if let error {
                        Text(error)
                    } else if isEmpty {
                        Text("Your Claude or ChatGPT account, an API key, or a server such as Ollama.")
                    }
                }
            }
        }
    }

    private var isEmpty: Bool {
        AISettings.shared.agents.isEmpty && AISettings.shared.providers.isEmpty
    }

    private var addMenu: some View {
        let settings = AISettings.shared
        return Menu("Add") {
            Section("With Your Account") {
                ForEach(CLITool.allCases.filter { !settings.agents.contains($0) }) { agent in
                    Button(agent.name) { add(agent) }
                }
            }
            Section("With an API Key") {
                ForEach(ChatProvider.presets.filter { settings.provider(id: $0.id) == nil }) { preset in
                    Button(preset.name) { startAdding(preset.id) }
                }
            }
            Divider()
            Button("Other Server…") { startAdding(AddProviderForm.custom) }
        }
        .fixedSize()
    }

    private func startAdding(_ choice: String) {
        error = nil
        adding = choice
    }

    /// Turns the agent on once it is found on this Mac.
    private func add(_ agent: CLITool) {
        error = nil
        lookingFor = agent
        Task {
            do { try await AISettings.shared.add(agent) } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            lookingFor = nil
        }
    }

    private func detail(of provider: ChatProvider) -> String {
        let settings = AISettings.shared
        if let error = settings.modelErrors[provider.id] { return error }
        guard let models = settings.models[provider.id] else { return provider.baseURL.host() ?? provider.baseURL.absoluteString }
        return models.count == 1 ? String(localized: "1 model") : String(localized: "\(models.count) models")
    }
}

/// Adding a provider: its key, or the address of a server of the
/// person's. The key is tried before it is kept.
private struct AddProviderForm: View {
    /// A preset's id, or `custom`.
    let choice: String
    let done: () -> Void
    @State private var key = ""
    @State private var name = "Ollama"
    @State private var address = "http://localhost:11434/v1"
    @State private var needsKey = false
    @State private var isTrying = false
    @State private var error: String?

    static let custom = "custom"

    var body: some View {
        let isCustom = choice == Self.custom
        VStack(alignment: .leading, spacing: 10) {
            Text(isCustom ? String(localized: "Other Server") : ChatProvider.presets.first { $0.id == choice }?.name ?? "")
                .font(Theme.bodySemibold)
            if isCustom {
                TextField("Name", text: $name)
                    .textFieldStyle(.gray)
                TextField("Address", text: $address)
                    .textFieldStyle(.gray)
                Toggle("Needs a Key", isOn: $needsKey)
                    .toggleStyle(.checkbox)
            }
            if !isCustom || needsKey {
                SecureField("API Key", text: $key)
                    .textFieldStyle(.gray)
                if let page = Self.keyPages[choice] {
                    Link("Get a key from \(ChatProvider.presets.first { $0.id == choice }?.name ?? "")", destination: page)
                        .font(Theme.small)
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(Theme.small)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", action: done)
                    .keyboardShortcut(.cancelAction)
                Button {
                    add()
                } label: {
                    if isTrying { ProgressView().controlSize(.small) } else { Text("Add") }
                }
                .buttonStyle(.borderedProminent)
                .accentTint()
                .keyboardShortcut(.defaultAction)
                .disabled(isTrying || provider == nil || ((!isCustom || needsKey) && key.trimmingCharacters(in: .whitespaces).isEmpty))
            }
            .buttonBorderShape(.capsule)
        }
    }

    /// The provider as set so far; nil while the address is not one.
    private var provider: ChatProvider? {
        guard choice == Self.custom else { return ChatProvider.presets.first { $0.id == choice } }
        guard let url = URL(string: address.trimmingCharacters(in: .whitespaces)), url.scheme?.hasPrefix("http") == true, url.host() != nil
        else { return nil }
        let shown = name.trimmingCharacters(in: .whitespaces)
        return ChatProvider.custom(name: shown.isEmpty ? (url.host() ?? "Server") : shown, baseURL: url, needsKey: needsKey)
    }

    private func add() {
        guard let provider else { return }
        isTrying = true
        error = nil
        Task {
            do {
                try await AISettings.shared.add(provider, key: key.trimmingCharacters(in: .whitespacesAndNewlines))
                done()
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isTrying = false
        }
    }

    private static let keyPages: [String: URL] = [
        "anthropic": URL(string: "https://console.anthropic.com/settings/keys")!,
        "openai": URL(string: "https://platform.openai.com/api-keys")!,
        "google": URL(string: "https://aistudio.google.com/apikey")!,
        "mistral": URL(string: "https://console.mistral.ai/api-keys")!,
        "openrouter": URL(string: "https://openrouter.ai/keys")!,
    ]
}

// MARK: Connections

/// What works with Agate from outside it.
enum Connection: Hashable, CaseIterable, Identifiable {
    case webExtension, otherAI

    var id: Self { self }

    var title: String {
        switch self {
        case .webExtension: String(localized: "Web Extension")
        case .otherAI: String(localized: "Claude and Codex")
        }
    }

    var detail: String {
        switch self {
        case .webExtension: String(localized: "Save pages from your browser to a base.")
        case .otherAI: String(localized: "Work on your notes from their own app.")
        }
    }

    var symbol: String {
        switch self {
        case .webExtension: "safari"
        case .otherAI: "sparkles"
        }
    }
}

/// The connections, one row each; a row opens its page. With AI off, that
/// of the other AI apps is not there.
private struct ConnectionsPane: View {
    @Binding var shown: Connection?

    var body: some View {
        switch shown {
        case .webExtension:
            VStack(alignment: .leading, spacing: 0) {
                back
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                WebExtensionPane()
            }
        case .otherAI:
            SettingsPage {
                back
                OtherAppsGroups()
            }
        case nil:
            SettingsPage {
                SettingsGroup {
                    ForEach(Connection.allCases.filter { $0 != .otherAI || AISettings.shared.isOn }) { connection in
                        Button {
                            shown = connection
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: connection.symbol)
                                    .foregroundStyle(Theme.secondaryText)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(connection.title)
                                    Text(connection.detail)
                                        .font(Theme.small)
                                        .foregroundStyle(Theme.secondaryText)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.tertiaryText)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var back: some View {
        Button {
            shown = nil
        } label: {
            Label("Connections", systemImage: "chevron.left")
        }
        .buttonBorderShape(.capsule)
    }
}

/// agate-mcp, for an AI in another app (Claude, Codex) to work on the
/// vault with Agate's tools (docs/mcp.md): installed once, then added to
/// each app.
private struct OtherAppsGroups: View {
    @Environment(AppModel.self) private var model
    @State private var readOnly = false
    /// What was copied last, for its button to say so a moment.
    @State private var copied: String?

    static let instructions = URL(string: "https://github.com/zakblf/Agate/blob/main/docs/mcp.md")!
    /// The repository is its own Homebrew tap (Formula/agate-mcp.rb).
    static let install = "brew tap zakblf/agate https://github.com/zakblf/Agate\nbrew install --HEAD zakblf/agate/agate-mcp\n"

    var body: some View {
        SettingsGroup(title: Connection.otherAI.title) {
            LabeledContent {
                HStack(spacing: 8) {
                    Button("Instructions") { NSWorkspace.shared.open(Self.instructions) }
                    copyButton(Self.install, key: "install")
                }
            } label: {
                Text("Install agate-mcp")
                Text("Paste it in Terminal, once. It never opens what is locked.")
            }
            LabeledContent("Read Only") {
                Toggle("Read Only", isOn: $readOnly)
                    .toggleStyle(.switch)
                    .switchTint()
                    .labelsHidden()
            }
        }
        if let root = model.store?.root {
            SettingsGroup(title: String(localized: "Add This Vault To")) {
                ForEach(AIClient.allCases) { client in
                    LabeledContent {
                        copyButton(client.setup(vault: root.path, readOnly: readOnly), key: client.rawValue)
                    } label: {
                        Text(verbatim: client.name)
                        Text(client.place)
                    }
                }
            }
        }
    }

    /// Copies `text`, and says Copied a moment.
    private func copyButton(_ text: String, key: String) -> some View {
        Button(copied == key ? String(localized: "Copied") : String(localized: "Copy")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = key
            Task {
                try? await Task.sleep(for: .seconds(2))
                if copied == key { copied = nil }
            }
        }
    }
}

/// The MCP clients that page gives a setup for, each in its own form.
private enum AIClient: String, CaseIterable, Identifiable {
    case claudeCode, claudeDesktop, codex

    var id: Self { self }

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .claudeDesktop: "Claude Desktop"
        case .codex: "Codex"
        }
    }

    func arguments(vault: String, readOnly: Bool) -> [String] {
        ["--vault", vault] + (readOnly ? ["--read-only"] : [])
    }

    /// What is copied: a command for Claude Code, the lines of a settings
    /// file for the others.
    func setup(vault: String, readOnly: Bool) -> String {
        let arguments = arguments(vault: vault, readOnly: readOnly)
        switch self {
        case .claudeCode:
            return "claude mcp add agate -- agate-mcp " + arguments.map(Self.shellQuoted).joined(separator: " ")
        case .claudeDesktop:
            let config: [String: Any] = ["mcpServers": ["agate": ["command": Self.installedPath, "args": arguments]]]
            let data = (try? JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
            return String(decoding: data, as: UTF8.self)
        case .codex:
            let list = arguments.map(Self.tomlQuoted).joined(separator: ", ")
            return "[mcp_servers.agate]\ncommand = \"agate-mcp\"\nargs = [\(list)]\n"
        }
    }

    /// Where what is copied goes.
    var place: String {
        switch self {
        case .claudeCode: String(localized: "Paste it in Terminal.")
        case .claudeDesktop: String(localized: "Paste it in claude_desktop_config.json.")
        case .codex: String(localized: "Paste it in ~/.codex/config.toml.")
        }
    }

    /// Where Homebrew puts agate-mcp: Claude Desktop needs the whole path.
    static var installedPath: String {
        #if arch(arm64)
        return "/opt/homebrew/bin/agate-mcp"
        #else
        return "/usr/local/bin/agate-mcp"
        #endif
    }

    static func shellQuoted(_ text: String) -> String {
        guard text.contains(where: { !($0.isLetter || $0.isNumber || "-_./~".contains($0)) }) else { return text }
        return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func tomlQuoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

// MARK: Shortcuts

/// Every key Agate answers, by what it acts on. The keys are set where
/// each command is made (`AppCommands`, `Tabs`, `MarkdownEditor`, the
/// table and list views): a new one is added here too. In a window of its
/// own, from the Help menu.
struct ShortcutsView: View {
    static let windowID = "shortcuts"

    private static let groups: [(title: String, keys: [(String, String)])] = [
        (String(localized: "General"), [
            (String(localized: "Search notes and commands"), "⌘K"),
            (String(localized: "Settings"), "⌘,"),
            (String(localized: "Keyboard Shortcuts"), "⌘/"),
            (String(localized: "Open Vault"), "⌘O"),
            (String(localized: "New Vault"), "⌥⌘N"),
            (String(localized: "Switch to vault 1 to 9"), "⌃1 … ⌃9"),
            (String(localized: "Show or hide the sidebar"), "⌃⌘S"),
            (String(localized: "Show or hide the chat"), "⌘J"),
        ]),
        (String(localized: "Notes and Bases"), [
            (String(localized: "New Note"), "⌘N"),
            (String(localized: "New Base"), "⇧⌘N"),
            (String(localized: "Fields of the base"), "⌥⌘,"),
            (String(localized: "Add Filter"), "⇧⌘F"),
            (String(localized: "Show view 1 to 9 of the base"), "⌃⌘1 … ⌃⌘9"),
            (String(localized: "Move the selected note to the Trash, in a list"), "⌫"),
        ]),
        (String(localized: "Tabs and Navigation"), [
            (String(localized: "New Tab"), "⌘T"),
            (String(localized: "Close Tab"), "⌘W"),
            (String(localized: "Go to tab 1 to 8"), "⌘1 … ⌘8"),
            (String(localized: "Go to the last tab"), "⌘9"),
            (String(localized: "Next Tab"), "⇧⌘]"),
            (String(localized: "Previous Tab"), "⇧⌘["),
            (String(localized: "Back"), "⌘["),
            (String(localized: "Forward"), "⌘]"),
            (String(localized: "Home"), "⇧⌘H"),
            (String(localized: "Open in a new tab"), "⌘-click"),
        ]),
        (String(localized: "Writing"), [
            (String(localized: "Bold"), "⌘B"),
            (String(localized: "Italic"), "⌘I"),
            (String(localized: "Code"), "⌘E"),
            (String(localized: "Strikethrough"), "⇧⌘X"),
            (String(localized: "Highlight"), "⇧⌘M"),
            (String(localized: "Text"), "⌥⌘0"),
            (String(localized: "Heading 1, 2 or 3"), "⌥⌘1 … ⌥⌘3"),
            (String(localized: "To-do"), "⌥⌘4"),
            (String(localized: "Bulleted list"), "⌥⌘5"),
            (String(localized: "Numbered list"), "⌥⌘6"),
            (String(localized: "Find in the note"), "⌘F"),
            (String(localized: "Find and replace"), "⌥⌘F"),
            (String(localized: "Next or previous match"), "⌘G  ⇧⌘G"),
            (String(localized: "Bigger or smaller text"), "⌘+  ⌘−"),
            (String(localized: "Actual size"), "⌘0"),
            (String(localized: "Go to a heading"), "⇧⌘O"),
            (String(localized: "Fold or unfold a section"), "⌥⌘←  ⌥⌘→"),
            (String(localized: "Unfold all"), "⌥⇧⌘→"),
            (String(localized: "Show the Markdown source"), "⌥⌘U"),
        ]),
        (String(localized: "Tables"), [
            (String(localized: "Move between cells"), "← → ↑ ↓ ⇥ ⇧⇥"),
            (String(localized: "Edit a cell, or open its note"), String(localized: "↩ or Space")),
            (String(localized: "Leave the cell"), "⎋"),
        ]),
        (String(localized: "Encryption"), [
            (String(localized: "Lock or unlock locked notes and bases"), "⌃⌘L"),
        ]),
    ]

    var body: some View {
        SettingsPage {
            ForEach(Self.groups, id: \.title) { group in
                SettingsGroup(title: group.title) {
                    ForEach(group.keys, id: \.0) { name, keys in
                        LabeledContent(name) {
                            Text(keys)
                                .foregroundStyle(Theme.secondaryText)
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
    }
}

extension AppModel {
    /// Closes Settings, then opens what `open` asks for over the window
    /// in front: a floating window shows over the page, not behind
    /// Settings.
    func leaveSettings(_ open: (AppModel) -> Void) {
        let settings = NSApp.keyWindow.map { $0.sheetParent ?? $0 }
        settings?.close()
        activeWindow?.window?.makeKeyAndOrderFront(nil)
        open(self)
    }
}

/// The crash and hang reports kept on this Mac, to look at or delete.
private struct CrashReportsRow: View {
    @State private var reports = CrashReports.shared

    var body: some View {
        LabeledContent {
            HStack {
                Button("Show in Finder") {
                    try? FileManager.default.createDirectory(at: CrashReports.folder, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([reports.files.first ?? CrashReports.folder])
                }
                Button("Delete") { reports.removeAll() }
                    .disabled(reports.files.isEmpty)
            }
        } label: {
            Text("Crash Reports")
            Text(Self.detail(reports.files.count))
        }
        .onAppear { reports.reload() }
    }

    static func detail(_ count: Int) -> String {
        let kept = count == 0 ? String(localized: "None so far") : count == 1 ? String(localized: "1 report") : String(localized: "\(count) reports")
        return kept + String(localized: ", kept on this Mac only: nothing is sent.")
    }
}
