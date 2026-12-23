import SwiftUI
import VaultKit

/// The names proposed, on one panel of glass over the field.
struct MentionList: View {
    @Bindable var picker: MentionPicker
    let pick: (MentionPicker.Option) -> Void

    #if os(macOS)
    private static let width: CGFloat = 220
    #else
    private static let width: CGFloat = 260
    #endif

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(picker.options.enumerated()), id: \.element.id) { index, option in
                HStack(spacing: 10) {
                    Group {
                        switch option.icon {
                        case .base(let base):
                            BaseIcon(base: base, size: 18)
                        case .symbol(let name):
                            Image(systemName: name)
                                .font(Theme.chatControl)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .frame(width: 18)
                    Text(option.mention.name)
                    Spacer(minLength: 0)
                    if let detail = option.detail {
                        Text(detail)
                            .font(Theme.chatSmall)
                            .foregroundStyle(Theme.tertiaryText)
                    }
                }
                .glassMenuRow(isLit: index == picker.selection)
                .onHover { if $0 { picker.selection = index } }
                .onTapGesture { pick(option) }
            }
        }
        .glassMenuPanel(width: Self.width)
    }
}
