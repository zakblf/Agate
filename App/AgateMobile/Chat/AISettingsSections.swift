import SwiftUI
import VaultKit

/// Settings › AI, as on the Mac without its apps: whether the chat is
/// there, the services and the servers it can answer with, each with its
/// logo and a switch, and whether it asks before it changes a note. One is
/// added and changed on its own row.
struct AISettingsSections: View {
    /// What is being added or changed.
    @State private var entry: SourceEntry?
    @State private var removing: ChatProvider?

    var body: some View {
        @Bindable var settings = AISettings.shared
        let presets = ChatProvider.presets
        Section {
            Toggle("Use AI", isOn: $settings.isOn)
        }
        .listRowBackground(Theme.card)
        .onChange(of: settings.isOn) { close() }
        .onDisappear(perform: close)
        // Again when AI, or one of them, is turned on: nothing was asked while
        // it was off.
        .task(id: settings.isOn ? settings.sources : []) { await settings.loadModels() }
        .alert(
            "Remove \(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { provider in
            Button("Remove", role: .destructive) { settings.remove(provider) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its key is deleted from this iPhone.")
        }

        // Off, what is set stays in sight, only dimmed.
        Group {
            Section {
                sources(settings.providers.filter { $0.source.kind == .api }, adding: entry?.isKey == true)
                let others = presets.filter { settings.provider(id: $0.id) == nil }
                if !others.isEmpty {
                    addRow(String(localized: "Add Key…"), others.map(\.source)) { source in
                        others.first { $0.id == source.id }.map { SourceEntry(.key($0)) }
                    }
                }
            } header: {
                Text("API Keys")
            } footer: {
                if let entry, entry.isKey { SourceEntryNote(entry: entry) }
            }
            Section {
                sources(settings.providers.filter { $0.source.kind == .local }, adding: entry?.isServer == true)
                addRow(String(localized: "Add Server…"), Self.servers) { source in
                    let server = SourceEntry.servers.first { $0.name == source.id }
                    return server.map { .server(name: $0.name, address: $0.address) } ?? .server()
                }
            } header: {
                Text("Local Models")
            } footer: {
                if let entry, entry.isServer { SourceEntryNote(entry: entry) }
            }
            Section {
                Toggle("Ask Before Changing Notes", isOn: $settings.asksBeforeChanging)
            } footer: {
                if !settings.asksBeforeChanging { Text("Only moving a note to the Trash is still asked.") }
            }
        }
        .listRowBackground(Theme.card)
        .disabled(!settings.isOn)
    }

    /// Those Add Server… names, and any other.
    private static var servers: [ModelSource] {
        SourceEntry.servers.map { ModelSource(id: $0.name, name: $0.name, kind: .local) }
            + [ModelSource(id: "other", name: String(localized: "Other…"), kind: .local)]
    }

    private func open(_ new: SourceEntry) {
        withAnimation(Theme.quick) {
            entry?.cancel()
            entry = new
        }
    }

    private func close() {
        withAnimation(Theme.quick) {
            entry?.cancel()
            entry = nil
        }
    }

    /// Those added, the one being changed on its own row, then the one
    /// being added.
    @ViewBuilder
    private func sources(_ providers: [ChatProvider], adding: Bool) -> some View {
        ForEach(providers) { provider in
            if let entry, entry.source.id == provider.id {
                entryRow(entry)
            } else {
                SourceRow(provider: provider, change: open) {
                    // Without a key, it is quick to add again.
                    if provider.needsKey { removing = provider } else { AISettings.shared.remove(provider) }
                }
            }
        }
        if adding, let entry, !providers.contains(where: { $0.id == entry.source.id }) {
            entryRow(entry)
        }
    }

    private func entryRow(_ entry: SourceEntry) -> some View {
        SourceEntryRow(entry: entry, close: close).id(ObjectIdentifier(entry))
    }

    /// The last row of a group: a menu of what can be added to it.
    private func addRow(_ title: String, _ choices: [ModelSource], entry: @escaping (ModelSource) -> SourceEntry?) -> some View {
        Menu {
            ForEach(choices) { source in
                Button {
                    if let new = entry(source) { open(new) }
                } label: {
                    Label {
                        Text(source.name)
                    } icon: {
                        ModelLogo.menuIcon(of: source)
                    }
                }
            }
        } label: {
            Label(title, systemImage: "plus")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .foregroundStyle(Color.primary)
    }
}

/// A provider: its logo, its name, what can be done with it, and whether
/// the chat uses it.
private struct SourceRow: View {
    let provider: ChatProvider
    let change: (SourceEntry) -> Void
    let remove: () -> Void

    var body: some View {
        let settings = AISettings.shared
        let source = provider.source
        HStack(spacing: 12) {
            ModelLogo(source: source, size: 28)
                .opacity(settings.isOn ? 1 : 0.4)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name)
                if let error = settings.modelErrors[source.id], settings.isOn(source.id) {
                    Text(error)
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Menu {
                if source.kind == .api {
                    Button("Change Key…", systemImage: "key") { change(SourceEntry(.key(provider))) }
                } else {
                    Button("Change Address…", systemImage: "network") { change(SourceEntry(.server(provider))) }
                }
                Button(provider.needsKey ? "Remove…" : "Remove", systemImage: "trash", role: .destructive, action: remove)
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 36, height: 36)
                    .contentShape(.rect)
            }
            .accessibilityLabel(String(localized: "Options for \(source.name)"))
            Toggle(source.name, isOn: Binding(
                get: { settings.isOn(source.id) }, set: { settings.setOn($0, source.id) }))
                .labelsHidden()
        }
    }
}

private extension ModelLogo {
    /// For the system's menus, which draw a picture at its own size.
    static func menuIcon(of source: ModelSource) -> Image {
        guard let logo = asset(of: source).flatMap(UIImage.init(named:)) else { return Image(systemName: "server.rack") }
        let size = CGSize(width: 24, height: 24)
        let small = UIGraphicsImageRenderer(size: size).image { _ in logo.draw(in: CGRect(origin: .zero, size: size)) }
        return Image(uiImage: small.withRenderingMode(.alwaysOriginal))
    }
}
