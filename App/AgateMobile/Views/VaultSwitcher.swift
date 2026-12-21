import SwiftUI

/// The open vault's name as Home's title, whose menu lists the vaults to
/// move to, then makes or opens another, as the Mac's sidebar does.
/// Forgetting one is in Settings.
struct VaultSwitcher: View {
    @Environment(MobileModel.self) private var model
    @State private var picking: Picking?
    /// What the Files browser was opened for, kept past its closing: the
    /// browser may clear `picking` before it hands over the folder.
    @State private var lastPicking: Picking?
    @State private var parentFolder: URL?
    @State private var showsNamePrompt = false
    @State private var newName = ""

    var body: some View {
        Menu {
            // Buttons, not an inline picker: a picker keeps a column for its
            // checkmark ahead of every icon, so the icons below sat one
            // column in. Here the open vault's checkmark is its icon, in the
            // same column as theirs.
            Section {
                ForEach(model.vaults) { vault in
                    Button {
                        guard vault.id != model.currentVaultID else { return }
                        Task { await model.openVault(vault) }
                    } label: {
                        if vault.id == model.currentVaultID {
                            Label(vault.name, systemImage: "checkmark")
                        } else {
                            // A clear checkmark, so the name starts after the
                            // icons' column rather than in it.
                            Label {
                                Text(vault.name)
                            } icon: {
                                Image(uiImage: Self.blankIcon)
                            }
                        }
                    }
                    .accessibilityAddTraits(vault.id == model.currentVaultID ? .isSelected : [])
                }
            }
            Section {
                Button("New Vault…", systemImage: "plus") { picking = .newVaultParent }
                Button("Open Vault…", systemImage: "folder") { picking = .vault }
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(model.vaultName)
                    .font(Theme.pageTitle)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: "chevron.down")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .contentShape(.rect)
        }
        .accessibilityLabel(Text(verbatim: String(localized: "Vault: \(model.vaultName)")))
        .accessibilityHint("Switch to another vault, or make or open one")
        .fileImporter(
            isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }),
            allowedContentTypes: [.folder]
        ) { result in
            let purpose = picking ?? lastPicking
            switch result {
            case .success(let url): picked(url, for: purpose)
            case .failure(let error): model.show(error)
            }
        }
        .onChange(of: picking) { _, new in
            if let new { lastPicking = new }
        }
        .nameCapsule(
            String(localized: "Name Your Vault"), isPresented: $showsNamePrompt, name: $newName, placeholder: String(localized: "Vault Name"),
            action: String(localized: "Create"), message: VaultPlace.message(for: parentFolder)
        ) {
            guard let parentFolder else { return }
            let name = newName
            Task { await model.switching { await model.createVault(named: name, in: parentFolder) } }
        }
    }

    /// The checkmark's room without its mark.
    private static let blankIcon = UIImage(systemName: "checkmark")!
        .withTintColor(.clear, renderingMode: .alwaysOriginal)

    /// What the Files browser is asked for.
    private enum Picking {
        case vault, newVaultParent
    }

    private func picked(_ url: URL, for purpose: Picking?) {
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
        case nil:
            break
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
                        Image(systemName: "archivebox")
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
