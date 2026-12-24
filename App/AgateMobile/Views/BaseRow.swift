import SwiftUI
import VaultKit

/// The first property of a note, a PDF or an image: the base it is in, or
/// Choose for a file put at the top of the vault outside Agate. A tap lists
/// the bases it can go to; its page stays open as it moves, and that base's
/// fields come under this row, which folds them.
struct BaseRow: View {
    @Environment(MobileModel.self) private var model
    let path: String
    /// Whether the other properties show under it, for the chevron at its
    /// end; nil when it is the only one.
    var showsOthers: Binding<Bool>?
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
                                BaseMenuLabel(node: node)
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
        .padding(.vertical, isStacked ? 8 : 0)
        .padding(.trailing, showsOthers == nil ? 0 : 44)
        .overlay(alignment: .trailing) {
            if let showsOthers { fold(showsOthers) }
        }
        .font(.subheadline)
        .frame(minHeight: 36)
    }

    /// Shows or folds the other properties. They show or go at once, nothing
    /// sliding as they show; as they go, the text slides up into the room.
    /// Animated here, the rows and the line under them would slide inside
    /// the header.
    private func fold(_ isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.tertiaryText)
                .rotationEffect(.degrees(isOn.wrappedValue ? 0 : -90))
                .animation(Theme.motion, value: isOn.wrappedValue)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(StillButtonStyle())
        // Over the arrow of a link, further down.
        .padding(.trailing, -8)
        .accessibilityLabel(isOn.wrappedValue ? String(localized: "Hide Properties") : String(localized: "Show Properties"))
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
}
