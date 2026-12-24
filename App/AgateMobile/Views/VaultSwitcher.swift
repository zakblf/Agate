import SwiftUI
import VaultKit

/// The open vault's icon on a round button, whose menu lists the vaults to
/// move to, makes or opens another, and locks or unlocks
/// everything, as the Mac's, then opens Settings. Forgetting one is there.
struct VaultSwitcher: View {
    @Environment(MobileModel.self) private var model
    @State private var picking: Picking?
    @State private var parentFolder: URL?
    @State private var showsNamePrompt = false
    @State private var newName = ""

    var body: some View {
        Menu {
            // The open vault is dimmed, as in the Mac's, and not checked: a
            // check has a column of its own, ahead of every icon.
            Section {
                ForEach(model.vaults) { vault in
                    Button {
                        Task { await model.openVault(vault) }
                    } label: {
                        IconMenuLabel(title: vault.name, icon: vault.iconChoice)
                    }
                    .disabled(vault.id == model.currentVaultID)
                    .accessibilityAddTraits(vault.id == model.currentVaultID ? .isSelected : [])
                }
            }
            Section {
                Button("New Vault…", systemImage: "plus") { picking = .newVaultParent }
                Button("Open Vault…", systemImage: "folder") { picking = .vault }
            }
            if model.vaultConfig.isEncryptionSetUp {
                Section {
                    LockEverythingButton()
                }
            }
            Section {
                Button("Settings", systemImage: "gearshape") { model.showsSettings = true }
            }
        } label: {
            let icon = model.currentVault?.iconChoice ?? .vaultDefault
            RoundLabel {
                IconGlyph(icon: icon)
                    .font(.system(size: icon.isEmoji ? 21 : 17, weight: .medium))
                    .imageScale(.large)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: String(localized: "Vault: \(model.vaultName)")))
        .accessibilityHint("Switch to another vault, or make or open one, or open Settings")
        .folderPicker(for: $picking, picked: picked)
        .nameCapsule(
            String(localized: "Name Your Vault"), isPresented: $showsNamePrompt, name: $newName, placeholder: String(localized: "Vault Name"),
            action: String(localized: "Create"), message: VaultPlace.message(for: parentFolder)
        ) {
            guard let parentFolder else { return }
            let name = newName
            Task { await model.switching { await model.createVault(named: name, in: parentFolder) } }
        }
    }

    /// What the Files browser is asked for.
    private enum Picking {
        case vault, newVaultParent
    }

    private func picked(_ url: URL, for purpose: Picking) {
        switch purpose {
        case .vault:
            Task { await model.switching { await model.openPicked(url) } }
        case .newVaultParent:
            parentFolder = url
            newName = ""
            // The name's capsule opens once the Files browser is gone.
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                showsNamePrompt = true
            }
        }
    }
}

/// Closes everything unlocked, or opens everything locked after one Face
/// ID, as the Mac's vault menu.
private struct LockEverythingButton: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        if model.isUnlocked {
            Button("Lock Everything", systemImage: "lock.square.stack") { model.relock() }
        } else {
            Button("Unlock Everything", systemImage: "lock.open") { Task { await model.unlockAll() } }
                .disabled(!model.hasClosedLocks)
        }
    }
}

/// The vaults opened before, on the welcome screen, to open one again.
struct KnownVaults: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ForEach(model.vaults) { vault in
                Button {
                    Task { await model.openVault(vault) }
                } label: {
                    HStack(spacing: 12) {
                        IconGlyph(icon: vault.iconChoice)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 24)
                        Text(vault.name)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.tertiaryText)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .frame(minHeight: 46)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Forget Vault", systemImage: "minus.circle", role: .destructive) {
                        model.forgetVault(vault.id)
                    }
                }
                if vault.id != model.vaults.last?.id {
                    Divider().padding(.leading, 50)
                }
            }
        }
        .cardBackground(Theme.blockRadius)
    }
}

/// Where a new vault goes, said under its name's capsule.
enum VaultPlace {
    static func message(for parent: URL?) -> String {
        parent?.lastPathComponent == "Agate"
            ? String(localized: "The vault will be created in this folder.")
            : String(localized: "The vault will be created in an Agate folder of the chosen location.")
    }
}
