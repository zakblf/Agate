import SwiftUI
import VaultKit

/// Settings › Save to Agate: how "Agate" in Share behaves. Quick or
/// complete, the base it starts on, the sites that have their own, what
/// follows Save, and, for each base of the vault picked, whether the
/// sheet offers it and what it fills, as Settings › Web Extension on the
/// Mac.
struct ShareSettingsSections: View {
    @Environment(MobileModel.self) private var model
    @State private var settings = ShareSettings.load()
    @State private var newSite = ""
    @State private var notificationsRefused = false
    /// The vault whose bases the page shows: the open one at first.
    @State private var vaultID: UUID?
    /// The bases of a vault other than the open one, read from its folder.
    @State private var otherBases: [ShareBaseEntry] = []

    var body: some View {
        Group {
            if model.vaults.count > 1 {
                vaultSection
            }
            modeSection
            proposalSection
            sitesSection
            afterSection
            basesSection
        }
        .listRowBackground(Theme.card)
        .onChange(of: settings) { _, settings in settings.save() }
        .task(id: shownVault) {
            otherBases = []
            guard let shownVault, shownVault != model.currentVaultID,
                  let saved = model.vaults.first(where: { $0.id == shownVault })
            else { return }
            otherBases = await Self.readBases(of: saved)
        }
    }

    // MARK: Vault

    private var shownVault: UUID? { vaultID ?? model.currentVaultID }

    /// The vault the sheet's bases below belong to; the sheet itself
    /// offers every vault.
    private var vaultSection: some View {
        Section {
            Picker("Vault", selection: Binding(get: { shownVault }, set: { vaultID = $0 })) {
                ForEach(model.vaults) { vault in
                    Text(vault.name).tag(Optional(vault.id))
                }
            }
        } footer: {
            Text("The base proposed, the sites and the bases below are chosen in this vault.")
        }
    }

    /// The bases of a vault that is not open, read from its folder through
    /// its bookmark: their own fields, a locked one's left sealed.
    nonisolated private static func readBases(of saved: SavedVault) async -> [ShareBaseEntry] {
        await Task.detached(priority: .userInitiated) {
            guard let scope = saved.scope() else { return [] }
            let accessing = scope.startAccessingSecurityScopedResource()
            defer { if accessing { scope.stopAccessingSecurityScopedResource() } }
            let root = saved.subpath.isEmpty ? scope : scope.appendingPathComponent(saved.subpath, isDirectory: true)
            guard let store = try? VaultStore(root: root), let sidebar = try? store.sidebar(countItems: false) else { return [] }
            return sidebar.flatMap(\.allBases)
                .filter { $0.kind == .base || ($0.kind == .lockedBase && $0.lock != nil) }
                .map {
                    ShareBaseEntry(
                        place: SharePlace(vault: saved.id, base: WebSaveImporter.path(ofBase: $0.url, in: store)),
                        node: $0, config: $0.kind == .base ? ($0.config ?? BaseConfig()) : nil)
                }
        }.value
    }

    // MARK: How

    private var modeSection: some View {
        Section {
            Picker("Mode", selection: $settings.mode) {
                Text("Complete").tag(ShareSettings.Mode.full)
                Text("Quick").tag(ShareSettings.Mode.quick)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("When You Share a Page")
        } footer: {
            Text(settings.mode == .full
                 ? LocalizedStringKey("The sheet shows the note, its base and its fields to check before Save.")
                 : "The note is saved at once in the base proposed. Edit and Undo stay a moment.")
        }
    }

    private var proposalSection: some View {
        Section {
            Picker("Base Proposed", selection: $settings.proposal) {
                Text("Last Used").tag(ShareSettings.Proposal.lastUsed)
                Text("Last Opened in Agate").tag(ShareSettings.Proposal.lastOpened)
                Text("Always the Same").tag(ShareSettings.Proposal.fixed)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if settings.proposal == .fixed {
                basePicker("Base", selection: $settings.fixed)
            }
        } header: {
            Text("Base Proposed")
        } footer: {
            Text("The sheet can always switch to another base. A site's own base, below, comes first.")
        }
    }

    // MARK: Sites

    private var sitesSection: some View {
        Section {
            ForEach(settings.rules) { rule in
                LabeledContent(rule.site) {
                    Text(baseName(rule.place))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .onDelete { settings.rules.remove(atOffsets: $0) }
            HStack(spacing: 8) {
                TextField("Site, such as lemonde.fr", text: $newSite)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Menu {
                    ForEach(offeredBases, id: \.place) { entry in
                        Button(entry.node.name) { addRule(entry.place) }
                    }
                } label: {
                    Text("Add")
                }
                .disabled(ShareSettings.site(of: newSite).isEmpty)
            }
        } header: {
            Text("Sites")
        } footer: {
            Text("Pages of a site start on its base. The sheet also sets one with “Always use this base”.")
        }
    }

    private func addRule(_ place: SharePlace) {
        let site = ShareSettings.site(of: newSite)
        guard !site.isEmpty else { return }
        settings.setRule(place, forSite: site)
        newSite = ""
    }

    // MARK: After Save

    private var afterSection: some View {
        Section {
            Picker("After Saving", selection: Binding(
                get: { settings.after },
                set: { after in
                    settings.after = after
                    guard after == .openNote else { return }
                    Task { notificationsRefused = !(await model.allowShareNotifications()) }
                })
            ) {
                Text("Stay in the App").tag(ShareSettings.After.stay)
                Text("Open the Note in Agate").tag(ShareSettings.After.openNote)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("After Saving")
        } footer: {
            if settings.after == .openNote {
                Text(notificationsRefused
                     ? LocalizedStringKey("Notifications are off for Agate in iOS Settings: Agate opens the note the next time you open it.")
                     : "iOS doesn't let the sheet open Agate. A notification shows instead: touch it to open the note.")
            }
        }
    }

    // MARK: Bases

    /// The bases of the vault picked the sheet can offer: every base, and
    /// the locked ones with a key of their own. The open vault's from the
    /// app, with the locked ones unlocked now; another's from its folder.
    private var bases: [ShareBaseEntry] {
        guard let shownVault else { return [] }
        guard shownVault == model.currentVaultID else { return otherBases }
        guard let store = model.store else { return [] }
        return model.allBases
            .filter { $0.kind == .base || ($0.kind == .lockedBase && $0.lock != nil) }
            .map {
                ShareBaseEntry(
                    place: SharePlace(vault: shownVault, base: WebSaveImporter.path(ofBase: $0.url, in: store)),
                    node: $0, config: model.config(of: $0))
            }
    }

    private var offeredBases: [ShareBaseEntry] {
        bases.filter { settings.isOffered($0.place) }
    }

    private var basesSection: some View {
        Section {
            ForEach(bases, id: \.place) { entry in
                ShareBaseRow(node: entry.node, config: entry.config, place: entry.place, settings: $settings)
            }
        } header: {
            Text("Bases of \(model.vaults.first { $0.id == shownVault }?.name ?? model.vaultName)")
        } footer: {
            Text("The bases the sheet offers, and what it fills in each. A locked base shows its fields once unlocked in Agate.")
        }
    }

    private func basePicker(_ title: LocalizedStringKey, selection: Binding<SharePlace?>) -> some View {
        Picker(title, selection: selection) {
            Text("None").tag(SharePlace?.none)
            ForEach(offeredBases, id: \.place) { entry in
                Text(entry.node.name).tag(Optional(entry.place))
            }
        }
    }

    /// A rule's base, with its vault's name when it is in another vault.
    private func baseName(_ place: SharePlace) -> String {
        if let entry = bases.first(where: { $0.place == place }) { return entry.node.name }
        let name = (place.base as NSString).lastPathComponent
        guard let vault = model.vaults.first(where: { $0.id == place.vault }) else { return name }
        return "\(name) · \(vault.name)"
    }
}

/// A base of a vault, as the page lists it: where the sheet finds it, and
/// its settings; nil for a locked base still closed.
private struct ShareBaseEntry: Sendable {
    let place: SharePlace
    let node: SidebarNode
    let config: BaseConfig?
}

/// A base in Settings › Save to Agate: checked, the sheet offers it, and
/// its fields, the page's text and its template show under it.
private struct ShareBaseRow: View {
    let node: SidebarNode
    let config: BaseConfig?
    let place: SharePlace
    @Binding var settings: ShareSettings

    private var pick: ShareSettings.BasePick { settings.pick(for: place) }
    private var fields: [FieldDefinition] { (config?.fields ?? []).filter { $0.type != .link } }

    var body: some View {
        Toggle(isOn: Binding(get: { settings.isOffered(place) }, set: { settings.setOffered($0, place) })) {
            HStack(spacing: 8) {
                BaseIcon(color: BaseColor(name: config?.color ?? node.lock?.color).color, icon: config?.icon ?? node.lock?.icon)
                Text(node.name)
                if node.kind == .lockedBase {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .toggleStyle(.box)
        if settings.isOffered(place), let config {
            ForEach(fields) { field in
                Toggle(isOn: fieldBinding(field.id)) {
                    Label(field.name, systemImage: field.type.symbol)
                }
                .toggleStyle(.box)
                .padding(.leading, 26)
            }
            Toggle(isOn: Binding(get: { pick.content }, set: { on in update { $0.content = on } })) {
                Label("Page Content", systemImage: "doc.plaintext")
            }
            .toggleStyle(.box)
            .padding(.leading, 26)
            if config.templates.count > 1 {
                Picker(selection: Binding(
                    get: { pick.template ?? config.templates.first?.id ?? "" },
                    set: { id in update { $0.template = id == config.templates.first?.id ? nil : id } })
                ) {
                    ForEach(config.templates) { Text($0.name).tag($0.id) }
                } label: {
                    Label("Template", systemImage: "doc.on.doc")
                }
                .padding(.leading, 26)
            }
        }
    }

    /// A field checked or not; every field is, until one is unchecked.
    private func fieldBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { pick.fields?.contains(id) ?? true },
            set: { on in
                update { pick in
                    var picked = pick.fields ?? fields.map(\.id)
                    picked.removeAll { $0 == id }
                    if on { picked.append(id) }
                    // All checked again: every field, new ones included.
                    pick.fields = Set(picked) == Set(fields.map(\.id)) ? nil : picked
                }
            })
    }

    private func update(_ change: (inout ShareSettings.BasePick) -> Void) {
        var pick = pick
        change(&pick)
        settings.setPick(pick, for: place)
    }
}
