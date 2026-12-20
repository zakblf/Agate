import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// The Options sheet: the open view's layout, name and settings, then its
// base's, in pages as on the Mac's Options panel.

/// A page of the Options sheet, past its first.
enum OptionsPage: Hashable {
    /// The open view: its name, icon, layout and settings.
    case view
    /// The three layouts the open view can take.
    case layout
    case fields
    case field(String)
    case sort
    case filter
    case choice(ViewChoice)
    case category
    /// The base's templates.
    case template
    /// One template of the base, by id.
    case templateEditor(String)
    case icon
    /// The base's fields, to open one or make a new one.
    case baseFields
    /// The open view's icon.
    case viewIcon
}

/// The sheet the sliders button opens over a base. Every page reads the
/// base and its open view again, so it always shows them as they are.
struct OptionsSheet: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let baseID: String
    /// Called once Move to Trash is confirmed, the sheet closed.
    let trashBase: () -> Void
    @State private var path: [OptionsPage]
    @State private var detent: PresentationDetent

    /// `start`: the pages it opens on, as a board with no Select field
    /// opens it on the base's fields, as on the Mac.
    init(baseID: String, start: [OptionsPage] = [], trashBase: @escaping () -> Void) {
        self.baseID = baseID
        self.trashBase = trashBase
        let path = SnapshotMode.opensOptions ? SnapshotMode.optionsPath : start
        _path = State(initialValue: path)
        _detent = State(initialValue: SnapshotMode.opensOptions || !start.isEmpty ? .large : .medium)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let node = model.node(id: baseID) {
                    OptionsRoot(node: node, path: $path, close: { dismiss() }, trashBase: {
                        dismiss()
                        trashBase()
                    })
                } else {
                    EmptyState(systemImage: "questionmark.folder", message: String(localized: "This base was moved or deleted."))
                }
            }
            .navigationTitle("Options")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: OptionsPage.self) { page in
                OptionsPageContent(baseID: baseID, page: page, path: $path)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    CloseButton { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .modifier(ErrorAlert())
    }
}

/// The open view of the base: its icon and name, then its layout and
/// settings as rows, and deleting it.
struct ViewOptionsPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    @Binding var path: [OptionsPage]
    @State private var name = ""
    @State private var confirmsDeleteView = false
    @FocusState private var isNameFocused: Bool

    var body: some View {
        let view = model.currentView(of: node)
        Form {
            Section {
                HStack(spacing: 8) {
                    iconButton(view)
                    TextField("View Name", text: $name)
                        .font(.body.weight(.semibold))
                        .textFieldStyle(.gray)
                        .submitLabel(.done)
                        .focused($isNameFocused)
                        .onSubmit(rename)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            // The rows right under the name, as one page.
            .listSectionSpacing(4)
            Section {
                ViewTiles(node: node, view: view)
                ViewRows(node: node, view: view, confirmsDelete: $confirmsDeleteView)
            }
            .listRowBackground(Color.clear)
        }
        .contentMargins(.top, 4, for: .scrollContent)
        .panelBackground()
        .labelStyle(.row)
        .navigationTitle("View")
        .onAppear { name = view.name }
        .onChange(of: view.id) { name = model.currentView(of: node).name }
        .onChange(of: isNameFocused) { _, isFocused in
            if !isFocused { rename() }
        }
        .alert("Delete the view “\(view.name)”?", isPresented: $confirmsDeleteView) {
            Button("Delete View", role: .destructive) {
                Task { await model.deleteView(view.id, of: node) }
                if !path.isEmpty { path.removeLast() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its notes stay in the base.")
        }
    }

    /// The view's icon, which opens the icon picker.
    private func iconButton(_ view: ViewConfig) -> some View {
        Button {
            path.append(.viewIcon)
        } label: {
            IconGlyph(icon: view.iconChoice)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: Theme.buttonSize, height: Theme.buttonSize)
                .background(Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("View Icon")
    }

    private func rename() {
        let view = model.currentView(of: node)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            name = view.name
            return
        }
        guard trimmed != view.name else { return }
        Task { await model.renameView(view.id, of: node, to: trimmed) }
    }
}

/// A page past the first, about the base and its open view as they are.
struct OptionsPageContent: View {
    @Environment(MobileModel.self) private var model
    let baseID: String
    let page: OptionsPage
    @Binding var path: [OptionsPage]

    var body: some View {
        if let node = model.node(id: baseID), model.canOpen(node) {
            let view = model.currentView(of: node)
            switch page {
            case .view:
                ViewOptionsPage(node: node, path: $path)
            case .layout:
                LayoutPage(node: node, view: view, path: $path)
            case .fields:
                FieldsPage(node: node, view: view, path: $path)
            case .field(let id):
                if let field = model.config(of: node)?.field(id) {
                    FieldPage(node: node, field: field, path: $path)
                } else {
                    // Deleted meanwhile.
                    Color.clear.onAppear { if !path.isEmpty { path.removeLast() } }
                }
            case .sort:
                SortPage(node: node, view: view)
            case .filter:
                FilterPage(node: node, view: view)
                    .id(view.id)
            case .choice(let choice):
                ChoicePage(node: node, view: view, choice: choice, path: $path)
            case .category:
                CategoryPage(node: node, path: $path)
            case .template:
                TemplatesPage(node: node, path: $path)
            case .templateEditor(let id):
                if model.config(of: node)?.templates.contains(where: { $0.id == id }) == true {
                    TemplateEditorPage(node: node, id: id, path: $path)
                } else {
                    // Deleted meanwhile.
                    Color.clear.onAppear { if !path.isEmpty { path.removeLast() } }
                }
            case .icon:
                BaseIconPicker(baseID: node.id)
                    .navigationTitle("Icon & Color")
            case .baseFields:
                BaseFieldsPage(node: node, path: $path)
            case .viewIcon:
                ViewIconPage(node: node, view: view)
            }
        } else {
            EmptyState(systemImage: "lock", message: String(localized: "This base is locked."))
        }
    }
}
