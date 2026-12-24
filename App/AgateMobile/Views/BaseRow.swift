import SwiftUI
import VaultKit

/// The first property of a note, a PDF or an image: the base it is in, or
/// Choose for a note in none yet. A tap lists the bases it can go to; its
/// page stays open as it moves, and that base's fields come under this row.
struct BaseRow: View {
    @Environment(MobileModel.self) private var model
    let path: String
    let choose: (SidebarNode) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    /// As the names of the properties under it (`PropertyRows`).
    @ScaledMetric(relativeTo: .subheadline) private var nameWidth: CGFloat = 120

    var body: some View {
        let base = model.node(id: (path as NSString).deletingLastPathComponent)
        let isStacked = typeSize.isAccessibilitySize
        let row = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        row {
            Label("Base", systemImage: "square.stack")
                .labelStyle(FieldNameLabelStyle(isFlat: true))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .frame(width: isStacked ? nil : nameWidth, alignment: .leading)
            Group {
                // An item of a locked base stays there.
                if base?.kind == .lockedBase {
                    name(of: base)
                } else {
                    Menu {
                        ForEach(model.allBases.filter { $0.kind == .base }) { node in
                            Toggle(isOn: Binding { node.id == base?.id } set: { if $0 { choose(node) } }) {
                                label(of: node)
                            }
                            // The app's own switch can't be drawn in a menu,
                            // which then grays its lines.
                            .toggleStyle(.automatic)
                        }
                    } label: {
                        name(of: base)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .menuOrder(.fixed)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Base")
                    .accessibilityValue(base.map(model.displayName) ?? String(localized: "No Base"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .padding(.vertical, isStacked ? 8 : 0)
        .frame(minHeight: 36)
    }

    @ViewBuilder
    private func name(of base: SidebarNode?) -> some View {
        if let base {
            HStack(spacing: 6) {
                BaseIcon(color: model.baseColor(base), icon: model.baseIcon(base), size: 14)
                Text(model.displayName(base)).lineLimit(1)
            }
        } else {
            Text("Choose").foregroundStyle(Theme.tertiaryText)
        }
    }

    /// A menu shows a symbol beside a name, and an emoji before it.
    @ViewBuilder
    private func label(of node: SidebarNode) -> some View {
        switch IconChoice(model.baseIcon(node)) ?? .baseDefault {
        case .symbol(let symbol): Label(model.displayName(node), systemImage: symbol)
        case .emoji(let emoji): Text("\(emoji)  \(model.displayName(node))")
        }
    }
}
