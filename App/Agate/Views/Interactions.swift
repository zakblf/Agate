import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// Small pieces shared by the views: what can be dragged across the app,
// empty states and the toast.

// MARK: Dragging

/// Something dragged inside Agate: a note, a base or a group of the
/// sidebar. It travels as text with a prefix, so other apps see a
/// path.
struct DragPayload: Transferable, Hashable {
    enum Kind: String {
        case item, node
    }

    let kind: Kind
    let id: String

    static func item(_ id: String) -> DragPayload { DragPayload(kind: .item, id: id) }
    static func node(_ id: String) -> DragPayload { DragPayload(kind: .node, id: id) }

    private static let prefix = "agate-"

    var text: String { Self.prefix + kind.rawValue + ":" + id }

    init(kind: Kind, id: String) {
        self.kind = kind
        self.id = id
    }

    init(text: String) throws {
        guard text.hasPrefix(Self.prefix), let colon = text.firstIndex(of: ":"),
              let kind = Kind(rawValue: String(text[text.index(text.startIndex, offsetBy: Self.prefix.count)..<colon]))
        else { throw CocoaError(.coderInvalidValue) }
        self.kind = kind
        self.id = String(text[text.index(after: colon)...])
    }

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: { $0.text }, importing: { (text: String) in try DragPayload(text: text) })
    }
}

extension NSItemProvider {
    /// The type a dragged base carries besides its text, so what is under
    /// it tells it from a note before reading it.
    static let baseType = "com.zakblf.agate.base"

    /// A base, dragged from the sidebar or from Home.
    static func base(_ id: String) -> NSItemProvider {
        let provider = NSItemProvider(object: DragPayload.node(id).text as NSString)
        provider.registerDataRepresentation(forTypeIdentifier: baseType, visibility: .ownProcess) { done in
            done(Data(id.utf8), nil)
            return nil
        }
        return provider
    }
}

/// The small label that follows the pointer while something is dragged.
struct DragPreview: View {
    let title: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(Theme.icon)
                    .foregroundStyle(Theme.secondaryText)
            }
            Text(title)
                .font(Theme.bodyMedium)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(height: Theme.controlHeight + 4)
        // It floats over everything: the cards' corners and a soft shadow,
        // with room around it for the shadow.
        .background(Theme.raised, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        .padding(12)
    }
}

// MARK: Toast

/// The message at the bottom of the window after a deletion, a move or an
/// import, with Undo or Details, on a glass capsule.
struct ToastView: View {
    @Environment(AppModel.self) private var model
    let toast: Toast

    var body: some View {
        HStack(spacing: 12) {
            Text(toast.message)
                .lineLimit(1)
            if let undo = toast.undo {
                Button("Undo") {
                    undo()
                    model.toast = nil
                }
                .fontWeight(.semibold)
                .buttonStyle(.glass)
            }
            if let action = toast.action {
                Button(action.title) {
                    action.run()
                    model.toast = nil
                }
                .buttonStyle(.glass)
            }
            Button {
                model.toast = nil
            } label: {
                Label("Close", systemImage: "xmark")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Theme.secondaryText)
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(height: 44)
        .glassEffect(.regular, in: .capsule)
    }
}
