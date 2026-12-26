import SwiftUI
import VaultKit

enum AppTab: Hashable {
    /// The page of the tab in front.
    case home
    /// The tabs side by side.
    case tabs
    case search
}

/// The welcome screen until a vault is open, then its pages over one bar.
struct RootView: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        let promptTitle = model.encryptionPrompt == .enterRecoveryKey ? String(localized: "Recovery Key Needed") : String(localized: "Encryption Is Off")
        ZStack {
            if model.isVaultOpen {
                MainTabs()
            } else if model.isSwitching {
                // A vault new to this iPhone may wait on iCloud a while:
                // the words say something is under way.
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Opening Vault…")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.page)
            } else {
                WelcomeView()
            }
            if model.isAppLocked {
                AppLockScreen()
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .animation(Theme.quick, value: model.isAppLocked)
        .onChange(of: model.isAppLocked) { _, locked in
            // Nothing stays above the lock screen.
            if locked {
                model.options.close()
                model.showsAISettings = false
                model.showsSettings = false
                model.showsRecoveryEntry = false
            }
        }
        .overlay(alignment: .top) {
            ConflictBanner()
        }
        .optionsSheet()
        .modifier(ToastOverlay())
        .modifier(ErrorAlert())
        .modifier(BasePrompts())
        .alert(
            promptTitle,
            isPresented: Binding(
                get: { model.encryptionPrompt != nil },
                set: { if !$0 { model.encryptionPrompt = nil } }),
            presenting: model.encryptionPrompt
        ) { prompt in
            switch prompt {
            case .setUp:
                Button("Open Settings") { model.showsSettings = true }
            case .enterRecoveryKey:
                Button("Enter Recovery Key") { model.showsRecoveryEntry = true }
            }
            Button("Cancel", role: .cancel) {}
        } message: { prompt in
            switch prompt {
            case .setUp:
                Text("Turn on encryption in Settings to lock notes and bases.")
            case .enterRecoveryKey:
                Text("This iPhone does not have the vault key yet. Enter your 24-word recovery key once.")
            }
        }
        .sheet(isPresented: Binding(get: { model.showsSettings }, set: { model.showsSettings = $0 })) {
            SettingsScreen()
        }
        .sheet(isPresented: Binding(get: { model.showsRecoveryEntry }, set: { model.showsRecoveryEntry = $0 })) {
            RecoveryKeyEntry()
        }
        .sheet(item: Binding(
            get: { model.importReport.map(ReportBox.init) },
            set: { if $0 == nil { model.importReport = nil } })
        ) { box in
            ImportReportSheet(report: box.report)
        }
    }
}

/// The pages of the open vault, a tab at a time, and the bar over them.
/// Search is a page over the one it was opened from; the chat is a panel that
/// grows from the bar.
private struct MainTabs: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var search = SearchQuery()
    /// What the keyboard covers of the screen.
    @State private var keyboard: CGFloat = 0
    /// The page ignores a keyboard that is not its own, until it has left:
    /// told sooner, it would jump.
    @State private var isPageStill = false
    /// The results, and the tabs, while they fade: taken out at once, they
    /// would vanish.
    @State private var keepsResults = false
    @State private var keepsTabs = false

    var body: some View {
        let pages = model.pages
        let isSearch = model.tab == .search, isTabs = model.tab == .tabs
        let isCovered = isSearch || isTabs || model.showsChat
        let room = keyboard > 0 ? 0 : Dock.room
        let pageRoom = isCovered || isPageStill ? Dock.room : room
        ZStack {
            Theme.page
                .ignoresSafeArea()
            HomeTab(router: pages.active.router)
                .id(pages.activeID)
                .transition(.opacity)
                .overDock(pageRoom)
                .ignoresSafeArea(isCovered || isPageStill ? .keyboard : [], edges: .bottom)
                // Without it, the page jumps by the height of the status
                // bar as a keyboard leaves.
                .geometryGroup()
                .allowsHitTesting(!isCovered)
                .accessibilityHidden(isCovered)
            if isSearch || keepsResults {
                // The page under is gone before the results show, so their
                // words never cross.
                Theme.page
                    .ignoresSafeArea()
                    .opacity(isSearch ? 1 : 0)
                    .transition(.opacity.animation(Theme.quick))
                SearchTab(search: search)
                    .overDock(keyboard > 0 ? Dock.bandHeight + keyboard : Dock.room)
                    .ignoresSafeArea(.keyboard, edges: .bottom)
                    .geometryGroup()
                    .opacity(isSearch ? 1 : 0)
                    .animation(isSearch ? nil : Theme.quick, value: isSearch)
                    .allowsHitTesting(isSearch)
                    .accessibilityHidden(!isSearch)
                    .transition(.opacity.animation(Theme.quick.delay(Theme.quickDuration)))
            }
            if isTabs || keepsTabs || pages.flight != nil {
                // Under the page on its way, to its card and back.
                let showsTabs = isTabs || pages.flight?.hasLanded == false
                TabsPage()
                    .overDock(isTabs && keyboard > 0 ? Dock.bandHeight + keyboard : Dock.room)
                    .ignoresSafeArea(.keyboard, edges: .bottom)
                    .opacity(showsTabs ? 1 : 0)
                    .animation(pages.flight != nil ? nil : Theme.motion, value: showsTabs)
                    .allowsHitTesting(isTabs)
                    .accessibilityHidden(!isTabs)
                    .transition(.identity)
            }
            if let flight = pages.flight {
                FlyingPage(flight: flight)
                    .id(flight.id)
                    .transition(.identity)
            }
            Dock(isSearching: isSearch, search: search, pick: pick) {
                model.tab = .home
            }
        }
        // As it scrolls, a page blurs under the clock and the buttons at the
        // top; nothing blurs or whitens it at the bottom, where the bar is on
        // glass.
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectHidden(true, for: .bottom)
        .animation(Theme.motion, value: isSearch)
        .animation(Theme.quick, value: pages.activeID)
        .background { ScrollWatch(fold: model.dockFold, isOn: !isCovered) }
        // Whole on each page it comes to, and under what covers one.
        .onChange(of: pages.active.router.path) { model.dockFold.open() }
        .onChange(of: pages.activeID) { model.dockFold.open() }
        .onChange(of: isCovered) { model.dockFold.open() }
        .onGeometryChange(for: CGFloat.self) {
            $0.safeAreaInsets.bottom > 100 ? $0.safeAreaInsets.bottom : 0
        } action: { keyboard = $0 }
        .task(id: isCovered) { await follow(isCovered, $isPageStill) }
        .task(id: isTabs) {
            await follow(isTabs, $keepsTabs)
            // Once they are gone: sooner, the page on its way would leave a
            // card that moves.
            if !isTabs, !Task.isCancelled {
                pages.search = ""
                pages.chosen = nil
            }
        }
        .task(id: isSearch) {
            await follow(isSearch, $keepsResults)
        }
        // Once the page has slid in, which writing them would hold up.
        .task(id: pages.saved) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { model.savePages() }
        }
        .onChange(of: model.moves.count) { model.savePages() }
        // They were drawn in the other appearance.
        .onChange(of: scheme) { pages.forgetPictures() }
        .onChange(of: AISettings.shared.isOn) { _, isOn in
            if !isOn { model.showsChat = false }
        }
        // A note "Agate" in Share saved opens on Home.
        .onChange(of: model.openRequest) { _, path in
            guard path != nil else { return }
            model.options.close()
            model.showsChat = false
            model.tab = .home
        }
    }

    /// On at once, off once the keyboard and the fades are over.
    private func follow(_ isOn: Bool, _ state: Binding<Bool>) async {
        if !isOn { try? await Task.sleep(for: .milliseconds(500)) }
        if !Task.isCancelled { state.wrappedValue = isOn }
    }

    /// Home is always the first page of the tab in front: the way back from
    /// anywhere, and to its top once there.
    private func pick(_ item: DockItem) {
        switch item {
        case .home:
            let router = model.pages.active.router
            if model.tab == .home, router.path.isEmpty { router.topRequests += 1 }
            router.path = []
            model.tab = .home
        case .tabs: model.showTabs()
        case .search: model.tab = .search
        case .chat: model.showsChat = true
        }
    }
}

/// An import's report, as a sheet's item.
private struct ReportBox: Identifiable {
    let report: VaultConverter.Report
    var id: String { report.bases.joined(separator: "/") + "\(report.notes)" }
}

/// Shows `model.errorMessage` in an alert. Applied at the root and inside
/// sheets, since an alert cannot appear behind a sheet.
struct ErrorAlert: ViewModifier {
    @Environment(MobileModel.self) private var model

    func body(content: Content) -> some View {
        content.alert(
            String(localized: "Something Went Wrong"),
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

/// "Kept both versions of …", once per conflict, after a sync pass.
private struct ConflictBanner: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        let copies = model.conflictNotice
        if let first = copies.first {
            HStack(spacing: 10) {
                Image(systemName: "doc.on.doc")
                    .font(.subheadline.weight(.medium))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Kept both versions of “\(Self.originalTitle(first))”")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(verbatim: copies.count > 1 ? String(localized: "and \(copies.count - 1) more. The other copies sit next to them.") : String(localized: "The other version sits next to it."))
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button {
                    model.conflictNotice = []
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: Theme.pillHeight, height: Theme.pillHeight)
                        .background(Theme.fill, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .padding(.vertical, 10)
            // It floats over the page: glass, which has its own shadow,
            // tinted with the page so the title under it does not show
            // through its text.
            .glassEffect(.regular.tint(Theme.page.opacity(0.7)), in: .capsule)
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .transition(.move(edge: .top).combined(with: .opacity))
            .task(id: copies) {
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                model.conflictNotice = []
            }
        }
    }

    /// "Dune (conflict iPhone 2026-10-04).md" → "Dune".
    static func originalTitle(_ path: String) -> String {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        if let range = name.range(of: " (conflict ", options: .backwards) {
            return String(name[..<range.lowerBound])
        }
        return name
    }
}

/// First launch: a vault to make, empty or from a folder of notes or an
/// Obsidian vault copied in, or one to open. An empty vault is named here,
/// where the buttons were; notes from elsewhere open their preview.
struct WelcomeView: View {
    @Environment(MobileModel.self) private var model
    @State private var picking: Picking?
    /// Copying the notes of a folder into the new vault, after the sheet
    /// that chose them has gone: the welcome shows how far it is.
    @State private var isCopying = false
    @State private var isNaming = false
    @State private var newName = ""
    @State private var plan: VaultConverter.Plan?
    /// The vault waiting for the folder it goes in, picked in Files.
    @State private var pending: PendingVault?
    @State private var isPlanning = false
    @FocusState private var isNameFocused: Bool
    /// Whether the look was picked on the first welcome screen, once.
    @AppStorage("didPersonalize") private var didPersonalize = false

    /// What the Files browser is asked for.
    private enum Picking {
        case vault, source, parent
    }

    /// A vault named, and the notes it starts from, if any.
    private struct PendingVault {
        let name: String
        var source: URL?
        var bases: Set<String> = []
        var structure = VaultConverter.Structure.everyFolder
    }

    var body: some View {
        if didPersonalize {
            welcome
        } else {
            PersonalizeScreen { withAnimation(Theme.motion) { didPersonalize = true } }
                .transition(.opacity)
        }
    }

    private var welcome: some View {
        // One thing to read and two things to do: the pebble and the name in
        // the middle, the buttons at the bottom, within the thumb's reach.
        // Notes from elsewhere wait behind a quiet button.
        VStack(spacing: 0) {
            Spacer()
            // The app's pebble, as its icon was picked.
            Image(model.appIcon.icon(for: model.accent).pebbleImageName)
                .resizable()
                .frame(width: 104, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                }
                .padding(.bottom, 20)
            Text("Agate")
                .font(.largeTitle.weight(.bold))
            Text("Your notes, in a folder you own.")
                .font(.body)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
            if isCopying {
                ImportProgressLine()
                    .padding(.top, 24)
            } else if model.isOpening || isPlanning {
                ProgressView()
                    .padding(.top, 24)
            }
            Spacer()
            Group {
                if isNaming {
                    nameForm
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    buttons
                        .transition(.opacity)
                }
            }
            .disabled(model.isOpening || isPlanning || isCopying)
            // The capsules draw their own colors: dimmed, they look off too.
            .opacity(model.isOpening || isPlanning || isCopying ? 0.4 : 1)
            .animation(Theme.quick, value: model.isOpening || isPlanning || isCopying)
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
        .animation(Theme.motion, value: isNaming)
        .folderPicker(for: $picking, picked: picked)
        .sheet(item: Binding(get: { plan.map(PlanBox.init) }, set: { if $0 == nil { plan = nil } })) { box in
            ImportPreviewSheet(plan: box.plan, makesVault: true) { name, bases, structure in
                pending = PendingVault(name: name, source: box.plan.source, bases: bases, structure: structure)
                // The Files browser opens once the sheet is gone.
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    picking = .parent
                }
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            if !model.vaults.isEmpty {
                KnownVaults()
                    .padding(.bottom, 8)
            }
            Button("Create a Vault") {
                newName = ""
                isNaming = true
                isNameFocused = true
            }
            .buttonStyle(PrimaryCapsuleButtonStyle())
            Button("Open a Vault…") { picking = .vault }
                .buttonStyle(SecondaryCapsuleButtonStyle())
            Button {
                picking = .source
            } label: {
                Label("Import Notes…", systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    /// The new vault's name, where the buttons were, and where it goes.
    private var nameForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Vault Name")
                .font(Theme.sectionTitle)
                .foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 16)
            TextField("Name", text: $newName)
                .font(.body)
                .focused($isNameFocused)
                .submitLabel(.done)
                .onSubmit(createEmpty)
                .padding(.horizontal, 16)
                .frame(minHeight: 50)
                .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
            Text(model.knownVaultsParent == nil
                 ? String(localized: "Next, choose where to keep it. In iCloud Drive, your Mac finds it too.")
                 : String(localized: "Next to your other vaults, in the Agate folder."))
                .font(Theme.small)
                .foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            Button("Create Vault", action: createEmpty)
                .buttonStyle(PrimaryCapsuleButtonStyle())
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel") {
                isNameFocused = false
                isNaming = false
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.secondaryText)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    /// Makes the empty vault next to the others, or asks where it goes
    /// the first time.
    private func createEmpty() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        isNameFocused = false
        if let parent = model.knownVaultsParent {
            Task { await model.createVault(named: name, in: parent) }
        } else {
            pending = PendingVault(name: name)
            picking = .parent
        }
    }

    private func picked(_ url: URL, for purpose: Picking) {
        switch purpose {
        case .vault:
            Task { await model.openPicked(url) }
        case .source:
            isPlanning = true
            Task {
                plan = await model.planImport(from: url)
                isPlanning = false
            }
        case .parent:
            guard let pending else { return }
            self.pending = nil
            if let source = pending.source {
                isCopying = true
                ImportProgress.shared.reset()
                Task {
                    await model.createVault(named: pending.name, in: url, from: source, bases: pending.bases, structure: pending.structure)
                    ImportProgress.shared.reset()
                    isCopying = false
                }
            } else {
                Task { await model.createVault(named: pending.name, in: url) }
            }
        }
    }
}

/// A plan, as a sheet's item.
private struct PlanBox: Identifiable {
    let plan: VaultConverter.Plan
    var id: String { plan.source.path }
}


/// The first welcome screen, once: the look of the app, picked before
/// anything else so the rest of the welcome already shows in it. The
/// theme, the accent color and the app's icon, as in Settings ›
/// Appearance and saved the same way; the pebble at the top is the icon
/// chosen.
private struct PersonalizeScreen: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let done: () -> Void

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Image(model.appIcon.icon(for: model.accent).pebbleImageName)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
                    .frame(maxWidth: .infinity)
                    .animation(Theme.motion, value: model.accent)
                    .animation(Theme.motion, value: model.appIcon)
                Text("Make Agate Yours")
                    .font(Theme.pageTitle)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 16)
                Text("Pick a look. You can change it later in Settings.")
                    .font(.body)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                CapsulePicker(AppAppearance.allCases, selection: $model.appearance) { $0.title }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
                SectionTitle(String(localized: "Accent Color"))
                    .padding(.horizontal, 4)
                    .padding(.top, 24)
                    .padding(.bottom, 8)
                AccentGallery(chosen: model.accent) { model.accent = $0 }
                    .cardBackground()
                SectionTitle(String(localized: "App Icon"))
                    .padding(.horizontal, 4)
                    .padding(.top, 24)
                    .padding(.bottom, 8)
                VStack(spacing: 0) {
                    Toggle("Match Accent Color", isOn: Binding(
                        get: { model.appIcon == .matchingAccent },
                        set: { model.appIcon = $0 ? .matchingAccent : .pebble(AppIconOption.accent(model.accent).galleryTile(dark: colorScheme == .dark)) }))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 50)
                    // The icons only when one is picked apart from the color:
                    // matching, they would repeat the swatches above.
                    if model.appIcon != .matchingAccent {
                        Divider()
                            .padding(.leading, 16)
                        PebbleRow(chosen: model.appIcon.icon(for: model.accent)) { option in
                            model.appIcon = .pebble(option)
                        }
                        .transition(.opacity)
                    }
                }
                .cardBackground()
                .animation(Theme.motion, value: model.appIcon == .matchingAccent)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 24)
            .padding(.bottom, 24)
        }
        .background(Theme.page)
        // The one action, pinned within the thumb's reach.
        .safeAreaInset(edge: .bottom) {
            Button("Continue", action: done)
                .buttonStyle(PrimaryCapsuleButtonStyle())
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 12)
                .background(Theme.page)
        }
    }
}

/// The nine accent choices (eight colors plus Ink) in one quiet row: a small
/// round swatch each, the chosen one ringed, and its name under the row.
private struct AccentGallery: View {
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

/// The app's ten icons (eight accents plus White and Black) in one row that
/// scrolls sideways, small, the chosen one outlined and named under the row:
/// Make Agate Yours, when the icon does not follow the accent.
private struct PebbleRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let chosen: AppIconOption
    let pick: (AppIconOption) -> Void

    /// A tile's size, small enough for a few to show at once.
    private static let tileSize: CGFloat = 52

    var body: some View {
        let highlighted = chosen.galleryTile(dark: colorScheme == .dark)
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(AppIconOption.galleryCases) { option in
                        Button {
                            pick(option)
                        } label: {
                            Image(option.pebbleImageName)
                                .resizable()
                                .frame(width: Self.tileSize, height: Self.tileSize)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                                }
                                .padding(3)
                                .choiceOutline(option == highlighted, cornerRadius: Theme.cardRadius + 3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(option.title) icon")
                        .accessibilityAddTraits(option == highlighted ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
            }
            Text(highlighted.title)
                .font(Theme.small)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 12)
    }
}
