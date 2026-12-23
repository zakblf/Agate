import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// MARK: First page

/// The base's options, the panel's first page: its name and icon, its
/// views, fields, templates and collection, then how it is kept.
struct BaseOptions: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    @State private var addsFiles = false

    var body: some View {
        if model.canOpen(node) {
            PanelNameLine(name: model.displayName(node), placeholder: String(localized: "Base Name")) { name in
                Task { await model.renameBase(node, to: name) }
            } openIcons: {
                model.options.push(.icon)
            } icon: {
                BaseIcon(color: model.baseColor(node), icon: model.baseIcon(node), size: 19)
            }
            lines
        } else {
            PanelLine(title: model.displayName(node)) {
                BaseIcon(color: Theme.secondaryText, icon: model.baseIcon(node), size: 19)
            } trailing: {
                EmptyView()
            }
            .fontWeight(.semibold)
            .padding(.horizontal, PanelLook.inset)
            PanelActionLine(symbol: "lock.open", title: String(localized: "Unlock")) {
                model.options.close()
                Task { await model.unlock(node) }
            }
        }
        PanelActionLine(symbol: "trash", title: String(localized: "Move to Trash"), isDestructive: true) {
            model.options.close()
            model.basePrompt = .trash(node.id)
        }
    }

    @ViewBuilder
    private var lines: some View {
        let config = model.config(of: node)
        let fields = config?.fields.count ?? 0
        let templates = config?.templates ?? []
        PanelPageLine(symbol: "square.stack", title: String(localized: "Views"), value: "\(max(config?.views.count ?? 0, 1))", page: .views)
        PanelPageLine(symbol: "list.bullet.rectangle", title: String(localized: "Fields"), value: fields == 0 ? nil : "\(fields)", page: .baseFields)
        PanelPageLine(symbol: "doc.text", title: String(localized: "Note Templates"),
                      value: templates.count == 1 ? templates[0].name : templates.isEmpty ? nil : "\(templates.count)", page: .template)
        PanelPageLine(symbol: "rectangle.stack", title: String(localized: "Collection"),
                      value: model.category(of: node) ?? String(localized: "None"), page: .category)
        PanelToggleLine(symbol: "star", title: String(localized: "Favorite"), isOn: Binding {
            model.isFavorite(node)
        } set: { _ in
            Task { await model.toggleFavorite(node) }
        })
        PanelToggleLine(symbol: "lock", title: String(localized: "Lock Base"), isOn: Binding {
            node.kind == .lockedBase
        } set: { isOn in
            // Asks for Face ID, or the recovery key, over the app.
            model.options.close()
            Task {
                if isOn {
                    await model.lock(node)
                } else {
                    await model.removeLock(from: node)
                }
            }
        })
        if node.kind == .lockedBase {
            PanelActionLine(symbol: "lock", title: String(localized: "Lock Base Now")) {
                model.options.close()
                model.relock(node)
            }
        } else {
            // PDFs and images kept in the base beside its notes, as the
            // Mac's drop from the Finder.
            PanelActionLine(symbol: "doc.badge.plus", title: String(localized: "Add Files…")) { addsFiles = true }
                .fileImporter(
                    isPresented: $addsFiles,
                    allowedContentTypes: [.pdf, .image, .plainText] + [UTType(filenameExtension: "md")].compactMap(\.self),
                    allowsMultipleSelection: true
                ) { result in
                    model.options.close()
                    switch result {
                    case .success(let urls): Task { await model.addFiles(urls, to: node) }
                    case .failure(let error): model.show(error)
                    }
                }
        }
    }
}

/// The collection the base is in, or a new one.
struct CategoryPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        let current = model.category(of: node)
        PanelCheckLine(title: String(localized: "None"), isOn: current == nil) { put(nil) }
        ForEach(model.categoryNames, id: \.self) { name in
            PanelCheckLine(title: name, symbol: "rectangle.stack", isOn: current == name) { put(name) }
        }
        PanelNewLine(title: String(localized: "New Collection"), placeholder: String(localized: "Collection Name")) { name in
            Task {
                await model.createCategory(named: name)
                if model.categoryNames.contains(name) { await model.setCategory(name, of: node) }
            }
        }
    }

    private func put(_ category: String?) {
        Task { await model.setCategory(category, of: node) }
        model.options.back()
    }
}

// MARK: Views

/// The base's views: a tap opens one and its page, holding one moves it;
/// New View makes one.
struct ViewsPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        let current = model.currentView(of: node).id
        PanelReorderList(items: model.config(of: node)?.views ?? [.defaultList]) { ids in
            Task { await model.orderViews(ids, of: node) }
        } line: { view in
            Button {
                model.selectView(view.id, in: node)
                model.options.push(.view)
            } label: {
                PanelLine(title: view.name) {
                    IconGlyph(icon: view.iconChoice)
                } trailing: {
                    PanelValue(value: view.type.defaultName)
                }
            }
            .buttonStyle(PanelButtonStyle())
            .accessibilityAddTraits(view.id == current ? .isSelected : [])
        }
        PanelPageLine(symbol: "plus", title: String(localized: "New View"), page: .newView)
    }
}

/// A new view's name and its layout, drawn small.
struct NewViewPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    @State private var type = ViewType.list
    @State private var name = ViewType.list.defaultName

    var body: some View {
        VStack(spacing: 10) {
            TextField("View Name", text: $name)
                .textFieldStyle(.gray)
                .submitLabel(.done)
                .onSubmit(create)
            LayoutTiles(current: type) { picked in
                // A name typed stays.
                if name.trimmingCharacters(in: .whitespaces).isEmpty || name == type.defaultName { name = picked.defaultName }
                withAnimation(Theme.quick) { type = picked }
            }
            Button("Create", action: create)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .buttonSizing(.flexible)
                .controlSize(.large)
                .tint(Theme.accent)
                .foregroundStyle(Theme.onAccent)
        }
        .panelMargins()
        .padding(.top, 2)
        .padding(.bottom, PanelLook.textInset)
    }

    private func create() {
        let type = type, name = name
        model.options.close()
        Task { await model.addView(type, named: name, to: node) }
    }
}

/// The three layouts, side by side.
struct LayoutTiles: View {
    let current: ViewType
    let pick: (ViewType) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ViewType.layouts, id: \.self) { type in
                PanelTile(title: type.defaultName, isOn: current == type) { pick(type) } preview: {
                    LayoutPreview(type: type, isOn: current == type)
                }
            }
        }
    }
}
