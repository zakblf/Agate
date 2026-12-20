import SwiftUI
import VaultKit

/// Rating stars, as a note's fields show them: a little larger than in
/// the views (`CellDrawing.starSize`). A click on one sets the value when
/// `onSet` is given.
struct StarsView: View {
    let value: Int
    let max: Int
    var size: CGFloat = 12
    var onSet: ((Int?) -> Void)?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...Swift.max(1, max), id: \.self) { star in
                Image(systemName: "star.fill")
                    .font(.system(size: size))
                    .foregroundStyle(star <= value ? Theme.star : Theme.emptyStar)
                    .contentShape(.rect)
                    .onTapGesture {
                        onSet?(star == value ? nil : star)
                    }
            }
        }
    }
}

/// A value of a Select or Multi-select field: a soft capsule of its color,
/// with the text in a deeper shade of it.
struct TagChip: View {
    let tag: String
    let color: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(tag)
            .font(Theme.smallMedium)
            .foregroundStyle(scheme == .dark ? color.mix(with: .white, by: 0.45) : color.mix(with: .black, by: 0.42))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(color.opacity(scheme == .dark ? 0.22 : 0.16), in: .capsule)
    }
}
