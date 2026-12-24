import SwiftUI
import VaultKit

/// The first property of a note, a PDF or an image: the base it is in, or
/// Choose for a file put at the top of the vault outside Agate. A tap lists
/// the bases it can go to; its page stays open as it moves, and that base's
/// fields come under this row, which its chevron folds.
struct BaseRow: View {
    @Environment(MobileModel.self) private var model
    let path: String
    /// Whether the properties under it show; nil when there are none.
    let showsProperties: Binding<Bool>?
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
                            .padding(.trailing, showsProperties == nil ? 0 : PropertiesFold.width)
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
        // Beside the name at the largest text sizes too.
        .overlay(alignment: isStacked ? .topTrailing : .trailing) {
            if let showsProperties { PropertiesFold(isOn: showsProperties) }
        }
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
}

/// The chevron at the end of the base's row: it shows or folds the
/// properties under it. They show or go at once, nothing sliding as they
/// show; as they go, the text slides up into the room. Animated here, the
/// rows and the line under them would slide inside the header.
private struct PropertiesFold: View {
    @Binding var isOn: Bool

    static let width: CGFloat = 44

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Image(systemName: "chevron.down")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .rotationEffect(.degrees(isOn ? 0 : -90))
                .animation(Theme.motion, value: isOn)
                .frame(width: 14)
                .frame(width: Self.width, height: 36, alignment: .trailing)
                .contentShape(.rect)
        }
        .buttonStyle(StillButtonStyle())
        .accessibilityLabel(isOn ? String(localized: "Hide Properties") : String(localized: "Show Properties"))
    }
}
