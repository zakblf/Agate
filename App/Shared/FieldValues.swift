import SwiftUI
import VaultKit

/// Rating stars, as a note's fields show them: a little larger than in
/// the views (`CellDrawing.starSize`). A click on one sets the value when
/// `onSet` is given.
struct StarsView: View {
    let value: Int
    let max: Int
    /// At the default text size; on iPhone the stars grow with the text.
    var size: CGFloat = 12
    var onSet: ((Int?) -> Void)?
    @ScaledMetric private var scale: CGFloat = 1

    #if os(macOS)
    private static let touchSpacing: CGFloat = 2
    #else
    /// Room for a finger.
    private static let touchSpacing: CGFloat = 6
    #endif

    var body: some View {
        HStack(spacing: onSet == nil ? 2 : Self.touchSpacing) {
            ForEach(1...Swift.max(1, max), id: \.self) { star in
                Image(systemName: "star.fill")
                    .font(.system(size: size * scale))
                    .foregroundStyle(star <= value ? Theme.star : Theme.emptyStar)
                    .contentShape(.rect)
                    .onTapGesture {
                        onSet?(star == value ? nil : star)
                    }
            }
        }
    }
}

/// A value of a Select or Multi-select field, or a tag: a soft capsule of
/// its color, with the text in a deeper shade of it.
struct TagChip: View {
    let tag: String
    let color: Color
    @Environment(\.colorScheme) private var scheme

    #if os(macOS)
    private static let font = Theme.smallMedium
    private static let height: CGFloat = 20
    #else
    private static let font = Font.caption.weight(.medium)
    private static let height: CGFloat = 22
    #endif

    var body: some View {
        let dark = scheme == .dark
        Text(tag)
            .font(Self.font)
            // Blended as `CellDrawing` does in the Mac's views.
            .foregroundStyle(color.mix(with: dark ? .white : .black, by: dark ? 0.45 : 0.42, in: .device))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(minHeight: Self.height)
            .background(color.opacity(dark ? 0.22 : 0.16), in: .capsule)
    }
}

/// After a note's title, what sets it apart, as the Mac's list and table
/// draw it: a small "PDF" on a PDF, its extension on an image ("PNG",
/// "JPG"), a padlock on a locked note. Notes have none.
struct KindMark: View {
    let item: BaseItem

    #if os(macOS)
    private static let font = Font.system(size: 9, weight: .semibold)
    #else
    private static let font = Font.caption2.weight(.semibold)
    #endif

    var body: some View {
        if item.isLocked {
            Image(systemName: item.isClosed ? "lock.fill" : "lock.open")
                .font(.caption2)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityLabel("Locked")
        } else if let badge = item.fileBadge {
            Text(verbatim: badge)
                .font(Self.font)
                .foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Theme.fill, in: .capsule)
        }
    }
}
