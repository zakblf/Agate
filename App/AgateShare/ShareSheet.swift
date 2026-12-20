import SwiftUI
import VaultKit

/// The sheet "Agate" in Share shows, as the popup of Save to Agate: the
/// note's title, the base it goes to, its fields filled from the page,
/// and the page's text. Save writes it into the vault and closes.
struct ShareSheet: View {
    @Bindable var model: ShareModel
    /// Closes the sheet; true once the note is written.
    let finish: (Bool) -> Void

    var body: some View {
        NavigationStack {
            content
                .background(Theme.page)
                .navigationTitle("Save to Agate")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            // Once saved in the quick mode, the note stays.
                            if model.phase == .saved {
                                model.keepSaved()
                                finish(true)
                            } else {
                                finish(false)
                            }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if model.phase == .saving {
                            ProgressView()
                        } else if model.phase != .saved {
                            Button("Save") {
                                Task { if await model.save() { finish(true) } }
                            }
                            .buttonStyle(.borderedProminent)
                            // iOS keeps the label white whatever the tint: black
                            // on Ink in dark mode, the system's gray when disabled.
                            .foregroundStyle(model.canSave ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.tertiary))
                            .disabled(!model.canSave)
                        }
                    }
                }
        }
        .environment(\.fieldSupport, fieldSupport)
        .tint(Theme.accent)
        .alert("Couldn’t Save the Page", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .reading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .noVault:
            ContentUnavailableView(
                "No Vault", systemImage: "tray",
                description: Text("Open a vault in Agate once, then share pages to it from here."))
        case .saved:
            SavedConfirmation(model: model, finish: finish)
        case .ready, .saving:
            form
        }
    }

    // MARK: The form

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextField("Title", text: $model.title, axis: .vertical)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1...4)
                    .padding(.horizontal, 4)
                if model.vaults.count > 1 {
                    vaultRow
                }
                baseRow
                if model.isLockedAndClosed {
                    unlockRow
                } else {
                    if model.templates.count > 1 {
                        templateRow
                    }
                    PropertyRows(
                        fields: model.fields,
                        value: { model.values[$0] },
                        set: { id, value in model.values[id] = value },
                        maxHeight: nil)
                    if !model.page.text.isEmpty {
                        textRow
                    }
                }
                if !model.site.isEmpty, model.base != nil {
                    Toggle(isOn: $model.isSiteRule) {
                        Text("Always use this base for \(model.site)")
                    }
                    .toggleStyle(.accentSwitch)
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .cardBackground(Theme.blockRadius)
                }
            }
            .padding(Theme.margin)
        }
        .scrollDismissesKeyboard(.interactively)
        .disabled(model.phase == .saving)
    }

    /// The vault the note goes to, when the app knows several.
    private var vaultRow: some View {
        HStack(spacing: 10) {
            Text("Vault")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 8)
            Menu {
                Picker("Vault", selection: $model.vaultID) {
                    ForEach(model.vaults) { vault in
                        Text(vault.name).tag(Optional(vault.id))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 6) {
                    Text(model.vault?.name ?? "")
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.primary)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .cardBackground(Theme.blockRadius)
    }

    /// The base the note goes to, among the bases of the vault picked.
    private var baseRow: some View {
        HStack(spacing: 10) {
            Text("Base")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 8)
            Menu {
                if let vault = model.vault {
                    Picker("Base", selection: $model.place) {
                        ForEach(vault.bases) { base in
                            Group {
                                if base.node.kind == .lockedBase {
                                    Label(base.node.name, systemImage: "lock")
                                } else {
                                    Text(base.node.name)
                                }
                            }
                            .tag(Optional(SharePlace(vault: vault.id, base: base.path)))
                        }
                    }
                    .pickerStyle(.inline)
                }
            } label: {
                HStack(spacing: 6) {
                    if let base = model.base?.node {
                        BaseIcon(color: color(of: base), icon: base.config?.icon ?? base.lock?.icon, size: 15)
                        Text(base.name)
                            .lineLimit(1)
                        if base.kind == .lockedBase {
                            Image(systemName: "lock.fill")
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    } else {
                        Text("Choose a Base")
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.primary)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .cardBackground(Theme.blockRadius)
    }

    private func color(of base: SidebarNode) -> Color {
        BaseColor(name: model.config?.color ?? base.config?.color ?? base.lock?.color).color
    }

    /// A locked base still closed: its fields are sealed until Face ID.
    private var unlockRow: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock")
                .font(Theme.stateIcon)
                .foregroundStyle(Theme.secondaryText)
            Text("This base is locked.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            Button("Unlock") {
                Task { await model.unlock() }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .cardBackground(Theme.blockRadius)
    }

    /// The template the note starts from, when the base has several.
    private var templateRow: some View {
        HStack(spacing: 10) {
            Text("Template")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 8)
            Picker("Template", selection: Binding(
                get: { model.templateID ?? model.templates.first?.id ?? "" },
                set: { model.templateID = $0 })
            ) {
                ForEach(model.templates) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .cardBackground(Theme.blockRadius)
    }

    /// Whether the page's text goes into the note, and its start.
    private var textRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(model.page.selection.isEmpty ? LocalizedStringKey("Page Content") : "Selection", isOn: $model.keepsText)
                .toggleStyle(.accentSwitch)
                .font(.subheadline)
            if model.keepsText {
                Text(String(model.page.text.prefix(600)))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(6)
            }
        }
        .padding(12)
        .cardBackground(Theme.blockRadius)
    }

    // MARK: The fields

    /// Tag colors from the vault the note goes to; images from the web
    /// only, and no photos to pick: the sheet writes nothing but the note.
    private var fieldSupport: FieldSupport {
        FieldSupport(
            tagColor: { [model] in model.tagColor($0).color },
            imageURL: FieldSupport.plain.imageURL,
            importImage: FieldSupport.plain.importImage)
    }
}

/// The quick mode's sheet: the note is already saved. It closes by itself
/// after a moment, unless Edit or Undo is touched first.
private struct SavedConfirmation: View {
    let model: ShareModel
    let finish: (Bool) -> Void
    @State private var isHeld = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Theme.onAccent, Theme.accent)
            Text("Saved in \(model.base?.node.name ?? "")")
                .font(.headline)
            Text(model.title)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            HStack(spacing: 12) {
                Button("Undo") {
                    isHeld = true
                    model.undoSaved()
                    finish(false)
                }
                .buttonStyle(.bordered)
                Button("Edit") {
                    isHeld = true
                    model.editSaved()
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Theme.onAccent)
            }
            .padding(.top, 6)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !isHeld, model.phase == .saved else { return }
            model.keepSaved()
            finish(true)
        }
    }
}
