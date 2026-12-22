import AppKit
import SwiftUI
import VaultKit

/// Settings › Connections › Web Extension: what Save to Agate, the browser extension,
/// may fill in the open vault. The bases on the left, each with its fields,
/// whether it keeps the page's text and its template; on the right the
/// configuration to copy into the extension, made from them. The choices
/// are remembered for each vault. A locked base gives its fields once it
/// is unlocked; the extension keeps naming it as a base in clear.
struct WebExtensionPane: View {
    @Environment(AppModel.self) private var model
    /// What is picked, by base path; read from the preferences on appear.
    @State private var picks: [String: WebExtensionPick] = [:]
    @State private var copied = false
    /// Changes when the key does, for the configuration to follow.
    @State private var keyVersion = 0

    var body: some View {
        if model.isVaultOpen, let store = model.store, let spaceID = model.currentSpaceID {
            HStack(spacing: 0) {
                bases(store: store)
                    .frame(width: 340)
                Rectangle().fill(Theme.border).frame(width: 0.5)
                configuration(store: store, spaceID: spaceID)
            }
            .background(Theme.page)
            .task(id: spaceID) { picks = WebExtensionPicks.load(for: spaceID) }
            .onChange(of: picks) { _, picks in WebExtensionPicks.save(picks, for: spaceID) }
        } else {
            Text("Open a vault to choose what the extension can fill.")
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The vault's bases, in the sidebar's order, the locked ones too. One
    /// the first builds locked has no key of its own, and is left out.
    private var offeredBases: [SidebarNode] {
        model.sidebar.flatMap(\.allBases).filter { $0.kind == .base || $0.lock != nil }
    }

    // MARK: Bases

    private func bases(store: VaultStore) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bases")
                        .font(Theme.bodySemibold)
                    Text("Check the bases the extension can save pages to, then what it fills in each.")
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 4)
                ForEach(offeredBases) { base in
                    card(base, store: store)
                }
            }
            .padding(20)
        }
    }

    @ViewBuilder
    private func card(_ base: SidebarNode, store: VaultStore) -> some View {
        if base.isOpen {
            baseCard(base, path: WebSaveImporter.path(ofBase: base.url, in: store))
        } else {
            lockedCard(base)
        }
    }

    /// A locked base still closed: its fields are sealed, so the row
    /// unlocks it, after Touch ID. What was picked for it is kept.
    private func lockedCard(_ base: SidebarNode) -> some View {
        Button { model.unlock(base) } label: {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 16)
                BaseIcon(base: base, size: 18)
                Text(base.name)
                    .font(Theme.bodySemibold)
                Spacer()
                Text("Unlock")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Unlock this base to choose what the extension fills in it.")
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    private func baseCard(_ base: SidebarNode, path: String) -> some View {
        let config = base.config ?? BaseConfig()
        let pick = picks[path]
        let fields = config.fields.filter { $0.type != .link }
        return VStack(alignment: .leading, spacing: 0) {
            BoxCheckRow(name: base.name, isOn: Binding(
                get: { pick != nil },
                set: { picks[path] = $0 ? WebExtensionPick(all: fields) : nil })
            ) {
                HStack(spacing: 8) {
                    BaseIcon(base: base, size: 18)
                    Text(base.name)
                        .font(Theme.bodySemibold)
                    LockMark(base: base)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            if let pick {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(fields) { field in
                        BoxCheckRow(name: field.name, isOn: Binding(
                            get: { pick.fields.contains(field.id) },
                            set: { on in
                                picks[path]?.fields.removeAll { $0 == field.id }
                                if on { picks[path]?.fields.append(field.id) }
                            })
                        ) {
                            HStack(spacing: 6) {
                                Text(field.name)
                                Text(field.type.label)
                                    .font(Theme.small)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                    BoxCheckRow(name: String(localized: "Page Content"), isOn: Binding(
                        get: { pick.content },
                        set: { picks[path]?.content = $0 })
                    ) {
                        Text("Page Content")
                    }
                    if config.templates.count > 1 {
                        Picker("Template", selection: Binding(
                            get: { pick.template ?? config.templates.first?.id ?? "" },
                            set: { picks[path]?.template = $0 })
                        ) {
                            ForEach(config.templates) { Text($0.name).tag($0.id) }
                        }
                        .fixedSize()
                        .padding(.top, 2)
                    }
                }
                .padding(.leading, 34)
                .padding(.trailing, 12)
                .padding(.bottom, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    // MARK: Configuration

    private func configuration(store: VaultStore, spaceID: UUID) -> some View {
        let text = configurationText(store: store, spaceID: spaceID)
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Configuration")
                    .font(Theme.bodySemibold)
                Text("Paste it in the extension’s settings. Copy it again after changing the fields of a base.")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 4)
            ScrollView {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
            HStack {
                Button(copied ? String(localized: "Copied") : String(localized: "Copy Configuration")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copied = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .accentTint()
                .keyboardShortcut(.defaultAction)
                .disabled(picks.isEmpty)
                Spacer()
                Button("Change Key…") { changeKey() }
                    .help("The configurations already pasted stop working: paste the new one.")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func configurationText(store: VaultStore, spaceID: UUID) -> String {
        _ = keyVersion
        // A locked base still closed is left out: its fields are sealed.
        let choices = offeredBases.compactMap { base -> WebExtensionConfig.Choice? in
            let path = WebSaveImporter.path(ofBase: base.url, in: store)
            guard base.isOpen, let pick = picks[path] else { return nil }
            return WebExtensionConfig.Choice(
                path: path, name: base.name, config: base.config ?? BaseConfig(), fieldIDs: Set(pick.fields),
                content: pick.content, templateID: pick.template)
        }
        return WebExtensionConfig(
            key: WebExtensionSettings.key, vaultID: spaceID.uuidString, vaultName: model.currentSpace?.name ?? store.root.lastPathComponent,
            choices: choices,
            look: WebExtensionConfig.Look(
                theme: AppAppearance.saved.rawValue, accent: AccentChoice.saved.assetName.lowercased(), boring: PageTint.savedBoring),
            colorOf: { model.tagBaseColor($0).rawValue }
        ).json
    }

    private func changeKey() {
        let panel = NSAlert()
        panel.messageText = String(localized: "Change the extension’s key?")
        panel.informativeText = String(localized: "Pages sent with the configurations already pasted will be refused until you paste the new one, in each browser.")
        panel.addButton(withTitle: String(localized: "Change Key"))
        panel.addButton(withTitle: String(localized: "Cancel"))
        guard panel.runModal() == .alertFirstButtonReturn else { return }
        WebExtensionSettings.changeKey()
        keyVersion += 1
    }
}

/// The app's square checkbox, then what it checks; a click anywhere on
/// the row checks it.
private struct BoxCheckRow<Label: View>: View {
    let name: String
    @Binding var isOn: Bool
    @ViewBuilder let label: Label

    var body: some View {
        HStack(spacing: 8) {
            Toggle(name, isOn: $isOn)
                .toggleStyle(.box)
            label
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .onTapGesture { isOn.toggle() }
    }
}

/// What is picked for a base: the fields given, whether the page's text
/// is kept, and the template; nil for the base's default.
struct WebExtensionPick: Codable, Hashable {
    var fields: [String]
    var content: Bool
    var template: String?

    /// A base just checked: all its fields, and the page's text.
    init(all fields: [FieldDefinition]) {
        self.fields = fields.map(\.id)
        content = true
        template = nil
    }
}

/// The picks of each vault, in Agate's preferences.
@MainActor
enum WebExtensionPicks {
    private static func key(for spaceID: UUID) -> String { "webExtensionPicks." + spaceID.uuidString }

    static func load(for spaceID: UUID) -> [String: WebExtensionPick] {
        guard let data = UserDefaults.standard.data(forKey: key(for: spaceID)),
              let picks = try? JSONDecoder().decode([String: WebExtensionPick].self, from: data)
        else { return [:] }
        return picks
    }

    static func save(_ picks: [String: WebExtensionPick], for spaceID: UUID) {
        guard let data = try? JSONEncoder().encode(picks) else { return }
        UserDefaults.standard.set(data, forKey: key(for: spaceID))
    }
}
