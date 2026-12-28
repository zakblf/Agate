import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// The Files browser, to pick a folder for `purpose`; `picked` gets it
    /// with what it was asked for.
    func folderPicker<Purpose: Equatable>(
        for purpose: Binding<Purpose?>, picked: @escaping (URL, Purpose) -> Void
    ) -> some View {
        modifier(FolderPicker(purpose: purpose, picked: picked))
    }
}

private struct FolderPicker<Purpose: Equatable>: ViewModifier {
    @Environment(MobileModel.self) private var model
    @Binding var purpose: Purpose?
    let picked: (URL, Purpose) -> Void
    /// What the browser is open for: closing, it may clear `purpose`
    /// before it hands over the folder.
    @State private var lastPurpose: Purpose?

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: Binding(get: { purpose != nil }, set: { if !$0 { purpose = nil } }),
                allowedContentTypes: [.folder]
            ) { result in
                switch result {
                case .success(let url):
                    if let asked = purpose ?? lastPurpose { picked(url, asked) }
                case .failure(let error): model.show(error)
                }
            }
            .onChange(of: purpose) { _, new in
                if let new { lastPurpose = new }
            }
    }
}
